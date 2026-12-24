// Textmarker, Unterstreichen, Durchstreichen: anlegen, zeigen, treffen. Die Marken liegen als Felder im Modell,
// in der Datei als gewöhnliche PDF-Marken, die jedes Programm zeigt.
import AppKit

/// Die Marken einer Seite über dem Papier. Nur Formen, kein eigenes Bild im Speicher.
final class MarkierungsAnsicht: NSView {
    private struct Eintrag { var marke: Marke; var formen: [CAShapeLayer]; var dicken: [CGFloat]; var gewaehlt = false }
    private var da: [UUID: Eintrag] = [:]
    private var streifen: [UUID: CALayer] = [:]
    private let grund = CALayer()       // Textmarker: mischt sich mit dem Papier darunter
    private let linien = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.addSublayer(grund)
        layer?.addSublayer(linien)
        mische()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private func mische() { grund.compositingFilter = Nacht.an ? "screenBlendMode" : "multiplyBlendMode" }

    /// Tag und Nacht: Die Farben gehen kurz weg und kommen in der anderen Fassung wieder, wenn das Papier gewechselt hat.
    func wechsle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mische()
        for e in da.values { for f in e.formen { f.strokeColor = Self.farbe(e.marke) } }
        for (id, s) in streifen { if let m = da[id]?.marke { s.backgroundColor = Self.streifenfarbe(m) } }
        CATransaction.commit()
        guard !bewegungRuhig else { return }
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = [0, 0, 1]; a.keyTimes = [0, 0.45, 1]; a.duration = 0.6
        layer?.add(a, forKey: "wechsel")
    }

    private static func farbe(_ m: Marke) -> CGColor {
        m.sorte == .highlight ? (Nacht.an ? m.farbe.nacht : m.farbe.tag).cgColor : m.farbe.linie.cgColor
    }
    private static func streifenfarbe(_ m: Marke) -> CGColor { m.farbe.linie.cgColor }

    /// `rand`: der Streifen neben den Zeilen, für Marken mit Notiz.
    func setze(_ neue: [(UUID, Marke)], wahl: UUID?, abbildung t: CGAffineTransform, rand: [UUID: CGRect], bewegt: Bool) {
        var rest = da
        for (id, m) in neue {
            let gewaehlt = id == wahl
            if let e = rest.removeValue(forKey: id), e.marke.zeilen == m.zeilen, e.marke.sorte == m.sorte {
                if e.marke.farbe != m.farbe { for f in e.formen { f.strokeColor = Self.farbe(m) } }     // blendet von selbst über
                if e.gewaehlt != gewaehlt { hebe(e, gewaehlt) }
                da[id] = Eintrag(marke: m, formen: e.formen, dicken: e.dicken, gewaehlt: gewaehlt)
                continue
            }
            da[id]?.formen.forEach { $0.removeFromSuperlayer() }
            var e = Eintrag(marke: m, formen: [], dicken: [])
            for z in m.zeilen {
                let f = Self.form(z, m.sorte, t)
                f.strokeColor = Self.farbe(m)
                f.fillColor = nil
                (m.sorte == .highlight ? grund : linien).addSublayer(f)
                e.formen.append(f); e.dicken.append(f.lineWidth)
            }
            if bewegt { ziehe(e.formen) }
            if gewaehlt { hebe(e, true); e.gewaehlt = true }
            da[id] = e
        }
        for (id, e) in rest { da[id] = nil; wische(e.formen, bewegt) }

        for (id, s) in streifen where rand[id] == nil { s.removeFromSuperlayer(); streifen[id] = nil }
        for (id, r) in rand {
            guard let m = da[id]?.marke else { continue }
            let s = streifen[id] ?? {
                let s = CALayer()
                streifen[id] = s
                linien.addSublayer(s)
                return s
            }()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            s.frame = r; s.cornerRadius = r.width / 2
            s.backgroundColor = Self.streifenfarbe(m)
            CATransaction.commit()
        }
    }

    /// Eine Zeile als Strich von links nach rechts: So zieht sie sich in Leserichtung auf, auch auf gedrehten Seiten.
    /// Dicke und Höhe der Linien wie im Kern (marken.rs), damit Schirm und Datei gleich aussehen.
    private static func form(_ z: [CGFloat], _ sorte: Marke.Sorte, _ t: CGAffineTransform) -> CAShapeLayer {
        let p = stride(from: 0, to: 8, by: 2).map { CGPoint(x: z[$0], y: z[$0 + 1]).applying(t) }
        let hoch = hypot(p[0].x - p[2].x, p[0].y - p[2].y)
        let (auf, dick): (CGFloat, CGFloat) = switch sorte {
        case .highlight: (0.5, hoch)
        case .underline: (0.08, min(6, max(0.4, hoch * 0.07)))
        case .strike: (0.41, min(6, max(0.4, hoch * 0.07)))
        }
        let f = CAShapeLayer(), pfad = CGMutablePath()
        pfad.move(to: CGPoint(x: p[2].x + (p[0].x - p[2].x) * auf, y: p[2].y + (p[0].y - p[2].y) * auf))
        pfad.addLine(to: CGPoint(x: p[3].x + (p[1].x - p[3].x) * auf, y: p[3].y + (p[1].y - p[3].y) * auf))
        f.path = pfad
        f.lineWidth = dick
        return f
    }

    private func ziehe(_ formen: [CAShapeLayer]) {
        let stufe = min(0.07, 0.28 / Double(max(1, formen.count - 1)))
        for (i, f) in formen.enumerated() {
            let a = CABasicAnimation(keyPath: bewegungRuhig ? "opacity" : "strokeEnd")
            a.fromValue = 0; a.toValue = 1
            a.duration = bewegungRuhig ? 0.2 : 0.34
            a.beginTime = bewegungRuhig ? 0 : CACurrentMediaTime() + stufe * Double(i)
            a.fillMode = .backwards
            a.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.7, 0.2, 1)
            f.add(a, forKey: "zug")
        }
    }

    /// Weg geht es auf demselben Weg zurück, alle Zeilen zugleich.
    private func wische(_ formen: [CAShapeLayer], _ bewegt: Bool) {
        guard bewegt else { formen.forEach { $0.removeFromSuperlayer() }; return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { formen.forEach { $0.removeFromSuperlayer() } }
        for f in formen {
            let weg = bewegungRuhig ? "opacity" : "strokeEnd"
            let a = CABasicAnimation(keyPath: weg)
            a.fromValue = f.presentation()?.value(forKeyPath: weg) ?? 1
            a.toValue = 0; a.duration = 0.16
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            a.fillMode = .forwards; a.isRemovedOnCompletion = false
            f.add(a, forKey: "zug")
        }
        CATransaction.commit()
    }

    /// Die gewählte Marke wird etwas dicker, statt eine andere Farbe zu bekommen.
    private func hebe(_ e: Eintrag, _ an: Bool) {
        for (f, d) in zip(e.formen, e.dicken) { feder(f, "lineWidth", zu: an ? (e.marke.sorte == .highlight ? d + 3.5 : d * 2) : d) }
    }

    private func feder(_ f: CAShapeLayer, _ weg: String, zu: CGFloat) {
        let a = CASpringAnimation(perceptualDuration: 0.32, bounce: 0)
        a.keyPath = weg
        a.fromValue = f.presentation()?.value(forKeyPath: weg) ?? f.value(forKeyPath: weg)
        a.toValue = zu; a.duration = a.settlingDuration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        f.setValue(zu, forKeyPath: weg)
        CATransaction.commit()
        if !bewegungRuhig { f.add(a, forKey: weg) }
    }
}

