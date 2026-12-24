//! `index`: text with positions, code blocks, links, page labels and outline. Read only.
//! All coordinates are in MuPDF page space (y down, as displayed); `m` maps them to PDF user space.

use crate::{open_doc, R};
use mupdf::pdf::PdfDocument;
use mupdf::{DestinationKind, Outline, TextPageFlags};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};

#[derive(Clone, Copy)]
struct Ch {
    c: char,
    x: f32,
    y: f32,
    w: f32,
    size: f32,
    font: usize,
}

struct Line {
    chars: Vec<Ch>,
    rect: [f32; 4],
}

/// Font name to number, and per font how wide its characters are relative to their size.
#[derive(Default)]
struct Fonts {
    ids: HashMap<String, usize>,
    widths: Vec<(bool, HashMap<char, f32>)>,
}

impl Fonts {
    fn id(&mut self, name: &str, mono: bool) -> usize {
        if let Some(i) = self.ids.get(name) {
            return *i;
        }
        self.widths.push((mono, HashMap::new()));
        self.ids.insert(name.to_owned(), self.widths.len() - 1);
        self.widths.len() - 1
    }

    /// Width of one column relative to the font size, None for proportional fonts.
    /// The font's own flag is often missing in subsets, so the widths decide.
    fn pitches(&self) -> Vec<Option<f32>> {
        self.widths.iter().map(|(flag, widths)| pitch(*flag, widths)).collect()
    }
}

fn pitch(flag: bool, widths: &HashMap<char, f32>) -> Option<f32> {
    let mut w: Vec<f32> = widths.values().copied().collect();
    w.sort_by(f32::total_cmp);
    let mid = *w.get(w.len() / 2)?;
    let same = w.iter().filter(|x| (*x - mid).abs() < mid * 0.02).count();
    let narrow = widths.keys().any(|c| "iljtfr.,;:'|!()[]{}".contains(*c));
    let wide = widths.keys().any(|c| "mwMWABCDEGHNOQ_=+<>".contains(*c));
    (same * 20 >= w.len() * 19 && (flag || (narrow && wide && w.len() >= 5))).then_some(mid)
}

pub fn index(path: &str) -> R<Value> {
    let doc = open_doc(path)?;
    let n = doc.page_count()?;
    let mut fonts = Fonts::default();
    // One broken page must not cost the whole document its search.
    let pages: Vec<Vec<Line>> = (0..n).map(|i| read(&doc, i, &mut fonts).unwrap_or_default()).collect();
    let pitches = fonts.pitches();
    let mut out = Vec::new();
    for (i, lines) in pages.iter().enumerate() {
        let mut p = searchable(lines);
        p["code"] = blocks(lines, &pitches);
        p["m"] = matrix(&doc, i as i32).unwrap_or(json!([1, 0, 0, 1, 0, 0]));
        p["links"] = links(&doc, i as i32).unwrap_or(json!([]));
        p["label"] = json!(doc.page_label(i).ok().filter(|l| !l.is_empty()).unwrap_or((i + 1).to_string()));
        out.push(p);
    }
    let mut toc = Vec::new();
    outline(&doc.outlines().unwrap_or_default(), 0, &mut toc);
    Ok(json!({"ok": true, "index": {"pages": out, "outline": toc}}))
}

fn read(doc: &PdfDocument, page: i32, fonts: &mut Fonts) -> R<Vec<Line>> {
    let text = doc.load_page(page)?.to_text_page(TextPageFlags::empty())?;
    let mut out = Vec::new();
    for block in text.blocks() {
        for line in block.lines() {
            let b = line.bounds();
            let mut chars = Vec::new();
            for c in line.chars() {
                let (Some(ch), o, q) = (c.char(), c.origin(), c.quad()) else { continue };
                let size = c.size().max(0.1);
                let w = (q.lr.x - q.ll.x).max(0.0);
                let font = match c.font() {
                    Some(f) => fonts.id(f.name(), f.is_monospaced()),
                    None => fonts.id("", false),
                };
                if !ch.is_whitespace() && w > 0.0 {
                    fonts.widths[font].1.entry(ch).or_insert(w / size);
                }
                chars.push(Ch { c: ch, x: o.x, y: o.y, w, size, font });
            }
            if !chars.is_empty() {
                out.push(Line { chars, rect: [b.x0, b.y0, b.x1, b.y1] });
            }
        }
    }
    Ok(out)
}

