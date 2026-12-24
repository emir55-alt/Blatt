//! blatt-kern: ein Aufruf pro Auftrag. Vertrag: ../PROTOKOLL.md

mod felder;
mod marken;
mod seiten;
mod sichern;
mod text;

use mupdf::pdf::{Encryption, PdfDocument, PdfObject, PdfWriteOptions};
use mupdf::Buffer;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::io::{ErrorKind, Read, Write};
use std::sync::OnceLock;

/// From stdin after `--pw`. Never printed, never part of a message.
static PASSWORD: OnceLock<String> = OnceLock::new();

#[derive(Debug)]
pub struct Fail {
    code: &'static str,
    msg: String,
}

pub type R<T> = Result<T, Fail>;

pub fn fail<T>(code: &'static str, msg: impl Into<String>) -> R<T> {
    Err(Fail { code, msg: msg.into() })
}

impl From<mupdf::Error> for Fail {
    fn from(e: mupdf::Error) -> Self {
        Fail { code: "other", msg: format!("Die PDF-Bibliothek meldet einen Fehler: {e}") }
    }
}

impl From<std::io::Error> for Fail {
    fn from(e: std::io::Error) -> Self {
        let code = if e.kind() == ErrorKind::NotFound { "not_found" } else { "io" };
        Fail { code, msg: format!("Dateizugriff fehlgeschlagen: {e}") }
    }
}

#[derive(Deserialize)]
pub struct Put {
    nm: String,
    page: i32,
    rect: [f32; 4],
    source: String,
    /// The look of a stamp. A mark has none, its look is built here.
    #[serde(default)]
    ap: Option<String>,
    #[serde(default)]
    kind: Option<marken::Mark>,
    #[serde(default)]
    quads: Vec<[f32; 8]>,
    #[serde(default)]
    color: Option<[f32; 3]>,
    #[serde(default)]
    text: String,
}

impl Put {
    pub fn subtype(&self) -> &'static str {
        self.kind.map_or("Stamp", marken::Mark::subtype)
    }

    /// What goes into /Contents.
    pub fn contents(&self) -> String {
        match self.kind {
            Some(_) => self.text.clone(),
            None => serde_json::from_str::<Value>(&self.source)
                .ok()
                .and_then(|v| v["kasten"]["text"].as_str().map(str::to_owned))
                .unwrap_or_default(),
        }
    }

    pub fn quad_count(&self) -> usize {
        match self.kind {
            Some(marken::Mark::Note) | None => 0,
            Some(_) => self.quads.len(),
        }
    }
}

#[derive(Deserialize)]
pub struct Job {
    #[serde(default)]
    put: Vec<Put>,
    #[serde(default)]
    remove: Vec<String>,
    #[serde(default)]
    fields: Vec<FieldValue>,
    #[serde(default)]
    pages: Option<Pages>,
}

#[derive(Deserialize)]
pub struct Pages {
    /// Old indices in their new order, deleted ones are missing.
    order: Vec<i32>,
    /// New index to the new absolute /Rotate.
    #[serde(default)]
    rotate: HashMap<String, i32>,
}

#[derive(Deserialize)]
pub struct FieldValue {
    name: String,
    value: String,
    /// Radio buttons that share one on-value: which widget of the group, in the order of `open`.
    #[serde(default)]
    widget: Option<usize>,
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = std::panic::catch_unwind(move || run(&args))
        .unwrap_or_else(|_| fail("other", "Interner Fehler im Kern."));
    let (out, status) = match result {
        Ok(v) => (v, 0),
        Err(f) => (json!({"ok": false, "code": f.code, "error": f.msg}), 1),
    };
    println!("{out}");
    std::process::exit(status);
}

fn run(args: &[String]) -> R<Value> {
    let mut a: Vec<&str> = args.iter().map(String::as_str).collect();
    if a.first() == Some(&"--pw") {
        a.remove(0);
        let mut line = String::new();
        std::io::stdin().read_line(&mut line)?;
        let _ = PASSWORD.set(line.trim_end_matches(['\r', '\n']).to_owned());
    }
    match a[..] {
        ["open", pdf] => open(pdf),
        ["index", pdf] => text::index(pdf),
        ["plain", pdf] => plain(pdf),
        ["save", pdf, job] => sichern::save(pdf, &read_job(job)?, None),
        ["save", pdf, job, "--out", out] => sichern::save(pdf, &read_job(job)?, Some(out)),
        ["export", pdf, job, out] => sichern::export(pdf, &read_job(job)?, out),
        _ => fail("other", "Unbekannter Aufruf."),
    }
}

