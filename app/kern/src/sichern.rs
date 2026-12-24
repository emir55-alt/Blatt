//! Die einzige Stelle, die Dateien schreibt: Kopie im Zielordner, ändern, neu öffnen
//! und prüfen, erst dann über das Ziel umbenennen.

use crate::{all_annots, apply, fail, felder, is_encrypted, open_doc, seiten, text_of, Fail, Job, R};
use mupdf::pdf::{Encryption, PdfDocument, PdfObject, PdfWriteOptions};
use serde_json::{json, Value};
use std::fs::{self, File};
use std::os::macos::fs::MetadataExt as _;
use std::os::unix::fs::{MetadataExt, PermissionsExt as _};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

/// UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND ("Geschützt" im Finder).
const LOCKED: u32 = 0x0000_0002 | 0x0002_0000 | 0x0000_0004 | 0x0004_0000;

/// A scratch file next to the target. Gone on every way out, unless it was renamed.
struct Temp(PathBuf);

impl Temp {
    fn next_to(target: &Path, tag: &str) -> Temp {
        let dir = target.parent().unwrap_or(Path::new("."));
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0);
        Temp(dir.join(format!(".blatt-{}-{nanos}-{tag}.pdf", std::process::id())))
    }

    fn path(&self) -> R<&str> {
        utf8(&self.0)
    }

    fn rename_over(&self, target: &Path) -> R<()> {
        File::open(&self.0)?.sync_all()?;
        fs::rename(&self.0, target)?;
        // Best effort: make the rename itself durable.
        if let Some(dir) = target.parent() {
            let _ = File::open(dir).and_then(|d| d.sync_all());
        }
        Ok(())
    }
}

impl Drop for Temp {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}

fn utf8(p: &Path) -> R<&str> {
    match p.to_str() {
        Some(s) => Ok(s),
        None => fail("io", "Der Dateipfad ist nicht lesbar."),
    }
}

/// Follow symlinks, so that the real file is replaced and not the link.
fn resolve(path: &str) -> R<PathBuf> {
    let p = Path::new(path);
    if p.exists() {
        return Ok(p.canonicalize()?);
    }
    let Some(name) = p.file_name() else { return fail("io", "Der Zielpfad ist ungültig.") };
    let dir = p.parent().filter(|d| !d.as_os_str().is_empty()).unwrap_or(Path::new("."));
    Ok(dir.canonicalize()?.join(name))
}

fn same_file(a: &Path, b: &Path) -> bool {
    match (fs::metadata(a), fs::metadata(b)) {
        (Ok(a), Ok(b)) => a.dev() == b.dev() && a.ino() == b.ino(),
        _ => false,
    }
}

fn stamp(p: &Path) -> R<(u64, u64, i64, i64)> {
    let m = fs::metadata(p)?;
    Ok((m.ino(), m.len(), m.mtime(), m.mtime_nsec()))
}

struct Source {
    path: PathBuf,
    doc: PdfDocument,
    pages: i32,
    incremental: bool,
    /// A protected copy that Blatt wrote itself: it may be written anew as a whole.
    own_copy: bool,
}

fn source(pdf: &str) -> R<Source> {
    let doc = open_doc(pdf)?;
    let pages = doc.page_count()?;
    // Read every page first: MuPDF may only notice a broken file then.
    all_annots(&doc)?;
    let encrypted = is_encrypted(&doc)?;
    let sound = doc.can_be_saved_incrementally();
    let marked = match doc.trailer()?.get_dict("Root")? {
        Some(root) => root.get_dict(OWN)?.is_some(),
        None => false,
    };
    Ok(Source { path: resolve(pdf)?, doc, pages, incremental: sound && !encrypted, own_copy: sound && encrypted && marked })
}

/// Catalog key of a file that Blatt wrote as a whole.
const OWN: &str = "BlattKopie";

fn write(doc: &PdfDocument, path: &str, incremental: bool, garbage: i32) -> R<()> {
    let mut o = PdfWriteOptions::default();
    o.set_compress(true).set_encryption(Encryption::Keep);
    if incremental {
        o.set_incremental(true);
    } else {
        o.set_garbage_level(garbage);
    }
    doc.save_with_options(path, o)
        .or_else(|e| fail("io", format!("Die Datei konnte nicht geschrieben werden: {e}")))
}

/// Copy the original into `tmp`, apply the job there, reopen and check the result.
fn apply_into(mut src: Source, job: &Job, tmp: &Temp) -> R<()> {
    let meta = fs::metadata(&src.path)?;
    let planned = match &job.pages {
        Some(p) => Some(seiten::planned(&src.doc, p)?),
        None => None,
    };
    let pages = planned.as_ref().map_or(src.pages, |p| p.len() as i32);
    if meta.st_flags() & LOCKED != 0 {
        // fs::copy would copy the lock too, and the scratch file could never be removed.
        fs::write(&tmp.0, fs::read(&src.path)?)?;
    } else {
        fs::copy(&src.path, &tmp.0)?;
    }
    let mode = fs::metadata(&tmp.0)?.permissions().mode();
    if mode & 0o200 == 0 {
        fs::set_permissions(&tmp.0, fs::Permissions::from_mode(mode | 0o200))?;
    }
    if src.incremental {
        let mut doc = open_doc(tmp.path()?)?;
        apply(&mut doc, job)?;
        write(&doc, tmp.path()?, true, 0)?;
    } else {
        apply(&mut src.doc, job)?;
        if let Some(mut root) = src.doc.trailer()?.get_dict("Root")? {
            root.dict_put(OWN, PdfObject::new_bool(true))?;
        }
        write(&src.doc, tmp.path()?, false, 2)?;
    }
    if mode & 0o200 == 0 {
        fs::set_permissions(&tmp.0, fs::Permissions::from_mode(mode))?;
    }
    verify(tmp.path()?, job, pages, planned.as_deref().filter(|_| src.incremental), src.incremental)?;
    if src.incremental && !fs::read(&tmp.0)?.starts_with(&fs::read(&src.path)?) {
        return fail("verify", "Prüfung fehlgeschlagen: Der ursprüngliche Inhalt wurde verändert.");
    }
    Ok(())
}

