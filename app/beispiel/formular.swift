// Setzt ausfüllbare Felder auf "Library Card.pdf": swift formular.swift <datei.pdf>
import AppKit
import PDFKit
let u = URL(fileURLWithPath: CommandLine.arguments[1]), d = PDFDocument(url: u)!, s = d.page(at: 0)!, h = s.bounds(for: .mediaBox).height, cm = 72 / 2.54
func feld(_ name: String, _ x: Double, _ y: Double, _ b: Double, _ hh: Double, haken: Bool = false) {
    let a = PDFAnnotation(bounds: NSRect(x: x * cm, y: h - (y + hh) * cm, width: b * cm, height: hh * cm), forType: .widget, withProperties: nil)
    a.fieldName = name; a.widgetFieldType = haken ? .button : .text; a.backgroundColor = haken ? .clear : NSColor(srgbRed: 0.945, green: 0.95, blue: 0.965, alpha: 1)
    if haken { a.widgetControlType = .checkBoxControl; a.buttonWidgetStateString = "Yes" } else { a.font = NSFont(name: "Helvetica", size: 12); a.isMultiline = hh > 1 }
    s.addAnnotation(a)
}
feld("name", 1.8, 5.1, 11.2, 0.75); feld("street", 1.8, 6.8, 11.2, 0.75); feld("city", 1.8, 8.5, 11.2, 0.75)
feld("on time", 1.8, 11.0, 0.5, 0.5, haken: true); feld("eventually", 5.3, 11.0, 0.5, 0.5, haken: true); feld("reason", 1.8, 12.95, 11.2, 2.2)
d.write(to: u)
