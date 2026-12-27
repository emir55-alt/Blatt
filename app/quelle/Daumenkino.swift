// Das ganze Dokument als Stapel, von der Seite gesehen. Wo man liest, klappen die Blätter auf.
// Folgt dem Papier. Ziehen blättert, das Papier läuft mit, Loslassen mit Schwung läuft weiter.
import SwiftUI
import AppKit

final class Daumenkino: NSView {
    static let breite: CGFloat = 140
    private static let blatt: CGFloat = 88, rechts: CGFloat = 26
    private static let auf: CGFloat = 158, eng: CGFloat = 2.0      // wie weit und auf wie viele Blätter der Stapel aufgeht
    private static let sand = CGColor(srgbRed: 0.84, green: 0.78, blue: 0.63, alpha: 1)

    private unowned let s: Steuerung
    private let kanten = CAShapeLayer(), kapitel = CAShapeLayer(), funde = CAShapeLayer(), oben = CALayer()
    private var blaetter: [Int: Blattebene] = [:]
    private var laedt: Set<Int> = []
    private var c: CGFloat = 0
    private var kapitelSeiten: [Int] = [], fundSeiten: [Int] = [], striche: [Farbstrich] = []
    private let farben = Dictionary(uniqueKeysWithValues: Markenfarbe.allCases.map { ($0, CAShapeLayer()) })
    private lazy var feder = Feder(self) { [weak self] w in self?.nimm(w) }
    private var fuehrt = false          // der Stapel führt, das Papier folgt
    private var griff: (y: CGFloat, c: CGFloat, zeit: TimeInterval)?, zieht = false, spur: [(TimeInterval, CGFloat)] = []

    private final class Blattebene: CALayer {
        let dunkel = CALayer()
        override init() {
            super.init()
            contentsGravity = .resizeAspectFill; masksToBounds = true
            allowsEdgeAntialiasing = true
            dunkel.backgroundColor = .black
            addSublayer(dunkel)
        }
        override init(layer: Any) { super.init(layer: layer) }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSublayers() { dunkel.frame = bounds }
    }

