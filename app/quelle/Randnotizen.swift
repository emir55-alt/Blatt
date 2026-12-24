// Notizen stehen dort, wo man sie auf Papier hinschreibt: im weißen Rand neben der markierten Zeile.
// Ist der Rand zu schmal, steht dort ein Zeichen und die Notiz öffnet sich als Zettel, solange ihre Marke gewählt ist.
import AppKit

/// Eine Notiz. Dieselbe Ansicht zeigt und schreibt, damit beim Schreiben nichts springt.
final class NotizAnsicht: NSTextView {
    private var speicher: NSTextStorage?        // die Ansicht selbst hält ihn nicht fest
    var zettel = false

    static func neu() -> NotizAnsicht {
        let s = NSTextStorage(), l = NSLayoutManager(), c = NSTextContainer(size: CGSize(width: 100, height: 1_000_000))
        c.lineFragmentPadding = 0; c.widthTracksTextView = false
        s.addLayoutManager(l); l.addTextContainer(c)
        let v = NotizAnsicht(frame: .zero, textContainer: c)
        v.speicher = s
        v.isRichText = false; v.drawsBackground = false; v.allowsUndo = true
        v.isEditable = false; v.isSelectable = false
        v.isHorizontallyResizable = false; v.isVerticallyResizable = false
        v.isContinuousSpellCheckingEnabled = false
        v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false
        v.wantsLayer = true
        v.setAccessibilityLabel(T("Notiz", "Note"))
        return v
    }

    /// Setzt Text und Aussehen, zurück kommt die Höhe des Textes.
    func setze(_ text: String, groesse: CGFloat, breite: CGFloat, rechts: Bool) -> CGFloat {
        let absatz = NSMutableParagraphStyle()
        absatz.alignment = rechts ? .right : .left
        absatz.lineHeightMultiple = 1.08
        let art: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: groesse), .paragraphStyle: absatz,
                                                   .foregroundColor: NSColor(white: Nacht.an ? 0.86 : 0.13, alpha: 1)]
        if string != text { string = text }
        textStorage?.setAttributes(art, range: NSRange(location: 0, length: (string as NSString).length))
        typingAttributes = art
        insertionPointColor = Nacht.an ? .white : .black
        textContainer?.size = CGSize(width: breite, height: 1_000_000)
        layoutManager?.ensureLayout(for: textContainer!)
        needsDisplay = true
        let zeile = layoutManager!.defaultLineHeight(for: .systemFont(ofSize: groesse)) * 1.08
        var h = layoutManager!.usedRect(for: textContainer!).height
        if layoutManager!.extraLineFragmentRect.height > 0, !string.isEmpty { h = max(h, layoutManager!.extraLineFragmentRect.maxY) }
        return max(zeile, h)
    }

    func papier(_ z: Bool, _ rund: CGFloat) {
        zettel = z
        layer?.cornerRadius = z ? rund : 0
        layer?.backgroundColor = z ? NSColor(white: Nacht.an ? 0.2 : 1, alpha: 1).cgColor : nil
        guard z else { shadow = nil; return }
        let s = NSShadow()
        s.shadowColor = NSColor(white: 0, alpha: 0.35); s.shadowBlurRadius = 14; s.shadowOffset = CGSize(width: 0, height: -4)
        shadow = s
    }

    /// Leer beim Schreiben: Ein blasses Wort zeigt, dass hier geschrieben wird.
    override func draw(_ r: NSRect) {
        super.draw(r)
        guard string.isEmpty, isEditable, let f = typingAttributes[.font] as? NSFont else { return }
        let a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: NSColor(white: Nacht.an ? 1 : 0, alpha: 0.38)]
        let b = (T("Notiz", "Note") as NSString).size(withAttributes: a).width
        let rechts = (typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.alignment == .right
        (T("Notiz", "Note") as NSString).draw(at: CGPoint(x: rechts ? bounds.width - textContainerInset.width - b - 3 : textContainerInset.width + 3, y: textContainerInset.height), withAttributes: a)
    }
}

final class Randnotizen: NSObject, NSTextViewDelegate {
    private unowned let f: Blattflaeche
    private var m: Modell { f.m }
    private var da: [UUID: NotizAnsicht] = [:]
    private var zeichen: [UUID: CALayer] = [:]      // im schmalen Rand
    private var vorher: [Kasten] = []
    private(set) var schreibt: UUID?
    private var gezeigt = false

    init(_ f: Blattflaeche) { self.f = f }

    // MARK: Lage

    struct Rand { var rechts: Bool; var frei: CGFloat; var kante: CGFloat; var mass: CGFloat }