fn tenth(v: f32) -> i32 {
    (v * 10.0).round() as i32
}

/// The page as one string for searching. `x` holds the left edge of every UTF-16 unit, `lines` where
/// each line starts and where it is, all in tenths of a point. A word split at a line end is joined.
fn searchable(lines: &[Line]) -> Value {
    let (mut text, mut x, mut at): (String, Vec<i32>, Vec<Value>) = (String::new(), Vec::new(), Vec::new());
    for (i, line) in lines.iter().enumerate() {
        let mut chars = &line.chars[..];
        while chars.last().is_some_and(|c| c.c.is_whitespace()) {
            chars = &chars[..chars.len() - 1];
        }
        let next = lines.get(i + 1).and_then(|l| l.chars.first()).map(|c| c.c);
        let split = chars.len() > 1
            && matches!(chars[chars.len() - 1].c, '-' | '\u{ad}' | '\u{2010}')
            && chars[chars.len() - 2].c.is_alphabetic()
            && next.is_some_and(char::is_lowercase);
        if split {
            chars = &chars[..chars.len() - 1];
        }
        if chars.is_empty() {
            continue;
        }
        let r = line.rect;
        let end = chars.last().map_or(r[2], |c| c.x + c.w);
        at.push(json!([x.len(), tenth(r[0]), tenth(r[1]), tenth(end.max(r[0])), tenth(r[3])]));
        for c in chars {
            text.push(c.c);
            x.extend(std::iter::repeat(tenth(c.x)).take(c.c.len_utf16()));
        }
        if !split {
            text.push('\n');
            x.push(tenth(end));
        }
    }
    json!({"text": text, "x": x, "lines": at})
}

struct Row {
    y: f32,
    size: f32,
    chars: Vec<Ch>,
    /// Its line number, if that is set apart from the code.
    no: Option<(f32, u64)>,
}

/// Code blocks: runs of rows in a monospaced font. Columns come from positions, so indentation survives.
fn blocks(lines: &[Line], pitches: &[Option<f32>]) -> Value {
    // Drawing order tells columns apart: a line further up starts a new run, one beside the last row
    // (a comment, or the code after its line number) belongs to that row.
    let mut runs: Vec<Vec<Row>> = Vec::new();
    let mut prose: Vec<[f32; 4]> = Vec::new();
    let mut numbers: Vec<Row> = Vec::new();
    for line in lines {
        let ink: Vec<Ch> = line.chars.iter().copied().filter(|c| !c.c.is_whitespace()).collect();
        let mono = |c: &Ch| pitches[c.font].is_some();
        let lead = ink.iter().take_while(|c| c.c.is_ascii_digit() && !mono(c)).count();
        let Some(first) = ink.get(lead).copied() else {
            // Perhaps a line number in the text font: decided once the rows are known.
            if let Some(c) = ink.first().copied() {
                numbers.push(Row { y: c.y, size: c.size, chars: ink, no: None });
            }
            continue;
        };
        if !ink[lead..].iter().all(mono) {
            prose.push(line.rect);
            continue;
        }
        // Text on a slope or upright is no code.
        if ink.iter().any(|c| (c.y - first.y).abs() > first.size * 0.3) {
            continue;
        }
        let no = number(&ink[..lead]);
        match runs.last_mut().and_then(|r| r.last_mut()) {
            Some(r) if (r.y - first.y).abs() < first.size * 0.3 => {
                r.chars.extend(ink);
                r.no = r.no.or(no);
            }
            Some(r) if r.y < first.y => runs.last_mut().unwrap().push(Row { y: first.y, size: first.size, chars: ink, no }),
            _ => runs.push(vec![Row { y: first.y, size: first.size, chars: ink, no }]),
        }
    }
    // Some programs draw all line numbers as a column of their own.
    let digits = |r: &Row| r.chars.iter().all(|c| c.c.is_ascii_digit());
    for i in 0..runs.len() {
        if runs.len() > 1 && runs[i].iter().all(digits) {
            let own = std::mem::take(&mut runs[i]);
            let beside = |r: &Row| own.iter().any(|n| next_to(n, r));
            if runs.iter().flatten().any(beside) { numbers.extend(own) } else { runs[i] = own }
        }
    }
    // From the right, one number per row: code in the next column must not take this column's number.
    // A number without code is a numbered blank line and splits nothing.
    numbers.sort_by(|a, b| b.chars[0].x.total_cmp(&a.chars[0].x));
    for n in numbers {
        let near = |r: &&mut Row| r.chars.iter().map(|c| tenth(c.x)).min();
        if let Some(r) = runs.iter_mut().flatten().filter(|r| r.no.is_none() && next_to(&n, r)).min_by_key(near) {
            r.no = number(&n.chars);
            r.chars.extend(n.chars);
        }
    }
    let mut groups: Vec<Vec<Row>> = Vec::new();
    for run in runs {
        let mut fresh = true;
        for mut r in run {
            r.chars.sort_by(|a, b| a.x.total_cmp(&b.x));
            let joins = !fresh && groups.last().and_then(|g| g.last()).is_some_and(|l: &Row| {
                let (x0, x1) = (l.chars[0].x.min(r.chars[0].x), right(l).max(right(&r)));
                let before = groups.last().and_then(|g| g.iter().rev().find_map(|q| q.no));
                let restarts = before.zip(r.no).is_some_and(|(p, q)| q.1 <= p.1 || (q.0 - p.0).abs() > l.size * 2.0);
                !restarts && r.y - l.y < l.size * 4.5
                    && (r.size - l.size).abs() < l.size * 0.15
                    && !prose.iter().any(|p| p[3] > l.y + 1.0 && p[3] < r.y + 1.0 && p[0] < x1 && p[2] > x0)
            });
            if joins { groups.last_mut().unwrap().push(r) } else { groups.push(vec![r]) }
            fresh = false;
        }
    }
    Value::Array(groups.into_iter().filter_map(|g| block(g, pitches)).collect())
}

