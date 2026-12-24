// Die drei Ebenen auf der Zeichenfläche: Seite, Feld, Auswahlrahmen. Reines Zeichnen, keine Bedienung.
import AppKit

/// Weißes Papier mit dem Bild, das der Zeichner im Hintergrund macht.
final class SeitenAnsicht: NSView {
    private(set) var fassung = 0        // zählt hoch, wenn das Bild nicht mehr stimmt
    private(set) var bytes = 0
    private var mass: CGFloat = 0       // Bildpunkte je Punkt des ganzen Bildes, 0: keins oder veraltet
    private let teil = CALayer()        // bei starker Vergrößerung: der sichtbare Teil, scharf
    private var teilMass: CGFloat = 0
    private var blende: (Any, CGPoint)?     // das alte Bild und wo der Wechsel beginnt

    init(_ seiten: Seiten, _ nummer: Int) {
        super.init(frame: seiten.flaeche(nummer))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.backgroundColor = Nacht.papier
        layer?.contentsGravity = .resize
        shadow = NSShadow()
        layer?.shadowOpacity = 0.2
        layer?.shadowRadius = 3
        layer?.shadowOffset = CGSize(width: 0, height: -1)
        layer?.shadowPath = CGPath(rect: bounds, transform: nil)
        teil.contentsGravity = .resize
        teil.isHidden = true
        layer?.addSublayer(teil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func passt(_ m: CGFloat) -> Bool { abs(mass - m) < 0.001 }
    func scharf(_ r: CGRect, _ m: CGFloat) -> Bool { !teil.isHidden && abs(teilMass - m) < 0.001 && teil.frame.insetBy(dx: -0.5, dy: -0.5).contains(r) }

    func nimm(_ bild: CGImage, teil r: CGRect, mass m: CGFloat, ganz: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if ganz {
            if let (alt, p) = blende { enthuelle(alt, ab: p) }
            blende = nil
            layer?.backgroundColor = Nacht.papier
            layer?.contents = bild
            mass = m
            bytes = bild.bytesPerRow * bild.height
            leereTeil()
        } else {
            teil.contents = bild
            teil.frame = r
            teil.isHidden = false
            teilMass = m
        }
        CATransaction.commit()
    }

    /// Lässt sich nicht zeichnen: weißes Papier, ohne es endlos neu zu versuchen.
    func gescheitert(teil r: CGRect, mass m: CGFloat, ganz: Bool) {
        if ganz { mass = m } else { teil.frame = r; teil.isHidden = false; teilMass = m }
    }

    /// Hell und dunkel: Das alte Bild bleibt oben liegen, bis das neue da ist. Dann wächst ein Loch hinein.
    func wechsle(ab p: CGPoint) {
        if let alt = layer?.contents { blende = (alt, p) } else { layer?.backgroundColor = Nacht.papier }
        veralte()
    }

    private func enthuelle(_ alt: Any, ab p: CGPoint) {
        let oben = CALayer(), loch = CAShapeLayer()
        oben.contents = alt; oben.contentsGravity = .resize; oben.frame = bounds
        func form(_ r: CGFloat) -> CGPath {
            let f = CGMutablePath()
            f.addRect(bounds)
            f.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            return f
        }
        let weit = [CGPoint(x: 0, y: 0), CGPoint(x: bounds.maxX, y: 0), CGPoint(x: 0, y: bounds.maxY), CGPoint(x: bounds.maxX, y: bounds.maxY)].map { hypot($0.x - p.x, $0.y - p.y) }.max()!
        loch.fillRule = .evenOdd
        loch.path = form(weit)
        oben.mask = loch
        layer?.addSublayer(oben)
        let a = CABasicAnimation(keyPath: "path")
        a.fromValue = form(1); a.toValue = form(weit)
        a.duration = bewegungRuhig ? 0.01 : 0.75
        a.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.15, 1)
        CATransaction.setCompletionBlock { oben.removeFromSuperlayer() }
        loch.add(a, forKey: "loch")
    }

    func veralte() { fassung += 1; mass = 0; teilMass = 0 }
    func ohneTeil() { if !teil.isHidden { CATransaction.begin(); CATransaction.setDisableActions(true); leereTeil(); CATransaction.commit() } }
    private func leereTeil() { teil.contents = nil; teil.isHidden = true; teilMass = 0 }
    func leere() { layer?.contents = nil; mass = 0; bytes = 0; ohneTeil() }

    /// Bis das neue Bild da ist, steht das alte.
    func erbe(_ alt: SeitenAnsicht) { layer?.contents = alt.layer?.contents; bytes = alt.bytes }
}

final class KastenAnsicht: NSView {
    static let luft: CGFloat = 6
    private(set) var kasten: Kasten
    private var sicht = CGRect.zero
    private var punkte: [CGPoint] = []      // Stiftstrich, relativ zum Rahmen

