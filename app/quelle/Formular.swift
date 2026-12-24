// Echte Formularfelder: direkt auf der Seite ausfüllen. Gespeichert wird nur der Wert, gezeichnet
// wird in der Datei von MuPDF (Vertrag: ../PROTOKOLL.md, „Formularfelder“).
// Solange ein Wert nur im Speicher steht, wird das Widget aus dem Seitenbild genommen und hier
// gezeichnet. PDFKit selbst zeigt bei kaputten Formularen den alten Stand weiter.
import AppKit
import PDFKit

struct Formfeld: Decodable {
    let name: String
    let type: String
    let page: Int
    let rect: [CGFloat]
    var value: String
    var on: String?
    var nr: Int?            // Radioknöpfe mit gleichem `on`: Platz in der Gruppe
    var echt: String?       // und ihr `on` in der Datei, `on` heißt dann „#nr“
    var options: [String]?
    var readonly: Bool?
    var multiline: Bool?

    var knopf: Bool { type == "checkbox" || type == "radio" }
    var mehrzeilig: Bool { multiline == true }
    var rahmen: CGRect { CGRect(x: min(rect[0], rect[2]), y: min(rect[1], rect[3]), width: abs(rect[2] - rect[0]), height: abs(rect[3] - rect[1])) }

    /// Teilen sich Radioknöpfe einer Gruppe den `on`-Wert, bekommt jeder einen eigenen Namen dafür,
    /// und der Wert der Gruppe nennt den Knopf, dessen Aussehen gerade an ist.
    static func ordne(_ felder: [Formfeld]) -> [Formfeld] {
        var f = felder
        for teile in Dictionary(grouping: f.indices.filter { f[$0].type == "radio" }, by: { f[$0].name }).values
        where Set(teile.map { f[$0].on ?? "" }).count < teile.count {
            let an = teile.firstIndex { f[$0].value != "Off" }
            for (nr, i) in teile.enumerated() {
                f[i].nr = nr; f[i].echt = f[i].on; f[i].on = "#\(nr)"
                f[i].value = an.map { "#\($0)" } ?? "Off"
            }
        }
        return f
    }
}

/// Text in einem Formularfeld, auf dem Schirm solange er nur im Speicher steht.
enum Formbild {
    static func schrift(_ a: PDFAnnotation?, hoehe: CGFloat, mehrzeilig: Bool) -> NSFont {
        let g = a?.font?.pointSize ?? 0
        let groesse = g > 0 ? g : (mehrzeilig ? 12 : min(12, max(5, hoehe * 0.66)))
        return a?.font.flatMap { NSFont(descriptor: $0.fontDescriptor, size: groesse) } ?? NSFont(name: "Helvetica", size: groesse) ?? .systemFont(ofSize: groesse)
    }

    static func merkmale(_ a: PDFAnnotation?, hoehe: CGFloat, mehrzeilig: Bool) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.alignment = a?.alignment ?? .left
        p.lineBreakMode = mehrzeilig ? .byWordWrapping : .byClipping
        return [.font: schrift(a, hoehe: hoehe, mehrzeilig: mehrzeilig), .foregroundColor: a?.fontColor ?? .black, .paragraphStyle: p]
    }

    /// Kästchen oder Radioknopf: Rahmen, und wenn gewählt Haken oder Punkt.
    static func zeichneKnopf(an: Bool, rund: Bool, _ a: PDFAnnotation, in r: CGRect) {
        let seite = min(r.width, r.height) - 1
        let q = CGRect(x: r.midX - seite / 2, y: r.midY - seite / 2, width: seite, height: seite)
        let rahmen = rund ? NSBezierPath(ovalIn: q) : NSBezierPath(rect: q)
        if let grund = a.backgroundColor, grund.alphaComponent > 0 { grund.setFill(); rahmen.fill() }
        NSColor(white: 0.45, alpha: 1).setStroke(); rahmen.lineWidth = 0.7; rahmen.stroke()
        guard an else { return }
        NSColor.black.setFill(); NSColor.black.setStroke()
        if rund { NSBezierPath(ovalIn: q.insetBy(dx: seite * 0.27, dy: seite * 0.27)).fill(); return }
        let p = NSBezierPath()
        p.move(to: CGPoint(x: q.minX + seite * 0.18, y: q.minY + seite * 0.55))
        p.line(to: CGPoint(x: q.minX + seite * 0.42, y: q.minY + seite * 0.78))
        p.line(to: CGPoint(x: q.minX + seite * 0.82, y: q.minY + seite * 0.22))
        p.lineWidth = max(1, seite * 0.12); p.lineCapStyle = .round; p.lineJoinStyle = .round
        p.stroke()
    }

    static func zeichne(_ wert: String?, _ a: PDFAnnotation, in r: CGRect, mehrzeilig: Bool) {
        if let grund = a.backgroundColor, grund.alphaComponent > 0 { grund.setFill(); r.fill() }
        guard let wert, !wert.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        r.clip()
        let m = merkmale(a, hoehe: r.height, mehrzeilig: mehrzeilig)
        let zeile = (m[.font] as! NSFont).boundingRectForFont.height
        let ziel = mehrzeilig ? r.insetBy(dx: 2, dy: 2)
                              : CGRect(x: r.minX + 2, y: r.midY - zeile / 2, width: r.width - 4, height: zeile + 2)
        (wert as NSString).draw(with: ziel, options: .usesLineFragmentOrigin, attributes: m)
        NSGraphicsContext.restoreGraphicsState()
    }
}