/// Raw PDF bytes on stdout, for passwords PDFKit cannot take. Never a file.
fn plain(pdf: &str) -> R<Value> {
    let doc = open_doc(pdf)?;
    let mut options = PdfWriteOptions::default();
    options.set_encryption(Encryption::None);
    let mut out = std::io::stdout().lock();
    doc.write_to_with_options(&mut out, options)?;
    out.flush()?;
    std::process::exit(0);
}

fn read_job(path: &str) -> R<Job> {
    let bytes = std::fs::read(path)?;
    let job: Job = serde_json::from_slice(&bytes)
        .or_else(|e| fail("other", format!("Der Auftrag ist nicht lesbar: {e}")))?;
    let mut seen = HashSet::new();
    for p in &job.put {
        if p.nm.is_empty() || !seen.insert(&p.nm) {
            return fail("other", "Der Auftrag enthält einen leeren oder doppelten Namen.");
        }
        if !p.rect.iter().all(|v| v.is_finite()) {
            return fail("other", "Der Auftrag enthält ein ungültiges Rechteck.");
        }
        if p.kind.is_none() && p.ap.is_none() {
            return fail("other", "Im Auftrag fehlt das Aussehen eines Feldes.");
        }
        if p.kind.is_some_and(|k| k != marken::Mark::Note) && p.quads.is_empty() {
            return fail("other", "Im Auftrag fehlen die Vierecke einer Marke.");
        }
        if !p.quads.iter().flatten().all(|v| v.is_finite()) || !p.color.iter().flatten().all(|v| (0.0..=1.0).contains(v)) {
            return fail("other", "Der Auftrag enthält eine ungültige Marke.");
        }
    }
    let mut fields = HashSet::new();
    if !job.fields.iter().all(|f| fields.insert(&f.name)) {
        return fail("other", "Der Auftrag nennt ein Formularfeld doppelt.");
    }
    Ok(job)
}

pub fn open_doc(path: &str) -> R<PdfDocument> {
    let opened = if path == "-" {
        let mut bytes = Vec::new();
        std::io::stdin().read_to_end(&mut bytes)?;
        PdfDocument::from_bytes(&bytes)
    } else {
        std::fs::metadata(path)?;
        PdfDocument::open(path)
    };
    let mut doc = opened.or_else(|e| fail("other", format!("Die Datei ist kein lesbares PDF: {e}")))?;
    if doc.needs_password()? {
        let Some(password) = PASSWORD.get() else {
            return fail("password", "Die Datei ist mit einem Passwort geschützt.");
        };
        if !doc.authenticate(password)? {
            return fail("password_wrong", "Das Passwort ist falsch.");
        }
    }
    Ok(doc)
}

pub fn is_encrypted(doc: &PdfDocument) -> R<bool> {
    Ok(match doc.trailer()?.get_dict("Encrypt")? {
        Some(o) => !o.is_null()?,
        None => false,
    })
}

/// Every annotation dictionary of every page, with its page number.
pub fn all_annots(doc: &PdfDocument) -> R<Vec<(i32, PdfObject)>> {
    let mut out = Vec::new();
    for p in 0..doc.page_count()? {
        let Some(arr) = doc.find_page(p)?.get_dict("Annots")? else { continue };
        for i in 0..arr.len()? {
            if let Some(a) = arr.get_array(i as i32)? {
                out.push((p, a));
            }
        }
    }
    Ok(out)
}

pub fn text_of(dict: &PdfObject, key: &str) -> R<Option<String>> {
    Ok(match dict.get_dict(key)? {
        Some(o) if o.is_string()? => Some(o.as_string()?),
        _ => None,
    })
}

/// Blatt's own annotations (those with /BlattSource), each under a name that is unique in the file.
/// Usually that is /NM. Another program can copy a box or a whole page, or drop /NM: then the
/// name gets page and position attached, so that one box can be changed without touching its twin.
pub fn own_annots(doc: &PdfDocument) -> R<Vec<(i32, String, PdfObject)>> {
    let mut own = Vec::new();
    for (page, a) in all_annots(doc)? {
        if text_of(&a, "BlattSource")?.is_some() {
            own.push((page, text_of(&a, "NM")?.unwrap_or_default(), a));
        }
    }
    let mut total: HashMap<String, usize> = HashMap::new();
    for (_, nm, _) in &own {
        *total.entry(nm.clone()).or_default() += 1;
    }
    let mut seen: HashMap<(i32, String), usize> = HashMap::new();
    for (page, nm, _) in &mut own {
        if nm.is_empty() || total[nm.as_str()] > 1 {
            let k = seen.entry((*page, nm.clone())).or_default();
            *nm = format!("{nm}~{page}~{k}");
            *k += 1;
        }
    }
    Ok(own)
}

