// Setzt einen Formelbaum mit CoreText und CoreGraphics (Vektor). Maße und größere Klammern
// und Wurzeln kommen aus der MATH-Tabelle von STIX Two Math, die macOS mitbringt.
import AppKit
import CoreText

/// Ein gesetztes Stück: Breite, Höhe über und Tiefe unter der Grundlinie, und wie man es zeichnet.
/// Gezeichnet wird in ein Koordinatensystem mit y nach unten, `p` liegt auf der Grundlinie.
nonisolated struct Satzkasten {
    var b: CGFloat = 0, o: CGFloat = 0, u: CGFloat = 0
    var zeichne: (CGContext, CGPoint) -> Void = { _, _ in }

    static func neben(_ teile: [Satzkasten]) -> Satzkasten {
        var x: CGFloat = 0
        var lage: [(Satzkasten, CGFloat)] = []
        for t in teile { lage.append((t, x)); x += t.b }
        return Satzkasten(b: x, o: teile.map(\.o).max() ?? 0, u: teile.map(\.u).max() ?? 0) { k, p in
            for (t, dx) in lage { t.zeichne(k, CGPoint(x: p.x + dx, y: p.y)) }
        }
    }

    static func raum(_ b: CGFloat) -> Satzkasten { Satzkasten(b: b) }
}

/// Die Mathematikschrift und ihre Maßtabelle, einmal gelesen.
private nonisolated struct Mathschrift {
    static let eine = Mathschrift()
    let basis = CTFontCreateWithName("STIXTwoMath-Regular" as CFString, 1000, nil)
    private let tabelle: [UInt8]

    init() {
        let t = CTFontCopyTable(basis, CTFontTableTag(0x4D415448), [])          // "MATH"
        tabelle = t.map { [UInt8]($0 as Data) } ?? []
    }

    func schrift(_ g: CGFloat) -> CTFont { CTFontCreateCopyWithAttributes(basis, g, nil, nil) }

    private func u16(_ i: Int) -> Int { i >= 0 && i + 1 < tabelle.count ? Int(tabelle[i]) << 8 | Int(tabelle[i + 1]) : 0 }
    private func s16(_ i: Int) -> Int { Int(Int16(bitPattern: UInt16(u16(i)))) }

    /// Verkleinerung für Hoch- und Tiefzahlen.
    var klein: CGFloat { let v = s16(u16(4)); return v > 0 ? CGFloat(v) / 100 : 0.7 }

    /// Ein Wert aus MathConstants als Anteil der Schriftgröße (Nummer laut OpenType).
    func mass(_ n: Int, _ sonst: CGFloat) -> CGFloat {
        let v = s16(u16(4) + 8 + n * 4)
        return v == 0 ? sonst : CGFloat(v) / CGFloat(CTFontGetUnitsPerEm(basis))
    }

    /// Die kleinste Zeichenvariante, die mindestens `hoch` (Anteil der Schriftgröße) misst.
    func variante(_ glyphe: CGGlyph, hoch: CGFloat) -> CGGlyph {
        let v = u16(8)
        guard v > 0 else { return glyphe }
        let deckung = v + u16(v + 2), anzahl = u16(v + 6)
        var nummer: Int?
        if u16(deckung) == 1 {
            for i in 0..<u16(deckung + 2) where u16(deckung + 4 + 2 * i) == Int(glyphe) { nummer = i }
        } else {
            for i in 0..<u16(deckung + 2) {
                let e = deckung + 4 + 6 * i
                if Int(glyphe) >= u16(e) && Int(glyphe) <= u16(e + 2) { nummer = u16(e + 4) + Int(glyphe) - u16(e) }
            }
        }
        guard let n = nummer, n < anzahl else { return glyphe }
        let bau = v + u16(v + 10 + 2 * n), einheiten = CGFloat(CTFontGetUnitsPerEm(basis))
        var letzte = glyphe
        for i in 0..<u16(bau + 2) {
            letzte = CGGlyph(u16(bau + 4 + 4 * i))
            if CGFloat(u16(bau + 6 + 4 * i)) / einheiten >= hoch { break }
        }
        return letzte
    }
}