extension Modell {
    /// Die Widgets im Seitenbild zu den Feldern des Kerns, nach Seite und Rechteck.
    func sucheWidgets() {
        widgets = [:]
        for (n, f) in formular.enumerated() { widgets[n] = ort(n).flatMap { seiten.widget($0, f.rahmen) } }
    }

    func formSicht(_ n: Int) -> CGRect { ort(n).map { formular[n].rahmen.applying(seiten.abbildung($0)) } ?? .null }

    /// Die ersetzten Widgets einer Seite, in Seitenkoordinaten (oben links).
    func zeichneFormular(_ seite: Int) {
        let o = seiten.flaeche(seite).origin
        for n in ersetzt.sorted() where ort(n) == seite {
            guard let a = widgets[n] else { continue }
            let f = formular[n], r = formSicht(n).offsetBy(dx: -o.x, dy: -o.y)
            if f.knopf {
                Formbild.zeichneKnopf(an: werte[f.name] == f.on, rund: f.type == "radio", a, in: r)
            } else {
                Formbild.zeichne(n == tipptFeld ? nil : werte[f.name].map { beschriftung(n, $0) }, a, in: r, mehrzeilig: f.mehrzeilig)
            }
        }
    }

    // MARK: Werte

    /// Ein schreibgeschütztes Feld oder ein ungültiger Knopfwert ließe den ganzen Auftrag scheitern:
    /// Ersteres wird nie geschickt (nil), ein Knopf bekommt nur einen seiner Werte oder „Off“.
    func zulaessig(_ name: String, _ wert: String) -> String? {
        let teile = formular.indices.filter { formular[$0].name == name && ort($0) != nil }.map { formular[$0] }
        guard !teile.isEmpty, !teile.contains(where: { $0.readonly == true }) else { return nil }
        if teile.contains(where: \.knopf), wert != "Off", !teile.contains(where: { $0.on == wert }) { return "Off" }
        return wert
    }

    /// Die Kern-Werte einer Auswahl sind Exportwerte. Angezeigt wird, was PDFKit als Beschriftung kennt.
    func beschriftung(_ n: Int, _ wert: String) -> String {
        guard formular[n].type == "choice", let texte = widgets[n]?.choices, let i = formular[n].options?.firstIndex(of: wert), texte.indices.contains(i) else { return wert }
        return texte[i]
    }

    /// Ein Schritt zum Widerrufen: `vorher` war der Wert, bevor geändert wurde.
    func merkeWert(_ name: String, vorher: String) {
        guard vorher != werte[name] ?? "" else { return }
        beruehrt.insert(name)
        undo.beginUndoGrouping()
        registriereWert(name, vorher)
        undo.endUndoGrouping()
    }