/// /Rect as it stands in the file, rounded to four places.
pub fn rect_of(dict: &PdfObject) -> R<Option<[f64; 4]>> {
    let Some(r) = dict.get_dict("Rect")? else { return Ok(None) };
    let mut rect = [0.0f64; 4];
    for (i, v) in rect.iter_mut().enumerate() {
        let x = match r.get_array(i as i32)? {
            Some(o) => o.as_float()?,
            None => 0.0,
        };
        *v = (x as f64 * 10_000.0).round() / 10_000.0;
    }
    Ok(Some(rect))
}

fn open(pdf: &str) -> R<Value> {
    let doc = open_doc(pdf)?;
    let mut annots = Vec::new();
    for (page, nm, a) in own_annots(&doc)? {
        let Some(source) = text_of(&a, "BlattSource")? else { continue };
        let Some(rect) = rect_of(&a)? else { continue };
        annots.push(json!({"nm": nm, "page": page, "rect": rect, "source": source}));
    }
    let fields = felder::list(&doc)?;
    let marks = marken::foreign(&doc)?;
    let encrypted = is_encrypted(&doc)?;
    // Asked last: MuPDF may only notice a broken file while the pages are being read.
    let incremental_ok = !encrypted && doc.can_be_saved_incrementally();
    Ok(json!({"ok": true, "encrypted": encrypted, "incremental_ok": incremental_ok, "annots": annots, "fields": fields, "marks": marks}))
}

pub fn array(doc: &PdfDocument, v: &[f32]) -> R<PdfObject> {
    let mut a = doc.new_array()?;
    for x in v {
        a.array_push(PdfObject::new_real(*x)?)?;
    }
    Ok(a)
}