fn verify(path: &str, job: &Job, pages: i32, order: Option<&[i32]>, incremental: bool) -> R<()> {
    let bad = |what: &str| -> Fail {
        Fail { code: "verify", msg: format!("Prüfung nach dem Sichern fehlgeschlagen: {what}") }
    };
    let doc = open_doc(path).map_err(|e| bad(&e.msg))?;
    if doc.page_count()? != pages {
        return Err(bad("Die Seitenzahl stimmt nicht."));
    }
    // A full rewrite renumbers the objects, so the order can only be compared after appending.
    for (i, num) in order.into_iter().flatten().enumerate() {
        if doc.find_page(i as i32)?.as_indirect()? != *num {
            return Err(bad("Die Seitenfolge stimmt nicht."));
        }
    }
    for (i, want) in job.pages.iter().flat_map(|p| &p.rotate) {
        let page = doc.find_page(i.parse().map_err(|_| bad("Die Drehung stimmt nicht."))?)?;
        let got = page.get_dict_inheritable("Rotate")?.map_or(Ok(0), |r| r.as_int())?;
        if got.rem_euclid(360) != *want {
            return Err(bad("Eine Seite ist falsch gedreht."));
        }
    }
    let mut found = Vec::new();
    for (page, a) in all_annots(&doc)? {
        let Some(nm) = text_of(&a, "NM")? else { continue };
        let has_look = match a.get_dict("AP")?.and_then(|d| d.get_dict("N").ok().flatten()) {
            Some(n) => n.is_stream()?,
            None => false,
        };
        found.push((nm, page, has_look, a));
    }
    for put in &job.put {
        let hits: Vec<_> = found.iter().filter(|f| f.0 == put.nm).collect();
        let a = match hits[..] {
            [(_, page, true, a)] if *page == put.page => a,
            _ => return Err(bad("Ein Feld fehlt oder ist doppelt.")),
        };
        let subtype = a.get_dict("Subtype")?.is_some_and(|s| s.as_name().is_ok_and(|n| n == put.subtype().as_bytes()));
        let points = a.get_dict("QuadPoints")?.map_or(Ok(0), |q| q.len())?;
        if !subtype || points != put.quad_count() * 8 || text_of(a, "Contents")?.unwrap_or_default() != put.contents() {
            return Err(bad("Ein Feld wurde falsch geschrieben."));
        }
    }
    let gone = |nm: &String| job.put.iter().any(|p| &p.nm == nm) || found.iter().all(|f| &f.0 != nm);
    if !job.remove.iter().all(gone) {
        return Err(bad("Ein gelöschtes Feld ist noch da."));
    }
    if !felder::holds(&doc, &job.fields)? {
        return Err(bad("Ein Formularfeld hat nicht den neuen Wert."));
    }
    // A broken appended section would be repaired silently and show up here.
    if incremental && !doc.can_be_saved_incrementally() {
        return Err(bad("Die gespeicherte Datei ist beschädigt."));
    }
    Ok(())
}

pub fn save(pdf: &str, job: &Job, out: Option<&str>) -> R<Value> {
    let src = source(pdf)?;
    let target = match out {
        Some(o) => resolve(o)?,
        None => src.path.clone(),
    };
    let in_place = out.is_none() || same_file(&src.path, &target);
    if in_place {
        if !src.incremental && !src.own_copy {
            return fail("no_incremental", "Diese Datei lässt sich nur als Kopie sichern.");
        }
        let meta = fs::metadata(&src.path)?;
        if meta.st_flags() & LOCKED != 0 || meta.permissions().mode() & 0o222 == 0 {
            return fail("io", "Die Datei ist schreibgeschützt.");
        }
        if job.put.is_empty() && job.remove.is_empty() && job.fields.is_empty() && job.pages.is_none() {
            return Ok(json!({"ok": true}));
        }
    }
    let original = src.path.clone();
    let before = stamp(&original)?;
    let tmp = Temp::next_to(&target, "neu");
    apply_into(src, job, &tmp)?;
    if in_place && stamp(&original)? != before {
        return fail("io", "Die Datei wurde währenddessen von einem anderen Programm geändert.");
    }
    tmp.rename_over(&target)?;
    Ok(json!({"ok": true}))
}

pub fn export(pdf: &str, job: &Job, out: &str) -> R<Value> {
    let src = source(pdf)?;
    let target = resolve(out)?;
    if same_file(&src.path, &target) {
        return fail("io", "Der Export darf das Original nicht überschreiben.");
    }
    let pages = job.pages.as_ref().map_or(src.pages, |p| p.order.len() as i32);
    let edited = Temp::next_to(&target, "stand");
    apply_into(src, job, &edited)?;

    let flat = Temp::next_to(&target, "fest");
    let mut doc = open_doc(edited.path()?)?;
    doc.bake(true, true)?;
    write(&doc, flat.path()?, false, 3)?;

    let check = open_doc(flat.path()?)?;
    let mut left = 0;
    for i in 0..check.page_count()? {
        let page = check.load_pdf_page(i)?;
        left += page.annotations().count() + page.widgets().count();
    }
    if check.page_count()? != pages || left != 0 {
        return fail("verify", "Prüfung nach dem Export fehlgeschlagen.");
    }
    flat.rename_over(&target)?;
    Ok(json!({"ok": true}))
}