    /// Der breitere weiße Rand der Seite. `kante`: wo der Text aufhört, `mass`: Größe gegenüber einer A4-Seite.
    func rand(_ seite: Int) -> Rand {
        let blatt = m.seiten.flaeche(seite)
        let mass = min(2, max(0.8, blatt.width / 595))
        var links: CGFloat = 0, rechts: CGFloat = 0, l = blatt.maxX, r = blatt.minX
        if let v = m.verzeichnis {
            let s = v.pages[m.blaetter[seite].id], t = s.matrix.concatenating(m.seiten.abbildung(seite))
            for z in s.lines {
                let k = CGRect(ecken: z[1...4].map { CGFloat($0) / 10 }).applying(t)
                guard k.width > 1, k.height > 1 else { continue }
                l = min(l, k.minX); r = max(r, k.maxX)
            }
            if r > l { links = l - blatt.minX; rechts = blatt.maxX - r }
        }
        return rechts >= links ? Rand(rechts: true, frei: rechts, kante: r, mass: mass) : Rand(rechts: false, frei: links, kante: l, mass: mass)
    }

    /// Stellt die Notizen aller Seiten. Zurück kommen die Streifen neben den Zeilen, in Seitenkoordinaten.
    func gleiche(_ je: [Int: [Kasten]]) -> [Int: [UUID: CGRect]] {
        var streifen: [Int: [UUID: CGRect]] = [:]
        var rest = da, restZeichen = zeichen
        for (seite, alle) in je {
            let mit = alle.filter { !$0.text.isEmpty || $0.id == schreibt }
            guard !mit.isEmpty else { continue }
            let blatt = m.seiten.flaeche(seite), t = m.seiten.abbildung(seite), rand = rand(seite), g = rand.mass
            let platz = rand.frei >= 78 * g
            let breite = platz ? min(rand.frei - 24 * g, 168 * g) : 178 * g
            let sortiert = mit.map { ($0, $0.marke!.flaechen(t).reduce(CGRect.null) { $0.union($1) }) }.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) }
            var lagen: [(NotizAnsicht, CGRect)] = [], striche: [(UUID, CGRect)] = [], unten = blatt.minY + 8 * g
            for (k, r) in sortiert {
                let offen = platz || k.id == m.wahl || k.id == schreibt
                if platz {
                    striche.append((k.id, CGRect(x: rand.rechts ? rand.kante + 6 * g : rand.kante - 8.5 * g, y: r.minY, width: 2.5 * g, height: r.height)))
                } else {
                    restZeichen[k.id] = nil
                    stelleZeichen(k, CGRect(x: rand.rechts ? blatt.maxX - 15 * g : blatt.minX + 5 * g, y: r.minY, width: 10 * g, height: 10 * g))
                }
                guard offen else { continue }
                rest[k.id] = nil
                let neu = da[k.id] == nil
                let v = da[k.id] ?? {
                    let v = NotizAnsicht.neu()
                    da[k.id] = v
                    f.addSubview(v, positioned: .below, relativeTo: f.auswahl)
                    return v
                }()
                let ein = platz ? CGSize.zero : CGSize(width: 10 * g, height: 9 * g)
                v.textContainerInset = ein
                let h = v.setze(k.text, groesse: 9.5 * g, breite: breite - 2 * ein.width, rechts: platz && !rand.rechts) + 2 * ein.height
                v.papier(!platz, 7 * g)
                var q: CGRect
                if platz {
                    q = CGRect(x: rand.rechts ? rand.kante + 14 * g : rand.kante - 14 * g - breite, y: max(r.minY, unten), width: breite, height: h)
                    unten = q.maxY + 9 * g
                } else {
                    // Unter die Marke, sonst darüber: Der markierte Text bleibt lesbar.
                    q = CGRect(x: min(max(r.minX, blatt.minX + 10 * g), blatt.maxX - breite - 10 * g), y: r.maxY + 7 * g, width: breite, height: h)
                    if q.maxY > blatt.maxY - 6 * g { q.origin.y = max(blatt.minY + 6 * g, r.minY - 7 * g - h) }
                }
                lagen.append((v, q))
                if neu && gezeigt { komm(v, q, platz ? (rand.rechts ? -1 : 1) : 0) }
            }
            // Was unten übersteht, schiebt die davor nach oben.
            if platz {
                var grenze = blatt.maxY - 8 * g
                for i in lagen.indices.reversed() {
                    if lagen[i].1.maxY > grenze { lagen[i].1.origin.y = grenze - lagen[i].1.height }
                    grenze = lagen[i].1.minY - 9 * g
                }
            }
            // Rutscht eine Notiz von ihrer Zeile weg, geht der Strich mit: Er zeigt, was zusammengehört.
            for (i, var (id, s)) in striche.enumerated() {
                let q = lagen[i].1
                if abs(q.minY - s.minY) > 1 { s.origin.y = q.minY; s.size.height = q.height }
                streifen[seite, default: [:]][id] = s.offsetBy(dx: -blatt.minX, dy: -blatt.minY)
            }
            for (v, q) in lagen where v.frame != q { v.frame = q }
        }
        for (id, v) in rest { da[id] = nil; geh(v) }
        for (id, z) in restZeichen { z.removeFromSuperlayer(); zeichen[id] = nil }
        gezeigt = true
        return streifen
    }

    private func stelleZeichen(_ k: Kasten, _ r: CGRect) {
        let z = zeichen[k.id] ?? {
            let z = CALayer()
            for _ in 0..<2 { z.addSublayer(CALayer()) }
            zeichen[k.id] = z
            z.zPosition = 1
            f.layer?.addSublayer(z)
            return z
        }()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        z.frame = r; z.cornerRadius = r.width * 0.24
        z.backgroundColor = k.marke!.farbe.linie.cgColor
        for (i, s) in (z.sublayers ?? []).enumerated() {
            s.frame = CGRect(x: r.width * 0.24, y: r.height * (0.34 + 0.22 * CGFloat(i)), width: r.width * (i == 0 ? 0.52 : 0.34), height: r.height * 0.1)
            s.backgroundColor = CGColor(gray: 1, alpha: 0.95)
        }
        CATransaction.commit()
    }

    /// Kommt aus der Richtung des Textes in den Rand, der Zettel wächst aus seiner Marke.
    private func komm(_ v: NSView, _ r: CGRect, _ von: CGFloat) {
        guard let l = v.layer else { return }
        let hell = CABasicAnimation(keyPath: "opacity")
        hell.fromValue = 0; hell.toValue = 1; hell.duration = 0.18
        l.add(hell, forKey: "hell")
        guard !bewegungRuhig else { return }
        let a = CASpringAnimation(perceptualDuration: 0.42, bounce: 0.1)
        a.keyPath = von == 0 ? "position.y" : "position.x"
        a.isAdditive = true; a.fromValue = von == 0 ? -12 : von * 20; a.toValue = 0; a.duration = a.settlingDuration
        l.add(a, forKey: "komm")
    }

    private func geh(_ v: NSView) {
        guard gezeigt, let l = v.layer else { v.removeFromSuperview(); return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { v.removeFromSuperview() }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = l.presentation()?.opacity ?? 1; a.toValue = 0; a.duration = 0.14
        a.fillMode = .forwards; a.isRemovedOnCompletion = false
        l.add(a, forKey: "hell")
        CATransaction.commit()
    }

    /// Für den Testbetrieb: was im Rand steht, auf der Zeichenfläche.
    var lagen: [(id: UUID, zeichen: Bool, rahmen: CGRect)] {
        da.map { ($0.key, false, $0.value.frame) } + zeichen.map { ($0.key, true, $0.value.frame) }
    }

    func weg() {
        da.values.forEach { $0.removeFromSuperview() }
        zeichen.values.forEach { $0.removeFromSuperlayer() }
        da = [:]; zeichen = [:]; gezeigt = false
    }

    func wechsle() { f.aktualisiere() }

    /// Notiz oder Zeichen unter dem Punkt.
    func id(bei p: CGPoint) -> UUID? {
        da.first { $0.value.frame.insetBy(dx: -4, dy: -3).contains(p) }?.key ?? zeichen.first { $0.value.frame.insetBy(dx: -5, dy: -5).contains(p) }?.key
    }
    func ansicht(_ id: UUID?) -> NotizAnsicht? { id.flatMap { da[$0] } }

    // MARK: Schreiben

    func beginne(_ id: UUID) {
        guard schreibt != id, !f.nurLesen, m.index(id) != nil else { return }
        beende()
        vorher = m.kaesten
        schreibt = id
        f.tippUndo.removeAllActions()
        m.wahl = id
        m.notiz = id        // stellt die Ansicht, auch die leere
        f.aktualisiere()
        guard let v = da[id] else { schreibt = nil; m.notiz = nil; return }
        v.isEditable = true; v.isSelectable = true
        v.delegate = self
        f.window?.makeFirstResponder(v)
        v.setSelectedRange(NSRange(location: (v.string as NSString).length, length: 0))
        v.scrollToVisible(v.bounds.insetBy(dx: -20, dy: -40))
    }

    func beende() {
        guard let id = schreibt else { return }
        schreibt = nil
        if let v = da[id] {
            v.delegate = nil
            let hatteFokus = f.window?.firstResponder === v
            v.setSelectedRange(NSRange(location: 0, length: 0))
            v.isEditable = false; v.isSelectable = false
            if hatteFokus { f.window?.makeFirstResponder(f) }
        }
        f.tippUndo.removeAllActions()
        if let i = m.index(id) {
            let text = m.kaesten[i].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text != m.kaesten[i].text { m.kaesten[i].text = text }
        }
        m.notiz = nil
        m.merke(vorher, T("Notiz", "Note"))
        f.aktualisiere()
    }

    func textDidChange(_ n: Notification) {
        guard let id = schreibt, let v = da[id], let i = m.index(id) else { return }
        m.kaesten[i].text = v.string
    }

    func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.cancelOperation(_:)): beende()
        case #selector(NSResponder.insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
            beende()
        default: return false
        }
        return true
    }

    func undoManager(for view: NSTextView) -> UndoManager? { f.tippUndo }
}
