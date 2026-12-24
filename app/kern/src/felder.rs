//! Formularfelder: auflisten und Werte setzen. Das Aussehen erzeugt MuPDF.

use crate::{fail, rect_of, FieldValue, R};
use mupdf::pdf::{PdfDocument, PdfObject, PdfWidget, WidgetType};
use serde_json::{json, Value};
use mupdf::Buffer;
use std::collections::{HashMap, HashSet};

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Text,
    Checkbox,
    Radio,
    Choice,
}

impl Kind {
    fn button(self) -> bool {
        matches!(self, Kind::Checkbox | Kind::Radio)
    }
}

/// Calls `f` for every fillable widget (no push buttons, no signatures) while its page is loaded.
fn each(doc: &PdfDocument, mut f: impl FnMut(i32, String, Kind, PdfWidget) -> R<()>) -> R<()> {
    for p in 0..doc.page_count()? {
        let page = doc.load_pdf_page(p)?;
        for w in page.widgets() {
            let kind = match w.r#type()? {
                WidgetType::Text => Kind::Text,
                WidgetType::Checkbox => Kind::Checkbox,
                WidgetType::RadioButton => Kind::Radio,
                WidgetType::Combobox | WidgetType::Listbox => Kind::Choice,
                _ => continue,
            };
            let Some(name) = w.name()?.filter(|n| !n.is_empty()) else { continue };
            f(p, name, kind, w)?;
        }
    }
    Ok(())
}

/// The dictionary that owns the value: the widget itself or the first parent with a name.
fn field_of(widget: &PdfObject) -> R<PdfObject> {
    let mut cur = widget.try_clone()?;
    for _ in 0..32 {
        if cur.get_dict("T")?.is_some() {
            break;
        }
        match cur.get_dict("Parent")? {
            Some(parent) => cur = parent,
            None => break,
        }
    }
    Ok(cur)
}

/// A name or a string as text; arrays (multiple selection) give their first entry.
fn scalar(o: Option<PdfObject>) -> R<String> {
    let Some(mut o) = o else { return Ok(String::new()) };
    if o.is_array()? {
        match o.get_array(0)? {
            Some(first) => o = first,
            None => return Ok(String::new()),
        }
    }
    Ok(if o.is_name()? {
        String::from_utf8_lossy(&o.as_name()?).into_owned()
    } else if o.is_string()? {
        o.as_string()?
    } else if o.is_stream()? {
        String::from_utf8_lossy(&o.read_stream()?).into_owned()
    } else {
        String::new()
    })
}

fn lines(s: &str) -> String {
    s.replace("\r\n", "\n").replace('\r', "\n")
}

/// The on-state in the appearance. None: broken (PDFKit), there are no states at all.
fn drawn_state(widget: &PdfObject) -> R<Option<String>> {
    let Some(ap) = widget.get_dict("AP")? else { return Ok(None) };
    for key in ["N", "D"] {
        let Some(states) = ap.get_dict(key)? else { continue };
        if states.is_stream()? || !states.is_dict()? {
            continue;
        }
        for i in 0..states.dict_len()? {
            if let Some(k) = states.get_dict_key(i as i32)? {
                let k = String::from_utf8_lossy(&k.as_name()?).into_owned();
                if k != "Off" {
                    return Ok(Some(k));
                }
            }
        }
    }
    Ok(None)
}

fn on_state(widget: &PdfObject, kind: Kind) -> R<String> {
    if let Some(on) = drawn_state(widget)? {
        return Ok(on);
    }
    let mut on = scalar(widget.get_dict("AS")?)?;
    // Radio buttons share /V, so it says nothing about a single one.
    if (on.is_empty() || on == "Off") && kind == Kind::Checkbox {
        on = scalar(widget.get_dict_inheritable("V")?)?;
    }
    Ok(if on.is_empty() || on == "Off" { "Yes".into() } else { on })
}

fn value_of(widget: &PdfObject, kind: Kind) -> R<String> {
    let v = scalar(widget.get_dict_inheritable("V")?)?;
    Ok(if kind.button() && v.is_empty() { "Off".into() } else { lines(&v) })
}