/// Right edge and value of a line number, right because 9 and 10 share only that edge.
fn number(chars: &[Ch]) -> Option<(f32, u64)> {
    let value = chars.iter().map(|c| c.c).collect::<String>().parse().ok()?;
    chars.last().map(|c| (c.x + c.w, value))
}

/// Whether `n` stands on the same row as the code `r`, left of it and close by.
fn next_to(n: &Row, r: &Row) -> bool {
    let x = r.chars.iter().fold(f32::MAX, |m, c| m.min(c.x));
    (n.y - r.y).abs() < r.size * 0.3 && right(n) <= x && x - right(n) < r.size * 30.0
}

fn right(r: &Row) -> f32 {
    r.chars.iter().fold(f32::MIN, |m, c| m.max(c.x + c.w))
}

fn block(mut rows: Vec<Row>, pitches: &[Option<f32>]) -> Option<Value> {
    strip_numbers(&mut rows);
    let first = rows.iter().flat_map(|r| &r.chars).find(|c| pitches[c.font].is_some())?;
    let advance = pitches[first.font]? * first.size;
    // The printed grid can be wider than the font: LaTeX sets code in columns of its own.
    let mut steps: Vec<f32> = rows.iter().flat_map(|r| r.chars.windows(2).map(|c| c[1].x - c[0].x))
        .filter(|d| (0.7..1.5).contains(&(d / advance))).collect();
    steps.sort_by(f32::total_cmp);
    let w = steps.get(steps.len() / 2).copied().unwrap_or(advance);
    let left = rows.iter().filter_map(|r| r.chars.first()).fold(f32::MAX, |m, c| m.min(c.x));
    let mut gaps: Vec<f32> = rows.windows(2).map(|r| r[1].y - r[0].y).collect();
    gaps.sort_by(f32::total_cmp);
    let step = gaps.get(gaps.len() / 4).copied().unwrap_or(first.size * 1.2).max(first.size * 0.8);
    let (mut out, mut last): (Vec<Value>, Option<f32>) = (Vec::new(), None);
    for r in &rows {
        if let Some(l) = last {
            // Only a clear gap is a blank line: some books set a little space between rows.
            for k in 1..((r.y - l) / step + 0.35).floor() as i32 {
                out.push(json!([tenth(l + step * k as f32), ""]));
            }
        }
        // From character to character, so a small drift never adds up to a space.
        let mut s = String::new();
        let mut before = left - w;
        for c in &r.chars {
            for _ in 1..((c.x - before) / w).round() as i32 {
                s.push(' ');
            }
            s.push(c.c);
            before = c.x;
        }
        out.push(json!([tenth(r.y), s]));
        last = Some(r.y);
    }
    let (top, end) = (rows.first()?, rows.last()?);
    let x1 = rows.iter().map(right).fold(f32::MIN, f32::max);
    Some(json!({"rect": [left, top.y - top.size, x1, end.y + end.size * 0.3], "w": w, "rows": out}))
}