/// The /Matrix that turns a form against /Rotate, so that it reads upright.
pub fn upright(rotate: i32) -> [f32; 6] {
    match rotate {
        90 => [0.0, 1.0, -1.0, 0.0, 0.0, 0.0],
        180 => [-1.0, 0.0, 0.0, -1.0, 0.0, 0.0],
        270 => [0.0, -1.0, 1.0, 0.0, 0.0, 0.0],
        _ => [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
    }
}

/// Page 1 of the Swift PDF becomes a Form XObject in `doc`, counter-rotated against /Rotate.
fn import_form(doc: &mut PdfDocument, ap_pdf: &str, rotate: i32) -> R<PdfObject> {
    let src = open_doc(ap_pdf)?;
    let page = src.find_page(0)?;
    let Some(mb) = page.get_dict_inheritable("MediaBox")? else {
        return fail("other", "Das Aussehen hat keine Seitengröße.");
    };
    let mut bbox = [0.0f32; 4];
    for (i, v) in bbox.iter_mut().enumerate() {
        let Some(n) = mb.get_array(i as i32)? else {
            return fail("other", "Das Aussehen hat keine gültige Seitengröße.");
        };
        *v = n.as_float()?;
    }
    let mut bytes = Vec::new();
    if let Some(c) = page.get_dict("Contents")? {
        if c.is_array()? {
            for i in 0..c.len()? {
                if let Some(part) = c.get_array(i as i32)? {
                    bytes.extend(part.read_stream()?);
                    bytes.push(b'\n');
                }
            }
        } else {
            bytes = c.read_stream()?;
        }
    }
    // Every appearance needs /Resources, otherwise PDFKit paints strokes grey.
    let resources = match page.get_dict_inheritable("Resources")? {
        Some(res) => {
            let res = if res.is_indirect()? { res.resolve()?.unwrap_or(res) } else { res };
            doc.graft_object(&res)?
        }
        None => doc.new_dict()?,
    };
    let mut d = doc.new_dict()?;
    d.dict_put("Type", PdfObject::new_name("XObject")?)?;
    d.dict_put("Subtype", PdfObject::new_name("Form")?)?;
    d.dict_put("BBox", array(doc, &bbox)?)?;
    d.dict_put("Matrix", array(doc, &upright(rotate))?)?;
    d.dict_put("Resources", resources)?;
    let buf = Buffer::from_bytes(&bytes)?;
    Ok(doc.add_stream(&buf, Some(&d), false)?)
}

/// Twins get their unique name written first, so that it still holds after one of them is gone
/// or their pages have moved.
fn name_twins(doc: &PdfDocument) -> R<()> {
    for (_, name, mut a) in own_annots(doc)? {
        if text_of(&a, "NM")?.unwrap_or_default() != name {
            a.dict_put("NM", PdfObject::new_string(&name)?)?;
        }
    }
    Ok(())
}

/// Only Blatt's own annotations are ever removed: a foreign one with the same name stays.
fn remove_annots(doc: &PdfDocument, names: &HashSet<&str>) -> R<()> {
    for p in 0..doc.page_count()? {
        let Some(mut arr) = doc.find_page(p)?.get_dict("Annots")? else { continue };
        for i in (0..arr.len()?).rev() {
            let Some(a) = arr.get_array(i as i32)? else { continue };
            if text_of(&a, "BlattSource")?.is_some() && text_of(&a, "NM")?.is_some_and(|n| names.contains(n.as_str())) {
                arr.array_delete(i as i32)?;
            }
        }
    }
    Ok(())
}

/// Written as a raw dictionary: MuPDF's annotation API would replace our appearance with its own.
fn add_annot(doc: &mut PdfDocument, put: &Put) -> R<()> {
    let mut page_obj = doc.find_page(put.page)?;
    let mut d = doc.new_dict()?;
    d.dict_put("Type", PdfObject::new_name("Annot")?)?;
    d.dict_put("Subtype", PdfObject::new_name(put.subtype())?)?;
    d.dict_put("Rect", array(doc, &put.rect)?)?;
    d.dict_put("NM", PdfObject::new_string(&put.nm)?)?;
    d.dict_put("Contents", PdfObject::new_string(&put.contents())?)?;
    d.dict_put("BlattSource", PdfObject::new_string(&put.source)?)?;
    let rotate = match page_obj.get_dict_inheritable("Rotate")? {
        Some(r) => r.as_int()?.rem_euclid(360),
        None => 0,
    };
    // Print. A note on an unrotated page also keeps its size and stays upright (NoZoom, NoRotate);
    // on a rotated one its /Matrix does that, because PDFKit and MuPDF's baking ignore NoRotate.
    let flags = if put.kind == Some(marken::Mark::Note) && rotate == 0 { 4 | 8 | 16 } else { 4 };
    d.dict_put("F", PdfObject::new_int(flags)?)?;
    d.dict_put("P", page_obj.try_clone()?)?;
    let form = match put.kind {
        Some(mark) => marken::write(doc, &mut d, put, mark, rotate)?,
        None => {
            d.dict_put("Name", PdfObject::new_name("BlattText")?)?;
            import_form(doc, put.ap.as_deref().unwrap_or_default(), rotate)?
        }
    };
    let mut ap = doc.new_dict()?;
    ap.dict_put("N", form)?;
    d.dict_put("AP", ap)?;
    let annot = doc.add_object(&d)?;
    // Always a fresh array: several pages may share one, and appending there would put the box on each.
    let mut arr = doc.new_array()?;
    if let Some(old) = page_obj.get_dict("Annots")? {
        if old.is_array()? {
            for i in 0..old.len()? {
                if let Some(a) = old.get_array(i as i32)? {
                    arr.array_push(a)?;
                }
            }
        }
    }
    arr.array_push(annot)?;
    page_obj.dict_put("Annots", arr)?;
    Ok(())
}

pub fn apply(doc: &mut PdfDocument, job: &Job) -> R<()> {
    name_twins(doc)?;
    if let Some(p) = &job.pages {
        seiten::rearrange(doc, p)?;
    }
    let pages = doc.page_count()?;
    if job.put.iter().any(|p| p.page < 0 || p.page >= pages) {
        return fail("other", "Der Auftrag nennt eine Seite, die es nicht gibt.");
    }
    let names: HashSet<&str> =
        job.remove.iter().map(String::as_str).chain(job.put.iter().map(|p| p.nm.as_str())).collect();
    felder::set(doc, &job.fields)?;
    remove_annots(doc, &names)?;
    for put in &job.put {
        add_annot(doc, put)?;
    }
    Ok(())
}