extension Marke {
    /// `f`: Zeilen auf der Zeichenfläche. Zurück kommt eine Marke in PDF-Koordinaten und ihr Rahmen dort.
    static func aus(_ f: [CGRect], _ sorte: Sorte, _ farbe: Markenfarbe, auszug: String, abbildung: CGAffineTransform) -> (Marke, CGRect) {
        let zurueck = abbildung.inverted()
        let zeilen = f.map { r in
            [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
                .flatMap { let q = $0.applying(zurueck); return [q.x, q.y] }
        }
        let alles = f.dropFirst().reduce(f[0]) { $0.union($1) }
        return (Marke(sorte: sorte, farbe: farbe, zeilen: zeilen, auszug: auszug), alles.applying(zurueck))
    }

    /// Macht aus den Stücken, die PDFKit liefert (doppelt, zerteilt, durcheinander), Zeilen in Lesereihenfolge.
    static func ordne(_ stuecke: [(rahmen: CGRect, text: String)]) -> [(rahmen: CGRect, text: String)] {
        func hoehe(_ a: CGRect, _ b: CGRect) -> CGFloat { (min(a.maxY, b.maxY) - max(a.minY, b.minY)) / max(0.1, min(a.height, b.height)) }
        var zeilen: [[(rahmen: CGRect, text: String)]] = []
        for s in stuecke where s.rahmen.width > 0.5 && s.rahmen.height > 0.5 {
            let text = s.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let i = zeilen.firstIndex(where: { z in z.contains { hoehe($0.rahmen, s.rahmen) > 0.6 && $0.rahmen.insetBy(dx: -1.5 * s.rahmen.height, dy: 0).intersects(s.rahmen) } }) {
                if let j = zeilen[i].firstIndex(where: { $0.rahmen.intersection(s.rahmen).width > 0.8 * min($0.rahmen.width, s.rahmen.width) }) {
                    let alt = zeilen[i][j]
                    zeilen[i][j] = (alt.rahmen.union(s.rahmen), alt.text.count >= text.count ? alt.text : text)
                } else {
                    zeilen[i].append((s.rahmen, text))
                }
            } else {
                zeilen.append([(s.rahmen, text)])
            }
        }
        var aus = zeilen.map { z in
            let z = z.sorted { $0.rahmen.minX < $1.rahmen.minX }
            return (rahmen: z.dropFirst().reduce(z[0].rahmen) { $0.union($1.rahmen) }, text: z.map(\.text).joined(separator: " "))
        }
        // Stehen Zeilen nebeneinander, sind es Spalten: Dann gilt die Reihenfolge von PDFKit.
        let spalten = aus.indices.contains { i in aus.indices.contains { $0 > i && hoehe(aus[i].rahmen, aus[$0].rahmen) > 0.5 } }
        if !spalten { aus.sort { $0.rahmen.midY < $1.rahmen.midY } }
        // Enge Zeilen überlappen sich, dort läge die Farbe doppelt.
        for i in aus.indices.dropFirst() {
            let a = aus[i - 1].rahmen, b = aus[i].rahmen
            guard a.maxY > b.minY, a.minY < b.minY, a.maxX > b.minX, a.minX < b.maxX else { continue }
            let mitte = (a.maxY + b.minY) / 2
            aus[i - 1].rahmen.size.height = mitte - a.minY
            aus[i].rahmen = CGRect(x: b.minX, y: mitte, width: b.width, height: b.maxY - mitte)
        }
        return aus
    }

    /// Die Zeilen als ein Satz: Am Zeilenende getrennte Wörter wachsen wieder zusammen.
    static func auszug(_ zeilen: [String]) -> String {
        zeilen.reduce(into: "") { s, z in
            guard !z.isEmpty else { return }
            if s.last == "-" || s.last == "\u{AD}", s.dropLast().last?.isLetter == true, z.first?.isLowercase == true { s.removeLast() }
            else if !s.isEmpty { s += " " }
            s += z
        }
    }
}

extension Blattflaeche {
    /// Zeigt die Marken aller Seiten. shortcut: auch die unsichtbaren, bei Tausenden Marken nur die um den Ausschnitt.
    func gleicheMarken() {
        let je = Dictionary(grouping: m.kaesten.filter { $0.marke != nil }, by: \.seite)
        let rand = notizen.gleiche(je)
        for (seite, v) in markenLagen where je[seite] == nil {
            v.setze([], wahl: nil, abbildung: .identity, rand: [:], bewegt: markenDa)
        }
        for (seite, k) in je {
            let v = markenLagen[seite] ?? {
                let v = MarkierungsAnsicht(frame: m.seiten.flaeche(seite))
                markenLagen[seite] = v
                addSubview(v, positioned: .above, relativeTo: seitenAnsichten.first)
                return v
            }()
            let r = m.seiten.flaeche(seite)
            if v.frame != r { v.frame = r }
            let t = m.seiten.abbildung(seite).concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY))
            v.setze(k.map { ($0.id, $0.marke!) }, wahl: m.wahl, abbildung: t, rand: rand[seite] ?? [:], bewegt: markenDa)
        }
        markenDa = true
    }

    /// Andere Seiten oder eine andere Reihenfolge: alles neu, ohne Bewegung.
    func markenWeg() {
        markenLagen.values.forEach { $0.removeFromSuperview() }
        markenLagen = [:]; markenDa = false
        notizen.weg()
    }

    func markenNacht() {
        markenLagen.values.forEach { $0.wechsle() }; notizen.wechsle()
        for v in [eingabe, formEingabe?.rolle].compactMap({ $0 }) { Nacht.stelle(v) }
        auswahl.zeichne()
    }

    func marke(bei p: CGPoint) -> Kasten? {
        guard let i = m.seiten.seite(bei: p) else { return nil }
        let t = m.seiten.abbildung(i)
        return m.kaesten.last { $0.seite == i && $0.marke?.flaechen(t).contains { $0.insetBy(dx: -1, dy: -1).contains(p) } == true }
    }

    /// Ein Knopf oder eine Taste: markiert den gewählten Text oder ändert die gewählte Marke.
    @discardableResult
    func markiere(_ sorte: Marke.Sorte? = nil, _ farbe: Markenfarbe? = nil) -> Bool {
        guard !nurLesen else { return false }
        if let farbe { m.markenfarbe = farbe }
        if textwahl != nil { return lege(sorte ?? .highlight, m.markenfarbe) }
        guard let i = m.index(m.wahl), var k = m.kaesten[i].marke else { return false }
        if let sorte { k.sorte = k.sorte == sorte ? .highlight : sorte }     // nochmal drücken nimmt es zurück
        if let farbe { k.farbe = farbe }
        m.aendere(farbe == nil ? T("Marke ändern", "Change Mark") : T("Farbe der Marke", "Mark Color")) { m.kaesten[i].art = .marke(k) }
        return true
    }

    private func lege(_ sorte: Marke.Sorte, _ farbe: Markenfarbe) -> Bool {
        var neu: [Kasten] = [], weg: Set<UUID> = []
        for (seite, stuecke) in Dictionary(grouping: textStellen, by: \.seite).sorted(by: { $0.key < $1.key }) {
            let zeilen = Marke.ordne(stuecke.map { ($0.rahmen, $0.text) })
            guard !zeilen.isEmpty else { continue }
            let t = m.seiten.abbildung(seite)
            let (marke, rahmen) = Marke.aus(zeilen.map(\.rahmen), sorte, farbe, auszug: Marke.auszug(zeilen.map(\.text)), abbildung: t)
            var k = Kasten(seite: seite, art: .marke(marke), rahmen: rahmen)
            // Was die neue Marke ganz überdeckt, geht in ihr auf. Die Notiz bleibt.
            for alt in m.kaesten where alt.seite == seite && alt.marke?.sorte == sorte {
                let drin = alt.marke!.flaechen(t).allSatisfy { a in zeilen.contains { $0.rahmen.insetBy(dx: -2, dy: -3).contains(a) } }
                guard drin else { continue }
                weg.insert(alt.id)
                k.text = [k.text, alt.text].filter { !$0.isEmpty }.joined(separator: "\n")
            }
            neu.append(k)
        }
        guard let erste = neu.first else { return false }
        loescheTextwahl()
        m.aendere(T("Markieren", "Highlight")) {
            m.kaesten = m.kaesten.filter { !weg.contains($0.id) } + neu
            m.wahl = erste.id
        }
        return true
    }

    /// Die Notiz zur gewählten Marke. Ist nur Text gewählt, wird er dafür erst markiert.
    func schreibeNotiz() {
        guard !nurLesen else { return }
        if textwahl != nil, !lege(.highlight, m.markenfarbe) { return }
        guard let k = m.gewaehlt, k.marke != nil else { return }
        notizen.beginne(k.id)
    }
}
