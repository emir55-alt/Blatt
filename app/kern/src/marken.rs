//! Textmarken und Notizen: eigene schreiben (mit Aussehen), fremde nur lesen.

use crate::{all_annots, array, text_of, upright, Put, R};
use mupdf::pdf::{PdfDocument, PdfObject};
use mupdf::Buffer;
use serde::Deserialize;
use serde_json::{json, Value};

#[derive(Deserialize, Clone, Copy, PartialEq)]
#[serde(rename_all = "lowercase")]
pub enum Mark {
    Highlight,
    Underline,
    Strike,
    Note,
}

impl Mark {
    pub fn subtype(self) -> &'static str {
        match self {
            Mark::Highlight => "Highlight",
            Mark::Underline => "Underline",
            Mark::Strike => "StrikeOut",
            Mark::Note => "Text",
        }
    }
}

const YELLOW: [f32; 3] = [1.0, 0.85, 0.0];

/// The entries of a mark that a stamp does not have, and its look as a Form XObject. All of it
/// stays in PDF user space (/BBox = /Rect), so a rotated page or a shifted CropBox needs nothing.
pub fn write(doc: &mut PdfDocument, d: &mut PdfObject, put: &Put, mark: Mark, rotate: i32) -> R<PdfObject> {
    let color = put.color.unwrap_or(YELLOW);
    d.dict_put("C", array(doc, &color)?)?;
    let mut resources = doc.new_dict()?;
    let mut form = doc.new_dict()?;
    form.dict_put("Type", PdfObject::new_name("XObject")?)?;
    form.dict_put("Subtype", PdfObject::new_name("Form")?)?;
    let [x0, y0, x1, y1] = put.rect;
    let (x0, y0, x1, y1) = (x0.min(x1), y0.min(y1), x0.max(x1), y0.max(y1));
    form.dict_put("BBox", array(doc, &[x0, y0, x1, y1])?)?;
    let [r, g, b] = color;
    let mut s = format!("{r:.4} {g:.4} {b:.4} rg\n");

    if mark == Mark::Note {
        d.dict_put("Name", PdfObject::new_name("Comment")?)?;
        // A sheet with a folded corner and three lines, upright on screen.
        if rotate != 0 {
            form.dict_put("Matrix", array(doc, &upright(rotate))?)?;
        }
        let (w, h) = (x1 - x0, y1 - y0);
        let at = |u: f32, v: f32| format!("{:.3} {:.3}", x0 + u * w, y0 + v * h);
        s += &format!(
            "0.25 G {:.3} w 1 j\n{} m {} l {} l {} l {} l h B\n{} m {} l {} l S\n",
            w.min(h) * 0.06,
            at(0.08, 0.06), at(0.92, 0.06), at(0.92, 0.68), at(0.66, 0.94), at(0.08, 0.94),
            at(0.66, 0.94), at(0.66, 0.68), at(0.92, 0.68),
        );
        for v in [0.54, 0.39, 0.24] {
            s += &format!("{} m {} l S\n", at(0.24, v), at(0.76, v));
        }
    } else {
        let mut points = doc.new_array()?;
        for q in &put.quads {
            for v in q {
                points.array_push(PdfObject::new_real(*v)?)?;
            }
            // Top left, top right, bottom left, bottom right as seen on the page.
            let [tlx, tly, trx, try_, blx, bly, brx, bry] = *q;
            let corners = if mark == Mark::Highlight {
                [(tlx, tly), (trx, try_), (brx, bry), (blx, bly)]
            } else {
                let height = if mark == Mark::Underline { 0.08 } else { 0.41 };
                let (ux, uy) = (tlx - blx, tly - bly);
                let len = ux.hypot(uy);
                let half = (len * 0.07).clamp(0.4, 6.0) / 2.0;
                let (hx, hy) = if len > 0.0 { (ux / len * half, uy / len * half) } else { (0.0, half) };
                let (ax, ay) = (blx + ux * height, bly + uy * height);
                let (ex, ey) = (brx + (trx - brx) * height, bry + (try_ - bry) * height);
                [(ax + hx, ay + hy), (ex + hx, ey + hy), (ex - hx, ey - hy), (ax - hx, ay - hy)]
            };
            // One fill per quad: overlapping lines must not cancel each other out.
            for (i, (x, y)) in corners.iter().enumerate() {
                s += &format!("{x:.3} {y:.3} {}\n", if i == 0 { "m" } else { "l" });
            }
            s += "h f\n";
        }
        d.dict_put("QuadPoints", points)?;
        if mark == Mark::Highlight {
            // Multiply keeps the text under the marker readable.
            let mut multiply = doc.new_dict()?;
            multiply.dict_put("Type", PdfObject::new_name("ExtGState")?)?;
            multiply.dict_put("BM", PdfObject::new_name("Multiply")?)?;
            let mut states = doc.new_dict()?;
            states.dict_put("M", multiply)?;
            resources.dict_put("ExtGState", states)?;
            s.insert_str(0, "/M gs\n");
        }
    }
    form.dict_put("Resources", resources)?;
    let buf = Buffer::from_bytes(s.as_bytes())?;
    Ok(doc.add_stream(&buf, Some(&form), false)?)
}

