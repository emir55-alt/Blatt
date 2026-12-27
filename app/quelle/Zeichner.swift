// Zeichnet die Seiten im Hintergrund und hält nur, was in der Nähe des Sichtbaren liegt.
// Der Hauptthread wartet nie auf eine Seite: Bis das neue Bild da ist, steht das alte (oder weißes Papier).
import AppKit
import PDFKit

final class Zeichner {
    /// Mehr Bildpunkte bekommt eine ganze Seite nicht (24 MB). Darüber kommt der sichtbare Teil scharf dazu.
    static let meiste: CGFloat = 6_000_000
    /// So viel darf neben dem Sichtbaren liegen bleiben.
    static let vorrat = 64_000_000

    private unowned let flaeche: Blattflaeche
    private let reihe = DispatchQueue(label: "blatt.zeichner", qos: .userInteractive)
    private(set) var arbeitet = false
    private var zuletzt: [Int] = []     // Seiten mit Bild, die zuletzt gebrauchten hinten
    private var hoehe: CGFloat = 0, abwaerts = true
    private(set) var gezeichnet = 0

    init(_ f: Blattflaeche) { flaeche = f }

    private struct Auftrag { let seite: Int; let teil: CGRect; let mass: CGFloat; let ganz: Bool }

    /// Die Seitenansichten sind neu: Übernommene Bilder zählen weiter zum Vorrat.
    func neueAnsichten() { zuletzt = flaeche.seitenAnsichten.indices.filter { flaeche.seitenAnsichten[$0].bytes > 0 } }

    /// Nach jedem Rollen, Zoomen und Ändern: Fehlt etwas, wird es gezeichnet, das Sichtbare zuerst.
    func gleiche() {
        flaeche.haengeSeiten()
        guard !arbeitet else { return }
        guard let a = naechster() else { raeume(); return }
        arbeitet = true
        let v = flaeche.seitenAnsichten[a.seite], fassung = v.fassung, seiten = flaeche.m.seiten
        let blatt = seiten.vorlage(a.seite)
        let raum = flaeche.window?.colorSpace?.cgColorSpace
        reihe.async {
            let k = Self.zeichne(blatt, teil: a.teil, mass: a.mass, raum: raum)
            DispatchQueue.main.async {
                self.arbeitet = false
                self.gezeichnet += 1
                // Inzwischen neu aufgebaut oder geändert: verwerfen, `gleiche` holt es neu.
                if let k, self.flaeche.seitenAnsichten.indices.contains(a.seite), self.flaeche.seitenAnsichten[a.seite] === v {
                    if v.fassung == fassung {
                        seiten.zeichneDarueber(a.seite, in: k)
                        if let bild = k.makeImage() { v.nimm(bild, teil: a.teil, mass: a.mass, ganz: a.ganz) }
                    }
                } else if k == nil { v.gescheitert(teil: a.teil, mass: a.mass, ganz: a.ganz) }
                self.zuletzt.removeAll { $0 == a.seite }
                self.zuletzt.append(a.seite)
                self.gleiche()
            }
        }
    }

    private func naechster() -> Auftrag? {
        guard let rolle = flaeche.enclosingScrollView, let fenster = flaeche.window, !flaeche.seitenAnsichten.isEmpty else { return nil }
        let sicht = flaeche.visibleRect
        guard !sicht.isEmpty else { return nil }
        if sicht.minY != hoehe { abwaerts = sicht.minY > hoehe; hoehe = sicht.minY }
        let seiten = flaeche.m.seiten, mass = rolle.magnification * fenster.backingScaleFactor
        let da = seiten.sichtbar(sicht)
        // Erst das Sichtbare ganz, dann seine scharfen Teile, dann zwei Seiten voraus und eine zurück.
        let voraus = abwaerts ? [da.upperBound + 1, da.upperBound + 2, da.lowerBound - 1] : [da.lowerBound - 1, da.lowerBound - 2, da.upperBound + 1]
        func ganz(_ i: Int) -> Auftrag? {
            let g = seiten.anzeige(i), m = min(mass, (Self.meiste / (g.width * g.height)).squareRoot())
            return flaeche.seitenAnsichten[i].passt(m) ? nil : Auftrag(seite: i, teil: CGRect(origin: .zero, size: g), mass: m, ganz: true)
        }
        for i in da { if let a = ganz(i) { return a } }
        for i in da {
            let f = seiten.flaeche(i), blatt = CGRect(origin: .zero, size: f.size)
            guard mass * mass * f.width * f.height > Self.meiste * 1.02 else { continue }
            let hier = sicht.offsetBy(dx: -f.minX, dy: -f.minY).intersection(blatt)
            guard !hier.isEmpty, !flaeche.seitenAnsichten[i].scharf(hier, mass) else { continue }
            // Etwas Rand, damit kurzes Rollen nichts Neues braucht.
            return Auftrag(seite: i, teil: hier.insetBy(dx: -hier.width * 0.2, dy: -hier.height * 0.3).intersection(blatt), mass: mass, ganz: false)
        }
        for i in voraus where seiten.gibt(i) { if let a = ganz(i) { return a } }
        return nil
    }

    /// Gibt Bilder frei, die weit weg liegen und nicht mehr in den Vorrat passen.
    private func raeume() {
        let da = flaeche.m.seiten.sichtbar(flaeche.visibleRect)
        let nah = (da.lowerBound - 2)...(da.upperBound + 2)
        var summe = 0
        for i in zuletzt.reversed() where flaeche.seitenAnsichten.indices.contains(i) {
            let v = flaeche.seitenAnsichten[i]
            if !da.contains(i) { v.ohneTeil() }
            guard !nah.contains(i) else { continue }
            summe += v.bytes
            if summe > Self.vorrat { v.leere() }
        }
        zuletzt.removeAll { !flaeche.seitenAnsichten.indices.contains($0) || flaeche.seitenAnsichten[$0].bytes == 0 }
    }

    /// `teil` in Anzeigepunkten der Seite (y nach unten), `mass` Bildpunkte je Punkt. Weißes Papier darunter.
    nonisolated static func zeichne(_ v: Seiten.Vorlage, teil: CGRect, mass: CGFloat, raum: CGColorSpace?, nacht: Bool = Nacht.an) -> CGContext? {
        let b = max(1, Int((teil.width * mass).rounded())), h = max(1, Int((teil.height * mass).rounded()))
        func kontext(_ r: CGColorSpace) -> CGContext? {
            CGContext(data: nil, width: b, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: r,
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        }
        guard let k = raum.flatMap(kontext) ?? kontext(CGColorSpace(name: CGColorSpace.sRGB)!) else { return nil }
        k.setFillColor(CGColor(gray: 1, alpha: 1))
        k.fill(CGRect(x: 0, y: 0, width: b, height: h))
        // y nach unten wie auf der Zeichenfläche, Ursprung an der linken oberen Ecke der Seite.
        k.translateBy(x: 0, y: CGFloat(h))
        k.scaleBy(x: CGFloat(b) / teil.width, y: -CGFloat(h) / teil.height)
        k.translateBy(x: -teil.minX, y: -teil.minY)
        v.zeichne(in: k)
        if nacht { Nacht.faerbe(k) }
        return k
    }
}