    init(_ s: Steuerung) {
        self.s = s
        super.init(frame: .zero)
        wantsLayer = true
        for (l, farbe) in [(kanten, CGColor(gray: 1, alpha: 0.30)), (kapitel, CGColor(gray: 1, alpha: 0.85)), (funde, Self.sand)] {
            l.strokeColor = farbe; l.fillColor = nil; l.lineWidth = l === funde ? 1.5 : 1
            l.actions = ["path": NSNull()]
            layer!.addSublayer(l)
        }
        layer!.addSublayer(oben)
        for (f, l) in farben {
            l.strokeColor = f.linie.cgColor; l.fillColor = nil; l.lineWidth = 2.5; l.zPosition = 1
            l.actions = ["path": NSNull()]
            layer!.addSublayer(l)
        }
        s.daumen = self
        c = s.position
        setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(T("Seiten", "Pages"))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    private var zahl: Int { s.m.seiten.zahl }

    // MARK: Von außen

    /// Das Papier wurde gerollt.
    func folge(_ p: CGFloat) {
        guard !fuehrt else { return }
        if feder.laeuft || abs(p - c) > 1.5 { feder.zu(p, ab: c, dauer: 0.5, sprung: 0.06, genau: 0.004) } else { nimm(p) }
    }

    func setze(kapitel k: [Int], funde f: [Int], marken: [Farbstrich]) { kapitelSeiten = k; fundSeiten = f; striche = marken; zeichne() }

    func neueBilder() { laedt = []; for i in blaetter.keys { lade(i) }; zeichne() }

    /// Für Bilder: der Stapel an einer Stelle, als würde gezogen.
    func probe(_ p: CGFloat) {
        fuehrt = p >= 0
        if p >= 0 { feder.setze(p) } else { s.stand.blaettert = nil }
    }

    // MARK: Form

    private var ratio: CGFloat { let g = s.m.seiten.flaeche(min(zahl - 1, max(0, Int(c.rounded())))).size; return min(1.6, g.height / g.width) }

    /// Der Stapel zwischen den beiden Enden. Kurze Dokumente liegen lockerer und stehen in der Mitte.
    private var form: (oben: CGFloat, je: CGFloat) {
        let rand = Self.blatt * ratio / 2 + 6
        let von: CGFloat = 58 + rand * 0.35, bis = bounds.height - 24 - rand * 0.35, n = CGFloat(max(1, zahl - 1))
        let fach = Self.auf * (tanh((n - c) / Self.eng) + tanh(c / Self.eng))
        let je = min(7, max(0.2, (bis - von - fach) / n)), ganz = je * n + fach
        return (von + (bis - von - ganz) / 2, je)
    }

    private func y(_ i: CGFloat, _ f: (oben: CGFloat, je: CGFloat)) -> CGFloat {
        f.oben + f.je * i + Self.auf * (tanh((i - c) / Self.eng) + tanh(c / Self.eng))
    }

    private func nimm(_ w: CGFloat) {
        c = w
        if fuehrt {
            s.blaettereZu(w)
            let i = min(zahl - 1, max(0, Int(w.rounded())))
            if s.stand.blaettert != i { s.stand.blaettert = i }
        }
        zeichne()
    }

    override func layout() { super.layout(); kanten.frame = bounds; kapitel.frame = bounds; funde.frame = bounds; oben.frame = bounds; farben.values.forEach { $0.frame = bounds }; zeichne() }

    private func zeichne() {
        guard bounds.height > 100, zahl > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        let f = form, x1 = bounds.width - Self.rechts
        func linie(_ p: CGMutablePath, _ i: Int, _ ueber: CGFloat) {
            let d = CGFloat(i) - c, yy = y(CGFloat(i), f)
            // Weiter weg liegt der Stapel tiefer im Bild und wird schmaler.
            let schmal = 5 * tanh(abs(d) / 24)
            p.move(to: CGPoint(x: x1 - Self.blatt + schmal - ueber, y: yy)); p.addLine(to: CGPoint(x: x1 - schmal, y: yy))
        }
        let k = CGMutablePath(), schritt = max(1, Int((2.6 / f.je).rounded(.up)))
        for i in stride(from: 0, to: zahl, by: schritt) where abs(CGFloat(i) - c) > 3.6 { linie(k, i, 0) }
        kanten.path = k
        let kk = CGMutablePath()
        for i in kapitelSeiten where abs(CGFloat(i) - c) > 3.6 { linie(kk, i, 9) }
        kapitel.path = kk
        let ff = CGMutablePath()
        var letztes: CGFloat = -10
        for i in fundSeiten { let yy = y(CGFloat(i), f); if yy - letztes > 1.8 { linie(ff, i, 18); letztes = yy } }
        funde.path = ff
        // Farbe am rechten Schnitt, wie Klebezettel. Mehrere auf einer Seite liegen nebeneinander.
        var wege: [Markenfarbe: CGMutablePath] = [:], belegt: [Int: Set<Markenfarbe>] = [:]
        for q in striche where belegt[q.seite, default: []].insert(q.farbe).inserted {
            let x = x1 + 4 + 6 * CGFloat(belegt[q.seite]!.count - 1), yy = y(CGFloat(q.seite), f)
            let p = wege[q.farbe] ?? CGMutablePath()
            p.move(to: CGPoint(x: x, y: yy)); p.addLine(to: CGPoint(x: x + 5, y: yy))
            wege[q.farbe] = p
        }
        for (f, l) in farben { l.path = wege[f] }

        let mitte = Int(c.rounded()), da = max(0, mitte - 5)...min(zahl - 1, mitte + 5)
        for (i, b) in blaetter where !da.contains(i) { b.removeFromSuperlayer(); blaetter[i] = nil }
        for i in da {
            let b = blaetter[i] ?? {
                let b = Blattebene()
                b.backgroundColor = Nacht.papier
                b.cornerRadius = 1.5
                blaetter[i] = b
                oben.addSublayer(b)
                lade(i)
                return b
            }()
            let d = CGFloat(i) - c, g = s.m.seiten.flaeche(i).size, weit = abs(d)
            let hoch = Self.blatt * min(1.6, g.height / g.width)
            b.bounds = CGRect(x: 0, y: 0, width: Self.blatt, height: hoch)
            b.position = CGPoint(x: x1 - Self.blatt / 2, y: y(CGFloat(i), f))
            let w = 88 * tanh(d / 1.55) * .pi / 180
            // Jedes Blatt hat seine eigene Flucht, sonst kippen die am Rand anders als die in der Mitte.
            var t = CATransform3DIdentity
            t.m34 = -1 / 520
            t = CATransform3DTranslate(t, 0, 0, -weit * 9)
            t = CATransform3DRotate(t, w, 1, 0, 0)
            b.transform = t
            b.zPosition = -weit * 30
            b.opacity = Float(min(1, max(0, 5 - weit)))
            b.dunkel.opacity = Float(0.62 * (1 - cos(w)))
        }
        let yy = y(c, f).rounded()
        if s.stand.blaettert != nil, s.stand.daumenY != yy { s.stand.daumenY = yy }
    }

    private func lade(_ i: Int) {
        if let v = s.m.seiten.vorschau(i) { blaetter[i]?.contents = v }
        guard laedt.insert(i).inserted else { return }
        Task { [weak self] in
            guard let self else { return }
            await s.m.seiten.ladeVorschau(i, breite: 120)
            laedt.remove(i)
            guard let b = blaetter[i], let v = s.m.seiten.vorschau(i) else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            b.backgroundColor = Nacht.papier
            b.contents = v
            CATransaction.commit()
        }
    }

    // MARK: Hand

    /// Welche Seite an dieser Höhe liegt.
    private func seite(bei p: CGFloat) -> CGFloat {
        let f = form
        var u: CGFloat = 0, o = CGFloat(zahl - 1)
        for _ in 0..<24 { let m = (u + o) / 2; if y(m, f) < p { u = m } else { o = m } }
        return u
    }

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        s.flaeche.beendeTippen()
        feder.halt()
        griff = (p.y, c, e.timestamp); zieht = false; spur = [(e.timestamp, p.y)]
        druck(true)
    }