/// An array of finite numbers, anything else is None.
fn numbers(o: Option<PdfObject>) -> R<Option<Vec<f32>>> {
    let Some(a) = o else { return Ok(None) };
    if !a.is_array()? {
        return Ok(None);
    }
    let mut out = Vec::new();
    for i in 0..a.len()? {
        match a.get_array(i as i32)? {
            Some(n) if n.is_number()? && n.as_float()?.is_finite() => out.push(n.as_float()?),
            _ => return Ok(None),
        }
    }
    Ok(Some(out))
}

fn round(v: f32) -> f64 {
    (v as f64 * 10_000.0).round() / 10_000.0
}

fn foreign_mark(page: i32, a: &PdfObject) -> R<Option<Value>> {
    let Some(subtype) = a.get_dict("Subtype")? else { return Ok(None) };
    let kind = match subtype.as_name()?.as_slice() {
        b"Highlight" => "highlight",
        b"Underline" | b"Squiggly" => "underline",
        b"StrikeOut" => "strike",
        b"Text" => "note",
        _ => return Ok(None),
    };
    let flags = a.get_dict("F")?.map_or(Ok(0), |f| f.as_int())?;
    // Hidden or NoView.
    if a.get_dict("BlattSource")?.is_some() || flags & (2 | 32) != 0 {
        return Ok(None);
    }
    let Some(&[ax, ay, bx, by]) = numbers(a.get_dict("Rect")?)?.as_deref() else { return Ok(None) };
    let rect = [ax.min(bx), ay.min(by), ax.max(bx), ay.max(by)].map(round);
    let mut quads = Vec::new();
    if kind != "note" {
        let Some(points) = numbers(a.get_dict("QuadPoints")?)? else { return Ok(None) };
        if points.is_empty() || points.len() % 8 != 0 {
            return Ok(None);
        }
        quads = points.chunks(8).map(|q| q.iter().map(|&v| round(v)).collect::<Vec<_>>()).collect();
    }
    let color = numbers(a.get_dict("C")?)?.and_then(|c| match c[..] {
        [g] => Some([g, g, g]),
        [r, g, b] => Some([r, g, b]),
        [c, m, y, k] => Some([c, m, y].map(|v| (1.0 - v) * (1.0 - k))),
        _ => None,
    });
    let color = color.map(|c| c.map(|v| round(v.clamp(0.0, 1.0))));
    let text = text_of(a, "Contents")?.unwrap_or_default();
    Ok(Some(json!({"page": page, "kind": kind, "rect": rect, "quads": quads, "color": color, "text": text})))
}

/// Marks of other programs. A broken one is skipped, it never stops the file from opening.
pub fn foreign(doc: &PdfDocument) -> R<Vec<Value>> {
    Ok(all_annots(doc)?.iter().filter_map(|(page, a)| foreign_mark(*page, a).ok().flatten()).collect())
}