nonisolated struct Formelsatz {
    let farbe: CGColor
    let fett: Bool
    private let m = Mathschrift.eine

    /// So viel größer als der Fließtext, dass die Kleinbuchstaben gleich hoch wirken.
    static func groesse(neben text: NSFont) -> CGFloat {
        let x = CTFontGetXHeight(Mathschrift.eine.schrift(text.pointSize))
        return text.pointSize * min(1.15, max(1, text.xHeight / max(x, 1)))
    }

    private func bereit(_ k: CGContext) {
        k.setFillColor(farbe); k.setStrokeColor(farbe)
    }

    private func glyphen(_ k: CGContext, _ p: CGPoint, _ g: CGFloat, _ tun: (CGContext) -> Void) {
        k.saveGState()
        bereit(k)
        if fett { k.setTextDrawingMode(.fillStroke); k.setLineWidth(g * 0.028) } else { k.setTextDrawingMode(.fill) }
        k.translateBy(x: p.x, y: p.y)
        k.scaleBy(x: 1, y: -1)
        k.textMatrix = .identity
        k.textPosition = .zero
        tun(k)
        k.restoreGState()
    }

    private func linie(_ k: CGContext, _ r: CGRect) {
        k.saveGState(); bereit(k); k.fill(r); k.restoreGState()
    }

    private func lauf(_ s: String, _ g: CGFloat) -> Satzkasten {
        let a: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): m.schrift(g),
                                                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]
        let zeile = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: a))
        let b = CGFloat(CTLineGetTypographicBounds(zeile, nil, nil, nil))
        let r = CTLineGetBoundsWithOptions(zeile, .useGlyphPathBounds)
        return Satzkasten(b: b, o: max(0, r.maxY), u: max(0, -r.minY)) { k, p in
            glyphen(k, p, g) { CTLineDraw(zeile, $0) }
        }
    }

    /// Variablen stehen wie im Schulbuch kursiv: die kursiven Mathematikzeichen aus Unicode.
    private static func kursiv(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { c in
            let v = c.value
            let n: UInt32 = switch v {
            case 0x68: 0x210E
            case 0x61...0x7A: 0x1D44E + v - 0x61
            case 0x41...0x5A: 0x1D434 + v - 0x41
            case 0x3B1...0x3C9: 0x1D6FC + v - 0x3B1
            default: v
            }
            return Unicode.Scalar(n) ?? c
        }))
    }

    private func glyphe(_ c: UniChar, _ g: CGFloat) -> CGGlyph {
        var zeichen = c, nummer = CGGlyph(0)
        CTFontGetGlyphsForCharacters(m.schrift(g), &zeichen, &nummer, 1)
        return nummer
    }

    private func umriss(_ nummer: CGGlyph, _ g: CGFloat) -> (CGRect, CGFloat) {
        var n = nummer
        let f = m.schrift(g)
        let r = CTFontGetBoundingRectsForGlyphs(f, .horizontal, &n, nil, 1)
        return (r, CGFloat(CTFontGetAdvancesForGlyphs(f, .horizontal, &n, nil, 1)))
    }

    private func einzeln(_ nummer: CGGlyph, _ g: CGFloat, hebe: CGFloat) -> Satzkasten {
        let (r, b) = umriss(nummer, g)
        let f = m.schrift(g)
        return Satzkasten(b: b, o: max(0, r.maxY + hebe), u: max(0, -(r.minY + hebe))) { k, p in
            glyphen(k, CGPoint(x: p.x, y: p.y - hebe), g) { var n = nummer, o = CGPoint.zero; CTFontDrawGlyphs(f, &n, &o, 1, $0) }
        }
    }

    /// Eine Klammer, so hoch wie der Inhalt und auf der Bruchachse zentriert.
    private func klammer(_ zeichen: String, _ innen: Satzkasten, _ g: CGFloat) -> Satzkasten {
        if innen.o <= g * 0.8 && innen.u <= g * 0.28 { return lauf(zeichen, g) }
        let achse = m.mass(1, 0.26) * g
        let brauche = 2 * max(innen.o - achse, innen.u + achse)
        let nummer = m.variante(glyphe(zeichen.utf16.first!, g), hoch: brauche * 0.94 / g)
        let (r, _) = umriss(nummer, g)
        return einzeln(nummer, g, hebe: achse - r.midY)
    }

    private func wurzel(_ innen: Satzkasten, _ g: CGFloat) -> Satzkasten {
        let strich = m.mass(47, 0.068) * g, oben = max(innen.o, g * 0.68), unten = max(innen.u, g * 0.05)
        var luft = m.mass(45, 0.085) * g
        let nummer = m.variante(glyphe(0x221A, g), hoch: (oben + unten + luft + strich) / g)
        let (r, b) = umriss(nummer, g)
        luft += max(0, r.height - (oben + unten + luft + strich)) / 2
        let dach = oben + luft + strich
        let hebe = dach - r.maxY
        let zeichen = einzeln(nummer, g, hebe: hebe)
        let rand = g * 0.06
        return Satzkasten(b: b + innen.b + rand, o: dach + m.mass(48, 0.068) * g, u: max(innen.u, -(r.minY + hebe))) { k, p in
            zeichen.zeichne(k, p)
            linie(k, CGRect(x: p.x + b - strich * 0.3, y: p.y - dach, width: innen.b + rand + strich * 0.3, height: strich))
            innen.zeichne(k, CGPoint(x: p.x + b, y: p.y))
        }
    }

    private func bruch(_ z: Satzkasten, _ n: Satzkasten, _ g: CGFloat) -> Satzkasten {
        let strich = m.mass(34, 0.068) * g, achse = m.mass(1, 0.26) * g
        let hoch = max(m.mass(28, 0.585) * g, z.u + m.mass(32, 0.068) * g * 1.5 + strich / 2 + achse)
        let tief = max(m.mass(30, 0.64) * g, n.o + m.mass(35, 0.068) * g * 1.5 + strich / 2 - achse)
        let b = max(z.b, n.b) + g * 0.24
        return Satzkasten(b: b + g * 0.1, o: hoch + z.o, u: tief + n.u) { k, p in
            let x = p.x + g * 0.05
            linie(k, CGRect(x: x, y: p.y - achse - strich / 2, width: b, height: strich))
            z.zeichne(k, CGPoint(x: x + (b - z.b) / 2, y: p.y - hoch))
            n.zeichne(k, CGPoint(x: x + (b - n.b) / 2, y: p.y + tief))
        }
    }

    private func skript(_ basis: Satzkasten, tief: Satzkasten?, hoch: Satzkasten?, striche: Satzkasten?, schraeg: CGFloat, _ g: CGFloat) -> Satzkasten {
        var hebe = max(m.mass(7, 0.36) * g, basis.o - m.mass(10, 0.23) * g)
        if let h = hoch { hebe = max(hebe, h.u + m.mass(9, 0.12) * g) }
        var senke = max(m.mass(4, 0.21) * g, basis.u + m.mass(6, 0.16) * g)
        if let t = tief { senke = max(senke, t.o - m.mass(5, 0.36) * g) }
        if let h = hoch, let t = tief {
            let luecke = (hebe - h.u) + (senke - t.o), soll = m.mass(11, 0.15) * g
            if luecke < soll { senke += soll - luecke }
        }
        let nachStrich = basis.b + (striche?.b ?? 0)
        let xHoch = nachStrich + schraeg
        let rechts = max(xHoch + (hoch?.b ?? 0), basis.b + (tief?.b ?? 0), nachStrich) + g * 0.04
        let o = max(basis.o, striche?.o ?? 0, hoch.map { $0.o + hebe } ?? 0)
        let u = max(basis.u, tief.map { $0.u + senke } ?? 0)
        return Satzkasten(b: rechts, o: o, u: u) { k, p in
            basis.zeichne(k, p)
            striche?.zeichne(k, CGPoint(x: p.x + basis.b, y: p.y))
            hoch?.zeichne(k, CGPoint(x: p.x + xHoch, y: p.y - hebe))
            tief?.zeichne(k, CGPoint(x: p.x + basis.b, y: p.y + senke))
        }
    }

    /// `ebene` 0 ist die Zeile selbst, darüber Hoch- und Tiefzahlen (ohne Zwischenräume).
    func setze(_ k: Knoten, _ g: CGFloat, ebene: Int = 0, imBruch: Bool = false) -> Satzkasten {
        func s(_ k: Knoten) -> Satzkasten { setze(k, g, ebene: ebene, imBruch: imBruch) }
        func kleiner(_ k: Knoten) -> Satzkasten { setze(k, ebene < 2 ? g * (ebene == 0 ? m.klein : 0.8) : g, ebene: ebene + 1, imBruch: imBruch) }
        switch k {
        case .zahl(let t): return lauf(t, g)
        case .buchstabe(let t): return lauf(Self.kursiv(t), g)
        case .wort(let t): return lauf(t, g)
        case .luecke: return .raum(g * 0.25)
        case .zeichen(let t, let a):
            let z = lauf(t, g)
            let r: CGFloat = ebene > 0 ? 0 : a == .binaer ? g * 0.2 : a == .relation ? g * 0.27 : 0
            if a == .satz { return .neben([z, .raum(g * (ebene > 0 ? 0.05 : 0.2))]) }
            return .neben([.raum(r), z, .raum(r)])
        case .reihe(let teile):
            var kasten: [Satzkasten] = []
            for (i, t) in teile.enumerated() {
                if i > 0, case .wort = teile[i - 1] {          // „sin x“, aber „sin(x)“
                    if case .klammer = t {} else { kasten.append(.raum(g * 0.12)) }
                }
                kasten.append(s(t))
            }
            return .neben(kasten)
        case .klammer(let i):
            let innen = s(i)
            return .neben([klammer("(", innen, g), innen, klammer(")", innen, g)])
        case .wurzel(let i): return wurzel(s(i), g)
        case .bruch(let z, let n):
            // Brüche in der Zeile in voller Größe, verschachtelte etwas kleiner.
            let gr = imBruch ? g * 0.82 : g
            return bruch(setze(z, gr, ebene: ebene, imBruch: true), setze(n, gr, ebene: ebene, imBruch: true), g)
        case .skript(let basis, let tief, let hoch, let striche):
            var schraeg: CGFloat = 0
            if case .buchstabe(let t) = basis, "fTFPVWYN".contains(t) { schraeg = g * 0.08 }
            return skript(s(basis), tief: tief.map(kleiner), hoch: hoch.map(kleiner),
                          striche: striche > 0 ? lauf(String(repeating: "′", count: striche), g) : nil, schraeg: schraeg, g)
        }
    }
}