/// Line numbers go only if they count upwards in a column of their own, left of all the code.
/// A table whose first column counts has a header or other text above it and keeps its numbers.
fn strip_numbers(rows: &mut Vec<Row>) {
    let lead = |r: &Row| {
        let mut n = 0;
        for (i, c) in r.chars.iter().enumerate() {
            let apart = i > 0 && c.x - (r.chars[i - 1].x + r.chars[i - 1].w) > c.w * 0.5;
            if apart || !c.c.is_ascii_digit() { break; }
            n = i + 1;
        }
        n
    };
    let counts: Vec<usize> = rows.iter().map(lead).collect();
    let numbers: Vec<u64> = rows.iter().zip(&counts).filter(|(_, n)| **n > 0)
        .filter_map(|(r, n)| r.chars[..*n].iter().map(|c| c.c).collect::<String>().parse().ok()).collect();
    if numbers.len() < 2 || numbers.len() * 5 < rows.len() || !numbers.windows(2).all(|p| p[0] < p[1]) {
        return;
    }
    let edge = rows.iter().zip(&counts).filter(|(_, n)| **n > 0)
        .map(|(r, n)| r.chars[n - 1].x + r.chars[n - 1].w).fold(f32::MIN, f32::max);
    let code = rows.iter().zip(&counts).filter_map(|(r, n)| r.chars.get(*n)).map(|c| c.x).fold(f32::MAX, f32::min);
    if code == f32::MAX || code - edge < rows[0].size * 0.25 {
        return;
    }
    for (r, n) in rows.iter_mut().zip(counts) {
        r.chars.drain(..n);
    }
    // A numbered row without code is a blank line. Between rows its place shows that anyway.
    rows.retain(|r| !r.chars.is_empty());
}

fn matrix(doc: &PdfDocument, page: i32) -> R<Value> {
    let m = doc.load_pdf_page(page)?.ctm()?;
    let det = m.a * m.d - m.b * m.c;
    let (a, b, c, d) = (m.d / det, -m.b / det, -m.c / det, m.a / det);
    Ok(json!([a, b, c, d, -(m.e * a + m.f * c), -(m.e * b + m.f * d)]))
}

fn top(kind: DestinationKind) -> Option<f32> {
    match kind {
        DestinationKind::XYZ { top, .. } | DestinationKind::FitH { top } | DestinationKind::FitBH { top } => top,
        DestinationKind::FitR { top, bottom, .. } => Some(top.min(bottom)),
        _ => None,
    }
}

fn links(doc: &PdfDocument, page: i32) -> R<Value> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for l in doc.load_page(page)?.links()? {
        let b = l.bounds;
        let rect = [b.x0, b.y0, b.x1, b.y1];
        if !seen.insert((rect.map(tenth), l.uri.clone())) {
            continue;
        }
        match l.dest {
            Some(d) => out.push(json!({"rect": rect, "page": d.loc.page_number, "y": top(d.kind)})),
            None if !l.uri.is_empty() => out.push(json!({"rect": rect, "uri": l.uri})),
            None => {}
        }
    }
    Ok(json!(out))
}