    private func registriereWert(_ name: String, _ stand: String) {
        undo.registerUndo(withTarget: self) { m in
            MainActor.assumeIsolated {
                let jetzt = m.werte[name] ?? ""
                m.werte[name] = stand
                m.registriereWert(name, jetzt)
            }
        }
        undo.setActionName(T("Formular", "Form"))
    }

    func setzeWert(_ name: String, _ wert: String) {
        let vorher = werte[name] ?? ""
        werte[name] = wert
        merkeWert(name, vorher: vorher)
    }

    /// Nach dem Sichern von Werten: das Seitenbild neu aus der Datei, damit MuPDFs Aussehen zu sehen ist.
    func ladeSeitenNeu() {
        guard let pdf = try? Dokument.entsperrt(datei, pfad: url, passwort: passwort), seiten.lade(pdf, blaetter) else { return }
        for k in original { seiten.verberge(nm(k.id), seite: k.seite) }
        sucheWidgets()
        neueSeiten()
    }
}

/// Der Rahmen um das Eingabefeld: Er rollt nur den Text, das Rad gehört weiter der Seite.
private final class Feldrolle: NSScrollView {
    override func scrollWheel(with e: NSEvent) { nextResponder?.scrollWheel(with: e) }
}

extension Blattflaeche {
    func formfeld(bei p: CGPoint) -> Int? {
        m.formular.indices.last { m.zulaessig(m.formular[$0].name, "Off") != nil && m.widgets[$0] != nil && m.formSicht($0).contains(p) }
    }

    /// Stellt das Seitenbild auf die Werte im Speicher ein.
    func gleicheFormular() {
        guard !m.formular.isEmpty else { return }
        var ersetzt = Set<Int>()
        var bild: [Int: String] = [:]
        for (n, f) in m.formular.enumerated() {
            guard let a = m.widgets[n], let seite = m.ort(n) else { continue }
            let wert = m.werte[f.name] ?? ""
            let tippt = n == m.tipptFeld
            // gleiches `on`: PDFKit zeigt alle an. /MK /R (gegen die Seite gedreht) beachtet es nicht.
            let weg = tippt || f.nr != nil || wert != m.werteDatei[f.name] ?? "" || (!f.knopf && gegengedreht(a, seite))
            m.seiten.zeige(a, seite: seite, !weg)
            if weg {
                ersetzt.insert(n)
                bild[seite, default: ""] += "\(n):\(tippt ? "" : wert);"
            }
        }
        m.ersetzt = ersetzt
        let seiten = Set(bild.keys).union(formBild.keys).filter { bild[$0] != formBild[$0] }
        formBild = bild
        if !seiten.isEmpty { zeichneNeu(Array(seiten)) }
    }

    private func gegengedreht(_ a: PDFAnnotation, _ seite: Int) -> Bool {
        let g = m.seiten.drehung[seite]
        return g != 0 && (a.value(forAnnotationKey: .widgetAppearanceDictionary) as? PDFAppearanceCharacteristics)?.rotation == g
    }

    /// Klick ohne Bewegung auf ein Formularfeld.
    func bedieneFormfeld(_ n: Int, bei p: CGPoint) {
        let f = m.formular[n], wert = m.werte[f.name] ?? ""
        switch f.type {
        case "checkbox": m.setzeWert(f.name, wert == f.on ? "Off" : f.on ?? "Yes")
        case "radio": m.setzeWert(f.name, f.on ?? "Yes")
        case "choice":
            let menue = NSMenu()
            for o in f.options ?? [] {
                menue.addItem(Posten(m.beschriftung(n, o), "", an: { [m] in m.werte[f.name] == o }) { [m] in m.setzeWert(f.name, o) })
            }
            menue.items.forEach { $0.image = nil }
            kontextMenue = menue
            let r = m.formSicht(n)
            if !testbetrieb { menue.popUp(positioning: nil, at: CGPoint(x: r.minX, y: r.maxY + 2), in: self) }
        default: beginneFormTippen(n, bei: p)
        }
    }