    override func mouseDragged(with e: NSEvent) {
        guard let g = griff else { return }
        let p = convert(e.locationInWindow, from: nil)
        if !zieht {
            guard abs(p.y - g.y) > 3 else { return }
            zieht = true
            s.merkeFuerZurueck()
            fuehrt = true
            griff = (p.y, c, e.timestamp)
            return
        }
        spur = spur.filter { e.timestamp - $0.0 < 0.08 } + [(e.timestamp, p.y)]
        var z = griff!.c + (p.y - griff!.y) / form.je.begrenzt(1.2, 12)
        let ende = CGFloat(zahl - 1)
        if z < 0 { z = gummi(z, 2) } else if z > ende { z = ende + gummi(z - ende, 2) }
        nimm(z)
    }

    override func mouseUp(with e: NSEvent) {
        druck(false)
        let p = convert(e.locationInWindow, from: nil)
        defer { griff = nil; zieht = false }
        guard zieht else {
            let i = Int(seite(bei: p.y).rounded())
            fuehrt = false
            if i != s.m.seite || abs(CGFloat(i) - c) > 0.6 { s.springe(i) }
            return
        }
        var v: CGFloat = 0
        if let a = spur.first, let b = spur.last, b.0 - a.0 > 0.004, e.timestamp - b.0 < 0.06 { v = (b.1 - a.1) / CGFloat(b.0 - a.0) / form.je.begrenzt(1.2, 12) }
        let ziel = min(CGFloat(zahl - 1), max(0, (c + schwung(v, 0.992)).rounded()))
        feder.fertig = { [weak self] in self?.lasse() }
        feder.zu(max(0, ziel - 0.25), ab: c, tempo: v, dauer: abs(v) > 20 ? 0.75 : 0.42, sprung: abs(v) > 20 ? 0.08 : 0, genau: 0.004)
    }

    private func lasse() {
        feder.fertig = {}
        fuehrt = false
        s.stand.blaettert = nil
    }

    /// Mit zwei Fingern über dem Stapel: schneller blättern als auf dem Papier.
    override func scrollWheel(with e: NSEvent) {
        feder.halt()
        fuehrt = true
        nimm(min(CGFloat(zahl - 1), max(0, c - e.scrollingDeltaY / form.je.begrenzt(3, 24))))
        if e.phase == .ended && e.momentumPhase == [] || e.momentumPhase == .ended || (e.phase == [] && e.momentumPhase == []) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in if self?.griff == nil { self?.lasse() } }
        }
    }

    private func druck(_ an: Bool) {
        let a = CASpringAnimation(perceptualDuration: 0.22, bounce: 0.3)
        a.keyPath = "transform.scale"
        a.fromValue = oben.presentation()?.value(forKeyPath: "transform.scale") ?? 1
        let z: CGFloat = an && !bewegungRuhig ? 0.97 : 1
        a.toValue = z
        CATransaction.begin(); CATransaction.setDisableActions(true); oben.setValue(z, forKeyPath: "transform.scale"); CATransaction.commit()
        oben.add(a, forKey: "druck")
    }
}

extension CGFloat { func begrenzt(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Swift.min(b, Swift.max(a, self)) } }

struct DaumenkinoSicht: NSViewRepresentable {
    let s: Steuerung, kapitel: [Int], funde: [Int], marken: [Farbstrich]
    func makeNSView(context: Context) -> Daumenkino { Daumenkino(s) }
    func updateNSView(_ v: Daumenkino, context: Context) { v.setze(kapitel: kapitel, funde: funde, marken: marken) }
    func sizeThatFits(_ p: ProposedViewSize, nsView: Daumenkino, context: Context) -> CGSize? { p.replacingUnspecifiedDimensions() }
}

/// Die Seitenzahl beim Blättern, auf Höhe der Hand.
struct Blaetterzahl: View {
    let s: Steuerung
    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let i = s.stand.blaettert {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(s.m.druckseite(i) ?? "\(i + 1)")
                        .font(.fira(84, .schmal)).monospacedDigit().tracking(-2)
                        .frame(height: 74)
                    if let k = Inhaltsliste.kapitel(s.m, bei: i) {
                        Text(k).font(.fira(14, .mittel)).lineLimit(1).opacity(0.8)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22).padding(.vertical, 14)
                .frame(maxWidth: 380, alignment: .trailing).fixedSize()
                .dunklesGlas(28)
                .offset(y: s.stand.daumenY - 62)
                .transition(.scale(0.6, anchor: .trailing).combined(with: .blurReplace))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open, value: s.stand.blaettert != nil)
        .allowsHitTesting(false)
    }
}

struct Farbstrich: Equatable { let seite: Int, farbe: Markenfarbe }