fn outline(items: &[Outline], level: usize, out: &mut Vec<Value>) {
    for o in items {
        out.push(json!({"title": o.title.trim(), "level": level,
            "page": o.dest.map(|d| d.loc.page_number), "y": o.dest.and_then(|d| top(d.kind))}));
        outline(&o.down, level + 1, out);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Font 0 is monospaced (6 pt columns), font 1 is the text font.
    fn line(s: &str, x: f32, y: f32, font: usize) -> Line {
        let chars = s.chars().enumerate()
            .map(|(i, c)| Ch { c, x: x + i as f32 * 6.0, y, w: 6.0, size: 10.0, font }).collect();
        Line { chars, rect: [x, y - 10.0, x + s.chars().count() as f32 * 6.0, y + 2.0] }
    }
    fn code(lines: &[Line]) -> Vec<String> {
        blocks(lines, &[Some(0.6), None]).as_array().unwrap().iter()
            .map(|b| b["rows"].as_array().unwrap().iter().map(|r| r[1].as_str().unwrap()).collect::<Vec<_>>().join("\n")).collect()
    }

    #[test]
    fn code_keeps_indentation_and_loses_line_numbers() {
        let l = [line("9", 40.0, 100.0, 1), line("def f(a):", 60.0, 100.0, 0),
                 line("10", 34.0, 112.0, 1), line("if a:", 84.0, 112.0, 0),
                 line("12", 34.0, 136.0, 1), line("return 1", 108.0, 136.0, 0)];
        assert_eq!(code(&l), ["def f(a):\n    if a:\n\n        return 1"]);
    }

    #[test]
    fn a_table_keeps_its_counting_column_and_prose_splits() {
        let l = [line("id name", 60.0, 100.0, 0), line("1  Anna", 60.0, 112.0, 0), line("2  Ben", 60.0, 124.0, 0),
                 line("Dazwischen Text", 60.0, 136.0, 1), line("exit", 60.0, 148.0, 0)];
        assert_eq!(code(&l), ["id name\n1  Anna\n2  Ben", "exit"]);
    }

    #[test]
    fn columns_side_by_side_stay_apart_and_a_number_column_drawn_first_goes() {
        let l = [line("a {", 60.0, 100.0, 0), line("}", 60.0, 112.0, 0), line("b {", 300.0, 100.0, 0), line("}", 300.0, 112.0, 0)];
        assert_eq!(code(&l), ["a {\n}", "b {\n}"]);
        let l = [line("1", 40.0, 100.0, 0), line("2", 40.0, 112.0, 0), line("x = 1", 60.0, 100.0, 0), line("y", 72.0, 112.0, 0)];
        assert_eq!(code(&l), ["x = 1\n  y"]);
    }

    #[test]
    fn numbered_listings_split_where_the_numbers_restart() {
        // Left: a listing in the text font. Right: code whose row 2 is blank and whose row 3 starts far right.
        let l = [line("1", 40.0, 88.0, 1), line("top", 60.0, 88.0, 0), line("3", 40.0, 124.0, 1),
                 line("1", 300.0, 100.0, 1), line("a", 320.0, 100.0, 0), line("2", 300.0, 112.0, 1),
                 line("3", 300.0, 124.0, 1), line("b", 404.0, 124.0, 0), line("4", 300.0, 136.0, 1), line("c", 320.0, 136.0, 0)];
        assert_eq!(code(&l)[1..], [format!("a\n\n{}b\nc", " ".repeat(14))]);
        let l = [line("1", 40.0, 100.0, 1), line("a", 60.0, 100.0, 0), line("2", 40.0, 112.0, 1), line("b", 60.0, 112.0, 0),
                 line("1", 40.0, 130.0, 1), line("c", 60.0, 130.0, 0), line("2", 40.0, 142.0, 1), line("d", 60.0, 142.0, 0)];
        assert_eq!(code(&l), ["a\nb", "c\nd"]);
    }

    #[test]
    fn split_words_are_joined_and_every_unit_has_an_edge() {
        let v = searchable(&[line("Daten-", 0.0, 10.0, 1), line("bank 𝑥", 0.0, 22.0, 1), line("E-", 0.0, 34.0, 1), line("Mail", 0.0, 46.0, 1)]);
        let t = v["text"].as_str().unwrap();
        assert_eq!(t, "Datenbank 𝑥\nE-\nMail\n");
        assert_eq!(v["x"].as_array().unwrap().len(), t.encode_utf16().count());
        assert_eq!(v["lines"][1][0], 5);
    }
}