    func beginneFormTippen(_ n: Int, bei p: CGPoint?) {
        beendeTippen()
        let f = m.formular[n], a = m.widgets[n]
        let r = m.formSicht(n)
        let merkmale = Formbild.merkmale(a, hoehe: r.height, mehrzeilig: f.mehrzeilig)
        let schrift = merkmale[.font] as! NSFont

        let rolle = Feldrolle(frame: r)
        rolle.drawsBackground = false; rolle.contentView.drawsBackground = false
        let t = NSTextView(frame: CGRect(origin: .zero, size: r.size))
        t.isRichText = false; t.drawsBackground = false; t.allowsUndo = true
        t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false
        t.isAutomaticTextReplacementEnabled = false; t.isContinuousSpellCheckingEnabled = false
        t.insertionPointColor = .black
        t.textContainer?.lineFragmentPadding = 0
        let zeile = NSLayoutManager().defaultLineHeight(for: schrift)
        t.textContainerInset = NSSize(width: 2, height: f.mehrzeilig ? 2 : max(0, (r.height - zeile) / 2))
        t.defaultParagraphStyle = merkmale[.paragraphStyle] as? NSParagraphStyle
        t.typingAttributes = merkmale
        t.textStorage?.setAttributedString(NSAttributedString(string: m.werte[f.name] ?? "", attributes: merkmale))
        t.minSize = r.size
        t.maxSize = NSSize(width: 100_000, height: 100_000)
        if f.mehrzeilig {
            t.isVerticallyResizable = true
        } else if (a?.alignment ?? .left) == .left {
            t.isHorizontallyResizable = true
            t.textContainer?.widthTracksTextView = false
            t.textContainer?.size = NSSize(width: 100_000, height: 100_000)
        }
        rolle.documentView = t
        rolle.wantsLayer = true; rolle.layerUsesCoreImageFilters = true; Nacht.stelle(rolle)
        t.delegate = self
        tippUndo.removeAllActions()
        formEingabe = (n, t, rolle, m.werte[f.name] ?? "")
        m.tipptFeld = n
        addSubview(rolle, positioned: .below, relativeTo: auswahl)
        aktualisiere()
        window?.makeFirstResponder(t)
        let stelle = p.map { t.characterIndexForInsertion(at: CGPoint(x: $0.x - r.minX, y: $0.y - r.minY)) } ?? (t.string as NSString).length
        t.setSelectedRange(NSRange(location: stelle, length: 0))
    }

    func beendeFormTippen() {
        guard let e = formEingabe else { return }
        formEingabe = nil
        m.tipptFeld = nil
        e.text.delegate = nil
        let hatteFokus = window?.firstResponder === e.text
        e.rolle.removeFromSuperview()
        if hatteFokus { window?.makeFirstResponder(self) }
        tippUndo.removeAllActions()
        m.merkeWert(m.formular[e.nr].name, vorher: e.vorher)
        aktualisiere()
    }

    func formGetippt() {
        guard let e = formEingabe else { return }
        let f = m.formular[e.nr]
        var text = e.text.string
        if !f.mehrzeilig { text = text.components(separatedBy: .newlines).joined(separator: " ") }
        if let max = m.widgets[e.nr]?.maximumLength, max > 0 { text = String(text.prefix(max)) }
        if text != e.text.string { e.text.string = text }
        m.werte[f.name] = text
    }

    /// Tab und Umschalt-Tab springen durch die Textfelder, Return beendet ein einzeiliges, Esc immer.
    func formBefehl(_ s: Selector) -> Bool {
        guard let e = formEingabe else { return false }
        switch s {
        case #selector(NSResponder.cancelOperation(_:)):
            beendeTippen()
        case #selector(NSResponder.insertNewline(_:)):
            if m.formular[e.nr].mehrzeilig { return false }
            beendeTippen()
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            let alle = m.formular.indices.filter { m.formular[$0].type == "text" && m.formular[$0].readonly != true && m.widgets[$0] != nil && m.ort($0) != nil }
            guard let i = alle.firstIndex(of: e.nr) else { return false }
            let n = alle[(i + (s == #selector(NSResponder.insertTab(_:)) ? 1 : alle.count - 1)) % alle.count]
            beendeTippen()
            scrollToVisible(m.formSicht(n).insetBy(dx: -40, dy: -60))
            beginneFormTippen(n, bei: nil)
            formEingabe?.text.selectAll(nil)
        default:
            return false
        }
        return true
    }
}
