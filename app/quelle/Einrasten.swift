// Gedruckte Formulare: Linie, Rahmen oder Kästchen unter dem Klick, gelesen aus dem Seitenbild.
// So geht es bei gezeichneten Linien genauso wie bei Scans. Maße in Anzeigepunkten der Seite (y nach unten).
import AppKit

nonisolated struct Einrasten {
    enum Fund: Equatable {
        case linie(CGRect)      // die Schreiblinie, minY ist ihre Oberkante beim Klick
        case rahmen(CGRect)     // der freie Platz in einem Rahmen oder einer Tabellenzelle
    }

    static let mass: CGFloat = 3        // Bildpunkte je Punkt
    // shortcut: Rahmen, die weiter als 150 über oder unter den Klick reichen, gelten als offen; erhöhen, falls das stört
    static let hoch: CGFloat = 150
    static let schmal: CGFloat = 40     // darunter ist es kein Platz für Text

    private let b: Int, h: Int, tinte: [Bool], oben: CGFloat
    private let x: Int, y: Int

    init?(_ v: Seiten.Vorlage, groesse: CGSize, bei p: CGPoint) {
        let blatt = CGRect(origin: .zero, size: groesse)
        let teil = CGRect(x: 0, y: (p.y - Self.hoch).rounded(), width: groesse.width, height: 2 * Self.hoch).intersection(blatt)
        guard blatt.contains(p), let k = Zeichner.zeichne(v, teil: teil, mass: Self.mass, raum: nil, nacht: false), let d = k.data else { return nil }
        let b = k.width, h = k.height, zeile = k.bytesPerRow, q = d.assumingMemoryBound(to: UInt8.self)
        let x = min(b - 1, Int(p.x * Self.mass)), y = min(h - 1, Int((p.y - teil.minY) * Self.mass))
        func hell(_ x: Int, _ y: Int) -> Int { let i = y * zeile + x * 4; return (Int(q[i]) * 18 + Int(q[i + 1]) * 183 + Int(q[i + 2]) * 55) >> 8 }
        // Papier ist, was rund um den Klick überwiegt: So zählt auch der Rand einer getönten Fläche als Linie.
        var nah: [Int] = []
        for j in max(0, y - 12)...min(h - 1, y + 12) { for i in max(0, x - 12)...min(b - 1, x + 12) { nah.append(hell(i, j)) } }
        nah.sort()
        let papier = nah[nah.count / 2]
        var t = [Bool](repeating: false, count: b * h)
        for j in 0..<h { for i in 0..<b where abs(hell(i, j) - papier) > 38 { t[j * b + i] = true } }
        (self.b, self.h, self.x, self.y, tinte, oben) = (b, h, x, y, t, teil.minY)
    }

    private func punkte(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> CGRect {
        CGRect(x: CGFloat(x0) / Self.mass, y: CGFloat(y0) / Self.mass + oben, width: CGFloat(x1 - x0 + 1) / Self.mass, height: CGFloat(y1 - y0 + 1) / Self.mass)
    }

    /// Alles, was vom Punkt aus ohne Linie dazwischen erreichbar ist. nil: offen, zu groß oder kein Rahmen.
    private func umrandet(_ x: Int, _ y: Int, hoechstens: Int) -> (x0: Int, y0: Int, x1: Int, y1: Int)? {
        // Lücken von einem Bildpunkt gelten als zu, sonst liefe es bei Scans aus.
        func zu(_ i: Int) -> Bool { tinte[i] || tinte[i + 1] || tinte[i + b] }
        guard x > 0, y > 0, x < b - 2, y < h - 2, !zu(y * b + x) else { return nil }
        var war = [Bool](repeating: false, count: b * h), offen = [y * b + x], zahl = 0
        var (x0, y0, x1, y1) = (x, y, x, y)
        war[offen[0]] = true
        while let i = offen.popLast() {
            let (u, v) = (i % b, i / b)
            guard u > 0, v > 0, u < b - 2, v < h - 2 else { return nil }
            zahl += 1
            x0 = min(x0, u); x1 = max(x1, u); y0 = min(y0, v); y1 = max(y1, v)
            guard x1 - x0 < hoechstens, y1 - y0 < hoechstens else { return nil }
            for n in [i - 1, i + 1, i - b, i + b] where !war[n] && !zu(n) { war[n] = true; offen.append(n) }
        }
        // Text im Rahmen fehlt in der Zahl. Zackige Zwischenräume füllen ihr Rechteck kaum.
        return Double(zahl) > 0.55 * Double((x1 - x0 + 1) * (y1 - y0 + 1)) ? (x0, y0, x1, y1) : nil
    }

    /// Das Kästchen zum Ankreuzen unter dem Klick oder knapp daneben, auch rund.
    var kaestchen: CGRect? {
        let r = Int(8 * Self.mass), s = 5
        var orte: [(Int, Int)] = []
        for v in stride(from: -r, through: r, by: s) { for u in stride(from: -r, through: r, by: s) { orte.append((u, v)) } }
        orte.sort { $0.0 * $0.0 + $0.1 * $0.1 < $1.0 * $1.0 + $1.1 * $1.1 }
        for (u, v) in orte where x + u > 0 && x + u < b && y + v > 0 && y + v < h {
            guard let f = umrandet(x + u, y + v, hoechstens: Int(32 * Self.mass)) else { continue }
            let k = punkte(f.x0, f.y0, f.x1, f.y1)
            if min(k.width, k.height) >= 5, max(k.width, k.height) < 1.5 * min(k.width, k.height) { return k }
        }
        return nil
    }

    /// Wohin Text mit dieser Zeilenhöhe gehört.
    func platz(zeile: CGFloat) -> Fund? {
        let f = umrandet(x, y, hoechstens: .max)
        // Rechenkästchen und einzelne Buchstabenfelder: Dort bleibt es beim freien Feld.
        if let f, CGFloat(f.x1 - f.x0) < Self.schmal * Self.mass { return nil }
        let flach = f.map { CGFloat($0.y1 - $0.y0) < 2.2 * zeile * Self.mass } ?? false
        // Die Unterkante des Rahmens ist selbst eine Linie, sie zählt nicht als Schreiblinie.
        if !flach, let l = linie(bis: min(h - 1, y + Int(1.3 * zeile * Self.mass), f.map { $0.y1 - 2 } ?? .max)) { return .linie(l) }
        return f.flatMap { frei($0) }.map(Fund.rahmen)
    }

    /// Der freie Teil des Rahmens rund um den Klick: rechts neben und unter dem, was schon darin gedruckt steht.
    private func frei(_ f: (x0: Int, y0: Int, x1: Int, y1: Int)) -> CGRect? {
        func spalte(_ i: Int) -> Bool { (max(f.y0, y - 6)...min(f.y1, y + 6)).filter { tinte[$0 * b + i] }.count > 1 }
        var l = x, r = x
        while l > f.x0, !spalte(l - 1) { l -= 1 }
        while r < f.x1, !spalte(r + 1) { r += 1 }
        guard CGFloat(r - l) >= Self.schmal * Self.mass else { return nil }
        func reihe(_ j: Int) -> Bool { (l + 3..<r - 2).filter { tinte[j * b + $0] }.count > 1 }
        var o = y, u = y
        while o > f.y0, !reihe(o - 1) { o -= 1 }
        while u < f.y1, !reihe(u + 1) { u += 1 }
        return punkte(l, o, r, u)
    }

    /// Eine dünne, lange Linie knapp unter dem Klick, auch gepunktet oder leicht schief. Text zählt nicht.
    private func linie(bis ende: Int) -> CGRect? {
        let anfang = max(3, y - Int(3 * Self.mass)), luecke = Int(4 * Self.mass)
        guard anfang <= ende else { return nil }
        /// Die Oberkante der Tinte in Spalte `i` nahe der Höhe `j`.
        func kante(_ i: Int, _ j: Int) -> Int? { (max(0, j - 2)...min(h - 1, j + 2)).first { tinte[$0 * b + i] } }
        func voll(_ i: Int, _ j: ClosedRange<Int>) -> Bool { j.contains { $0 >= 0 && $0 < h && tinte[$0 * b + i] } }
        for j in anfang...ende {
            guard let start = (0...6).flatMap({ [x - $0, x + $0] }).first(where: { $0 >= 0 && $0 < b && tinte[j * b + $0] }) else { continue }
            var spalten = 0, dick = 0, enden = [start, start]
            for (n, schritt) in [-1, 1].enumerated() {
                var i = start, hoehe = j, leer = 0
                while i >= 0, i < b, leer <= luecke {
                    if let k = kante(i, hoehe) {
                        hoehe = k; leer = 0; enden[n] = i; spalten += 1
                        // Buchstaben haben dicht darüber oder darunter Tinte, eine Linie steht frei.
                        if voll(i, k - 7...k - 3) || voll(i, k + 8...k + 10) { dick += 1 }
                    } else { leer += 1 }
                    i += schritt
                }
            }
            let lang = enden[1] - enden[0]
            if CGFloat(lang) >= Self.schmal * Self.mass, spalten * 5 > lang, dick * 8 < spalten { return punkte(enden[0], j, enden[1], j) }
        }
        return nil
    }
}

extension Modell {
    /// Setzt ein Häkchen oder nimmt es weg, wenn in diesem Kästchen schon eines sitzt.
    func hake(seite: Int, bei p: CGPoint) {
        let o = seiten.flaeche(seite).origin
        var stil = vorgabe, mitte = p
        if let r = Einrasten(seiten.vorlage(seite), groesse: seiten.anzeige(seite), bei: CGPoint(x: p.x - o.x, y: p.y - o.y))?.kaestchen?.offsetBy(dx: o.x, dy: o.y) {
            if let i = kaesten.lastIndex(where: { $0.seite == seite && $0.art == .haken && r.contains(CGPoint(x: sicht($0).midX, y: sicht($0).midY)) }) {
                aendere(T("Häkchen entfernen", "Remove Checkmark")) { _ = kaesten.remove(at: i) }
                return
            }
            stil.groesse = max(4, (min(r.width, r.height) / 1.2).rounded())
            mitte = CGPoint(x: r.midX, y: r.midY)
        }
        let g = stil.groesse * 1.2
        aendere(T("Häkchen", "Checkmark")) { kaesten.append(neu(.haken, seite: seite, bei: CGPoint(x: mitte.x - g / 2, y: mitte.y - g / 2), stil: stil)) }
    }

    /// Ein leeres Textfeld auf der Linie oder im Rahmen unter dem Klick. nil: Dort ist nichts zum Einrasten.
    func eingerastet(seite: Int, bei p: CGPoint, zeile: CGFloat) -> Kasten? {
        let o = seiten.flaeche(seite).origin
        guard let f = Einrasten(seiten.vorlage(seite), groesse: seiten.anzeige(seite), bei: CGPoint(x: p.x - o.x, y: p.y - o.y))?.platz(zeile: zeile) else { return nil }
        var r: CGRect
        switch f {
        case .linie(let l): r = CGRect(x: l.minX + 1, y: l.minY - zeile, width: l.width - 2, height: zeile)
        case .rahmen(let k):
            r = CGRect(x: k.minX + 3, y: k.midY - zeile / 2, width: k.width - 6, height: zeile)
            // In hohen Rahmen beginnt der Text dort, wo geklickt wurde.
            if k.height > 2.2 * zeile { r.origin.y = min(max(p.y - o.y - zeile / 2, k.minY + 2), k.maxY - zeile) }
        }
        var k = Kasten(seite: seite, art: .text, stil: vorgabe)
        k.festeBreite = true
        setze(&k, sicht: r.offsetBy(dx: o.x, dy: o.y))
        passeAn(&k)
        return k
    }
}