pub fn list(doc: &PdfDocument) -> R<Vec<Value>> {
    let mut out: Vec<Value> = Vec::new();
    let mut states = Vec::new(); // /AS of each entry in `out`
    each(doc, |page, name, kind, w| {
        let obj = w.annotation().object();
        let Some(rect) = rect_of(&obj)? else { return Ok(()) };
        let flags = match obj.get_dict_inheritable("Ff")? {
            Some(f) => f.as_int()?,
            None => 0,
        };
        let kind_name = match kind {
            Kind::Text => "text",
            Kind::Checkbox => "checkbox",
            Kind::Radio => "radio",
            Kind::Choice => "choice",
        };
        let mut field = json!({"name": name, "type": kind_name, "page": page, "rect": rect,
            "value": value_of(&obj, kind)?, "readonly": w.is_readonly()?,
            "multiline": kind == Kind::Text && flags & (1 << 12) != 0});
        if kind.button() {
            field["on"] = json!(on_state(&obj, kind)?);
        }
        if kind == Kind::Choice {
            let mut options = Vec::new();
            if let Some(opt) = obj.get_dict_inheritable("Opt")? {
                for i in 0..opt.len()? {
                    // [export value, label] pairs: the export value is what /V holds.
                    options.push(scalar(opt.get_array(i as i32)?)?);
                }
            }
            field["options"] = json!(options);
        }
        states.push(scalar(obj.get_dict("AS")?)?);
        out.push(field);
        Ok(())
    })?;
    // Radio buttons that share an on-value: /V cannot tell them apart, only each /AS can.
    let mut seen = HashSet::new();
    let twins: HashSet<String> = out
        .iter()
        .filter(|f| f["type"] == "radio" && !seen.insert((f["name"].to_string(), f["on"].to_string())))
        .map(|f| f["name"].to_string())
        .collect();
    for (field, state) in out.iter_mut().zip(states) {
        if field["type"] == "radio" && twins.contains(&field["name"].to_string()) {
            field["value"] = json!(if state.is_empty() { "Off" } else { state.as_str() });
        }
    }
    Ok(out)
}

/// The position of a widget within its name, counted as `list` does.
fn index_of(counts: &mut HashMap<String, usize>, name: &str, widget: &PdfObject) -> R<Option<usize>> {
    if rect_of(widget)?.is_none() {
        return Ok(None);
    }
    let n = counts.entry(name.to_owned()).or_default();
    *n += 1;
    Ok(Some(*n - 1))
}

/// Gives a button without an off appearance an empty circle, so that it stays visible.
fn add_off(doc: &mut PdfDocument, widget: &PdfObject) -> R<()> {
    let Some(mut states) = widget.get_dict("AP")?.and_then(|d| d.get_dict("N").ok().flatten()) else { return Ok(()) };
    if states.is_stream()? || !states.is_dict()? || states.get_dict("Off")?.is_some() {
        return Ok(());
    }
    let Some(r) = rect_of(widget)? else { return Ok(()) };
    let (w, h) = ((r[2] - r[0]).abs(), (r[3] - r[1]).abs());
    let (x, y, rad) = (w / 2.0, h / 2.0, (w.min(h) / 2.0 - 0.85).max(0.5));
    let k = rad * 0.5523;
    let path = format!(
        "0.45 G 0.7 w {} {y} m {} {} {} {} {x} {} c {} {} {} {} {} {y} c {} {} {} {} {x} {} c {} {} {} {} {} {y} c s",
        x + rad,
        x + rad, y + k, x + k, y + rad, y + rad,
        x - k, y + rad, x - rad, y + k, x - rad,
        x - rad, y - k, x - k, y - rad, y - rad,
        x + k, y - rad, x + rad, y - k, x + rad,
    );
    let mut bbox = doc.new_array()?;
    for v in [0.0, 0.0, w, h] {
        bbox.array_push(PdfObject::new_real(v as f32)?)?;
    }
    let mut d = doc.new_dict()?;
    d.dict_put("Type", PdfObject::new_name("XObject")?)?;
    d.dict_put("Subtype", PdfObject::new_name("Form")?)?;
    d.dict_put("BBox", bbox)?;
    d.dict_put("Resources", doc.new_dict()?)?;
    let buf = Buffer::from_bytes(path.as_bytes())?;
    let form = doc.add_stream(&buf, Some(&d), false)?;
    states.dict_put("Off", form)?;
    Ok(())
}

/// /MK /R turns the text against the page rotation, so that it reads upright as on screen.
fn upright(widget: &mut PdfObject, rotate: i32, mk: PdfObject) -> R<()> {
    let old = widget.get_dict("MK")?;
    let has = old.as_ref().map(|m| m.get_dict("R")).transpose()?.flatten().map_or(Ok(0), |r| r.as_int())?;
    if has.rem_euclid(360) == rotate {
        return Ok(());
    }
    let mut mk = mk;
    if let Some(old) = old {
        for i in 0..old.dict_len()? {
            if let (Some(k), Some(v)) = (old.get_dict_key(i as i32)?, old.get_dict_val(i as i32)?) {
                mk.dict_put(k, v)?;
            }
        }
    }
    mk.dict_put("R", PdfObject::new_int(rotate)?)?;
    widget.dict_put("MK", mk)?;
    Ok(())
}

