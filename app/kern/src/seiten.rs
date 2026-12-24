//! Seiten umstellen, drehen und löschen. Der Seitenbaum wird dabei flach.

use crate::{fail, Pages, R};
use mupdf::pdf::{PdfDocument, PdfObject};
use std::collections::HashSet;

/// Seitenobjekt-Nummern in der Reihenfolge, die nach dem Umbau stehen muss.
pub fn planned(doc: &PdfDocument, p: &Pages) -> R<Vec<i32>> {
    let n = doc.page_count()?;
    let mut seen = HashSet::new();
    if p.order.is_empty() || !p.order.iter().all(|&i| i >= 0 && i < n && seen.insert(i)) {
        return fail("other", "Der Auftrag nennt eine ungültige Seitenfolge.");
    }
    if p.rotate.values().any(|g| ![0, 90, 180, 270].contains(g)) {
        return fail("other", "Der Auftrag nennt eine ungültige Drehung.");
    }
    p.order.iter().map(|&i| Ok(doc.find_page(i)?.as_indirect()?)).collect()
}

pub fn rearrange(doc: &mut PdfDocument, p: &Pages) -> R<()> {
    planned(doc, p)?;
    let n = doc.page_count()?;
    // Alle Seiten holen, bevor der Baum angefasst wird.
    let mut all = (0..n).map(|i| doc.find_page(i)).collect::<Result<Vec<_>, _>>()?;
    let Some(mut root) = doc.trailer()?.get_dict("Root")?.and_then(|r| r.get_dict("Pages").ok().flatten()) else {
        return fail("other", "Die PDF hat keinen Seitenbaum.");
    };
    let mut kids = doc.new_array()?;
    for (new, &old) in p.order.iter().enumerate() {
        let page = &mut all[old as usize];
        // Was vom alten Elternknoten geerbt war, muss an der Seite selbst stehen.
        for key in ["MediaBox", "CropBox", "Resources", "Rotate"] {
            if page.get_dict(key)?.is_none() {
                if let Some(v) = page.get_dict_inheritable(key)? {
                    page.dict_put(key, v)?;
                }
            }
        }
        if let Some(&g) = p.rotate.get(&new.to_string()) {
            page.dict_put("Rotate", PdfObject::new_int(g)?)?;
        }
    }
    let kept: HashSet<i32> = p.order.iter().copied().collect();
    drop_deleted(doc, &mut all, &kept)?;
    for &old in &p.order {
        all[old as usize].dict_put("Parent", root.try_clone()?)?;
        kids.array_push(all[old as usize].try_clone()?)?;
    }
    root.dict_put("Kids", kids)?;
    root.dict_put("Count", PdfObject::new_int(p.order.len() as i32)?)?;
    Ok(())
}

fn numbers(arr: Option<PdfObject>) -> R<Vec<PdfObject>> {
    let mut out = Vec::new();
    if let Some(a) = arr {
        for i in 0..a.len()? {
            if let Some(o) = a.get_array(i as i32)? {
                out.push(o);
            }
        }
    }
    Ok(out)
}

fn remove_ref(arr: Option<PdfObject>, num: i32) -> R<()> {
    let Some(mut a) = arr else { return Ok(()) };
    for i in (0..a.len()?).rev() {
        if let Some(o) = a.get_array(i as i32)? {
            if o.as_indirect()? == num {
                a.array_delete(i as i32)?;
            }
        }
    }
    Ok(())
}

/// Gelöschte Seiten: ihre Widgets aus dem Formular, ihr Inhalt von der Seite (Verweise wie
/// Lesezeichen halten das Seitenobjekt sonst samt Inhalt im Export).
fn drop_deleted(doc: &PdfDocument, all: &mut [PdfObject], kept: &HashSet<i32>) -> R<()> {
    let mut alive = HashSet::new();
    for &i in kept {
        for a in numbers(all[i as usize].get_dict("Annots")?)? {
            alive.insert(a.as_indirect()?);
        }
    }
    let form = doc.trailer()?.get_dict("Root")?.and_then(|r| r.get_dict("AcroForm").ok().flatten());
    for (i, page) in all.iter_mut().enumerate() {
        if kept.contains(&(i as i32)) {
            continue;
        }
        if let Some(form) = &form {
            for a in numbers(page.get_dict("Annots")?)? {
                let widget = a.get_dict("Subtype")?.is_some_and(|s| s.as_name().is_ok_and(|n| n == b"Widget"));
                if !widget || alive.contains(&a.as_indirect()?) {
                    continue;
                }
                // Das Widget aus seiner Gruppe, und jede Gruppe, die dadurch leer wird, mit.
                let mut node = a;
                for _ in 0..32 {
                    let num = node.as_indirect()?;
                    remove_ref(form.get_dict("CO")?, num)?;
                    let Some(parent) = node.get_dict("Parent")? else {
                        remove_ref(form.get_dict("Fields")?, num)?;
                        break;
                    };
                    remove_ref(parent.get_dict("Kids")?, num)?;
                    if parent.get_dict("Kids")?.map_or(Ok(0), |k| k.len())? > 0 {
                        break;
                    }
                    node = parent;
                }
            }
        }
        for key in ["Annots", "Contents", "Resources", "Thumb"] {
            page.dict_delete(key)?;
        }
    }
    Ok(())
}