    init(_ k: Kasten) {
        kasten = k
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerUsesCoreImageFilters = true
        Nacht.stelle(self)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func setze(_ k: Kasten, sicht r: CGRect, abbildung: CGAffineTransform) {
        let neu = Self.punkte(k, sicht: r, abbildung: abbildung)
        let f = r.insetBy(dx: -Self.luft, dy: -Self.luft)
        var a = kasten, b = k
        a.rahmen = .zero; b.rahmen = .zero
        let gleich = a == b && r.size == sicht.size && neu == punkte
        kasten = k; sicht = r; punkte = neu
        if frame != f { frame = f }
        if !gleich { needsDisplay = true }     // beim bloßen Verschieben wird nichts neu gezeichnet
    }

    override func draw(_ dirty: NSRect) {
        guard let k = NSGraphicsContext.current?.cgContext else { return }
        k.translateBy(x: Self.luft, y: Self.luft)
        Feldbild.zeichne(kasten, groesse: sicht.size, punkte: punkte)
    }

    /// Die Punkte eines Stiftstrichs, relativ zur linken oberen Ecke `r` auf der Zeichenfläche.
    static func punkte(_ k: Kasten, sicht r: CGRect, abbildung: CGAffineTransform) -> [CGPoint] {
        guard case .strich(let p) = k.art else { return [] }
        return p.map { let q = $0.applying(abbildung); return CGPoint(x: q.x - r.minX, y: q.y - r.minY) }
    }
}

/// Das Aussehen eines Feldes. Derselbe Code zeichnet auf den Bildschirm und in die Datei.
/// Zeichnet in den laufenden Kontext, y nach unten, Ursprung an der linken oberen Ecke des Rahmens.
enum Feldbild {
    static func zeichne(_ kasten: Kasten, groesse: CGSize, punkte: [CGPoint]) {
        var groesse = groesse
        let c = NSGraphicsContext.current?.cgContext
        c?.saveGState()
        defer { c?.restoreGState() }
        // Ein Strich ist mit seinen Punkten schon gedreht.
        if let g = kasten.dreh, !kasten.istStrich {
            c?.translateBy(x: groesse.width / 2, y: groesse.height / 2)
            c?.concatenate(.viertel(g))
            if g % 180 != 0 { groesse = CGSize(width: groesse.height, height: groesse.width) }
            c?.translateBy(x: -groesse.width / 2, y: -groesse.height / 2)
        }
        let farbe = kasten.stil.farbe.ns
        switch kasten.art {
        case .marke: break      // siehe MarkierungsAnsicht
        case .text:
            Satz.zeichne(kasten.inhalt, breite: groesse.width)
        case .haken:
            let b = groesse.width, h = groesse.height
            let p = NSBezierPath()
            p.move(to: CGPoint(x: b * 0.12, y: h * 0.55))
            p.line(to: CGPoint(x: b * 0.4, y: h * 0.82))
            p.line(to: CGPoint(x: b * 0.9, y: h * 0.16))
            p.lineWidth = max(1, kasten.stil.groesse * 0.14); p.lineCapStyle = .round; p.lineJoinStyle = .round
            farbe.setStroke(); p.stroke()
        case .unterschrift(let daten):
            guard let bild = Tinte.bild(daten, kasten.stil.farbe), let c = NSGraphicsContext.current?.cgContext else { return }
            c.saveGState()
            c.translateBy(x: 0, y: groesse.height)
            c.scaleBy(x: 1, y: -1)
            c.interpolationQuality = .high
            c.draw(bild, in: CGRect(origin: .zero, size: groesse))
            c.restoreGState()
        case .strich:
            guard let erster = punkte.first else { return }
            let p = NSBezierPath()
            p.move(to: erster)
            for q in punkte.dropFirst() { p.line(to: q) }
            p.lineWidth = 1.4; p.lineCapStyle = .round; p.lineJoinStyle = .round
            farbe.setStroke(); p.stroke()
        }
    }
}

enum Griff: String, CaseIterable {
    case links, rechts, ol, or, ul, ur
    var seitlich: Bool { self == .links || self == .rechts }
    func punkt(_ f: CGRect) -> CGPoint {
        switch self {
        case .links: CGPoint(x: f.minX, y: f.midY)
        case .rechts: CGPoint(x: f.maxX, y: f.midY)
        case .ol: CGPoint(x: f.minX, y: f.minY)
        case .or: CGPoint(x: f.maxX, y: f.minY)
        case .ul: CGPoint(x: f.minX, y: f.maxY)
        case .ur: CGPoint(x: f.maxX, y: f.maxY)
        }
    }
}

/// Rahmen und Griffe um das gewählte Feld. Bei jeder Vergrößerung gleich groß auf dem Bildschirm.
final class AuswahlAnsicht: NSView {
    static let luft: CGFloat = 16
    static let sand = NSColor(srgbRed: 0.83, green: 0.66, blue: 0.30, alpha: 1)
    private var rahmen = CGRect.zero
    private var griffe: [Griff] = []
    private var punkt: CGFloat = 1      // ein Bildschirmpunkt in Flächeneinheiten
    private var dreh = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// `f` ist der aufrechte Rahmen, `lage` dreht ihn auf die Fläche.
    func setze(_ f: CGRect, lage: CGAffineTransform, dreh d: Int, griffe g: [Griff], punkt s: CGFloat) {
        let aussen = f.applying(lage).insetBy(dx: -Self.luft * s, dy: -Self.luft * s)
        if f.size != rahmen.size || g != griffe || s != punkt || d != dreh || isHidden { needsDisplay = true }
        rahmen = f; griffe = g; punkt = s; dreh = d; isHidden = false
        frame = aussen
    }

    override func draw(_ dirty: NSRect) {
        let s = punkt
        let f = CGRect(x: -rahmen.width / 2, y: -rahmen.height / 2, width: rahmen.width, height: rahmen.height)
        let c = NSGraphicsContext.current!.cgContext
        c.translateBy(x: bounds.midX, y: bounds.midY)
        c.concatenate(.viertel(dreh))
        Self.sand.setStroke()
        let linie = NSBezierPath(roundedRect: f, xRadius: 3 * s, yRadius: 3 * s)
        linie.lineWidth = 1.5 * s; linie.stroke()
        for g in griffe {
            let p = g.punkt(f)
            let r = g.seitlich ? CGRect(x: p.x - 2.75 * s, y: p.y - 6 * s, width: 5.5 * s, height: 12 * s)
                               : CGRect(x: p.x - 4.5 * s, y: p.y - 4.5 * s, width: 9 * s, height: 9 * s)
            let form = NSBezierPath(roundedRect: r, xRadius: r.width / 2, yRadius: r.width / 2)
            NSColor.white.setFill(); form.fill()
            form.lineWidth = 1.5 * s; form.stroke()
        }
    }
}