/// Makes MuPDF draw the widget anew, into the file.
fn redraw(w: PdfWidget) -> R<()> {
    let mut annot = w.into_annotation();
    let flags = annot.flags()?;
    annot.set_flags(flags)?; // any setter marks the appearance as outdated
    annot.update()?;
    Ok(())
}

pub fn set(doc: &mut PdfDocument, values: &[FieldValue]) -> R<()> {
    if values.is_empty() {
        return Ok(());
    }
    let mut found = HashSet::new();
    let mut chosen = HashSet::new();
    let mut buttons = HashSet::new();
    let mut counts = HashMap::new();
    let mut twins = Vec::new();
    // Before `each`: it holds the document while the widgets are visited.
    let mut marks = Vec::new();
    for p in 0..doc.page_count()? {
        let rotate = match doc.find_page(p)?.get_dict_inheritable("Rotate")? {
            Some(r) => r.as_int()?.rem_euclid(360),
            None => 0,
        };
        marks.push(rotate);
    }
    let shared: &PdfDocument = doc;
    each(shared, |page, name, kind, w| {
        let rotate = marks[page as usize];
        let index = index_of(&mut counts, &name, &w.annotation().object())?;
        let Some(new) = values.iter().find(|v| v.name == name) else { return Ok(()) };
        if w.is_readonly()? {
            return fail("other", "Das Formularfeld ist schreibgeschützt.");
        }
        found.insert(name);
        let mut obj = w.annotation().object();
        let mut field = field_of(&obj)?;
        if obj.as_indirect()? != field.as_indirect()? {
            obj.dict_delete("V")?;
        }
        if kind.button() {
            buttons.insert(new.name.clone());
            let on = on_state(&obj, kind)?;
            if drawn_state(&obj)?.is_none() {
                obj.dict_delete("AP")?;
                obj.dict_put("AS", PdfObject::new_name(&on)?)?;
                redraw(w)?;
            }
            let picked = new.widget.map_or(true, |i| index == Some(i));
            let state = if on == new.value && picked {
                chosen.insert(new.name.clone());
                on.as_str()
            } else {
                "Off"
            };
            // A widget that is its own field must not claim the choice of its twin.
            let own = new.widget.is_some() && obj.as_indirect()? == field.as_indirect()?;
            field.dict_put("V", PdfObject::new_name(if own { state } else { new.value.as_str() })?)?;
            obj.dict_put("AS", PdfObject::new_name(state)?)?;
            if new.widget.is_some() {
                twins.push(obj);
            }
        } else {
            field.dict_put("V", PdfObject::new_string(&new.value)?)?;
            field.dict_delete("I")?; // old selection of a list
            field.dict_delete("RV")?; // old rich text
            obj.dict_delete("AP")?;
            upright(&mut obj, rotate, shared.new_dict()?)?;
            redraw(w)?;
        }
        Ok(())
    })?;
    for widget in &twins {
        add_off(doc, widget)?;
    }
    if found.len() != values.len() {
        return fail("other", "Der Auftrag nennt ein Formularfeld, das es nicht gibt.");
    }
    if values.iter().any(|v| v.value != "Off" && buttons.contains(&v.name) && !chosen.contains(&v.name)) {
        return fail("other", "Diesen Wert gibt es bei dem Formularfeld nicht.");
    }
    Ok(())
}

/// After reopening: every widget of a changed field holds the value and has an appearance.
pub fn holds(doc: &PdfDocument, values: &[FieldValue]) -> R<bool> {
    if values.is_empty() {
        return Ok(true);
    }
    let mut found = HashSet::new();
    let mut good = true;
    let mut counts = HashMap::new();
    each(doc, |_, name, kind, w| {
        let index = index_of(&mut counts, &name, &w.annotation().object())?;
        let Some(want) = values.iter().find(|v| v.name == name) else { return Ok(()) };
        let obj = w.annotation().object();
        good &= match want.widget {
            Some(i) => scalar(obj.get_dict("AS")?)? == if index == Some(i) { want.value.as_str() } else { "Off" },
            None => value_of(&obj, kind)? == lines(&want.value),
        };
        good &= if kind.button() {
            drawn_state(&obj)?.is_some()
        } else {
            match obj.get_dict("AP")?.and_then(|d| d.get_dict("N").ok().flatten()) {
                Some(n) => n.is_stream()?,
                None => false,
            }
        };
        found.insert(name);
        Ok(())
    })?;
    Ok(good && found.len() == values.len())
}
