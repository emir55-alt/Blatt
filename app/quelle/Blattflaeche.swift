// Die Zeichenfläche: alle Maus- und Tastenregeln an einer Stelle.
// Klick wählt, Ziehen verschiebt, Griffe ändern die Größe. Geschrieben wird NUR nach Doppelklick
// oder direkt nach dem Anlegen.
import AppKit
import PDFKit

final class Blattflaeche: NSView, NSTextViewDelegate, NSMenuItemValidation {
    let m: Modell
    var seitenAnsichten: [SeitenAnsicht] = []
    let papier = Papierstapel()             // darin hängen nur die Seiten in der Nähe
    private var felder: [UUID: KastenAnsicht] = [:]
    let auswahl = AuswahlAnsicht()
    var marken: [Int: MarkenAnsicht] = [:]
    var textwahl: PDFSelection?             // schließt die Feldauswahl aus und umgekehrt
    var textStellen: [(seite: Int, rahmen: CGRect, text: String)] = []      // ihre Zeilen
    var treffer: [Verzeichnis.Fund] = []
    var trefferAuf: [Int: [Int]] = [:]      // Treffernummern je Seite (`Blatt.id`)
    var trefferNr = 0
    var markenLagen: [Int: MarkierungsAnsicht] = [:]
    var markenDa = false                    // nach dem ersten Zeigen bewegt sich, was dazukommt
    private(set) lazy var notizen = Randnotizen(self)
    var markiert = 0...0                    // Seiten, für die Markierungen stehen
    private(set) lazy var zeichner = Zeichner(self)
    private var gebaut: [Blatt] = []        // wozu die Seitenansichten gehören
    var folge: (Verzeichnis.Verweis) -> Void = { _ in }
    var formEingabe: (nr: Int, text: NSTextView, rolle: NSScrollView, vorher: String)?
    var formBild: [Int: String] = [:]       // was Blatt je Seite zuletzt an Formularwerten gezeichnet hat

    private(set) var eingabe: NSTextView?
    private var eingabeStil = Stil()
    private var eingabeMathe = Mathewahl.auto
    var kontextMenue: NSMenu?
    private var eingabeSpeicher: NSTextStorage?     // das Textfeld selbst hält seinen Speicher nicht fest
    private var tippVorher: [Kasten] = []
    private var tippNeu = false
    let tippUndo = UndoManager()

    private enum Zug {
        case nichts
        case bewegen(original: Kasten, vorher: [Kasten], doppelt: Bool)
        case griff(Griff, original: Kasten, vorher: [Kasten])
        case leer(seite: Int, legtAn: Bool)     // Klick legt ein Feld an, Ziehen wählt Text
        case text(seite: Int)
        case marke(UUID, seite: Int, doppelt: Bool)         // Klick wählt sie, Ziehen wählt Text
        case notiz(UUID)
        case verweis(Verzeichnis.Verweis, seite: Int)       // Klick folgt ihm, Ziehen wählt Text
        case formular(Int)
        case strich(UUID, vorher: [Kasten])
    }
    private var zug = Zug.nichts
    var start = CGPoint.zero
    private var bewegt = false
    private var letzterKlick: UUID?
    private var zeiger = CGPoint.zero       // letzte Mausstelle beim Ziehen, in Fensterkoordinaten
    private var takt: Timer?                // rollt am Rand weiter, nur während ein Feld gezogen wird
    private var letzterTakt: TimeInterval = 0
    var testbetrieb = false
    var nurLesen = false                    // die rechte Hälfte beim Teilen

    init(_ m: Modell) {
        self.m = m
        super.init(frame: CGRect(origin: .zero, size: m.seiten.flaechenGroesse))
        wantsLayer = true
        appearance = NSAppearance(named: .aqua)      // alles auf dem Papier ist hell
        addSubview(papier)
        baueSeiten()
        addSubview(auswahl)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        m.nachher = { [weak self] in self?.aktualisiere() }
        m.neueSeiten = { [weak self] in self?.seitenNeu() }
        aktualisiere()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { testbetrieb }

    /// Alles gehört der Fläche selbst, nur das Eingabefeld bekommt seine eigenen Klicks.
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard let treffer = super.hitTest(p) else { return nil }
        if let e = eingabe, treffer.isDescendant(of: e) { return treffer }
        if let e = formEingabe, treffer.isDescendant(of: e.rolle) { return treffer }
        if let e = notizen.ansicht(notizen.schreibt), treffer.isDescendant(of: e) { return treffer }
        return self
    }

    /// Die Seiten liegen anders nebeneinander: Jede gleitet an ihren neuen Platz.
    func ordneNeu(_ tun: () -> Void) {
        let clip = enclosingScrollView!.contentView
        let vorher = seitenAnsichten.map { clip.convert($0.frame, from: self) }
        let sicht = clip.bounds
        baueSeiten(); aktualisiere(); tun()
        guard !bewegungRuhig else { return }
        let jetzt = clip.bounds
        for (i, v) in seitenAnsichten.enumerated() where i < vorher.count {
            // Beides relativ zum Ausschnitt, die Fläche selbst springt.
            let a = vorher[i].offsetBy(dx: -sicht.minX, dy: -sicht.minY), b = clip.convert(v.frame, from: self).offsetBy(dx: -jetzt.minX, dy: -jetzt.minY)
            guard a.intersects(CGRect(origin: .zero, size: sicht.size)) || b.intersects(CGRect(origin: .zero, size: jetzt.size)) else { continue }
            if v.superview == nil { papier.addSubview(v, positioned: .below, relativeTo: nil) }
            for (weg, d) in [("position.x", a.minX * jetzt.width.verhaeltnis(sicht.width) - b.minX), ("position.y", a.minY * jetzt.width.verhaeltnis(sicht.width) - b.minY)] {
                let f = CASpringAnimation(perceptualDuration: 0.5, bounce: 0.12)
                f.keyPath = weg; f.isAdditive = true; f.fromValue = min(1600, max(-1600, d)); f.toValue = 0; f.duration = f.settlingDuration
                v.layer?.add(f, forKey: weg)
            }
        }
    }

    func baueSeiten() {
        let davor = seitenAnsichten
        davor.forEach { $0.removeFromSuperview() }
        seitenAnsichten = []                // die neue Größe ruft schon `haengeSeiten`, das hängte die alten wieder ein
        setFrameSize(m.seiten.flaechenGroesse)
        papier.frame = bounds
        // Dieselbe Seite in derselben Lage behält ihr Bild, bis das neue da ist.
        let alt = Dictionary(zip(gebaut, davor).map { ($0.id, ($0, $1)) }, uniquingKeysWith: { a, _ in a })
        seitenAnsichten = m.blaetter.enumerated().map { i, b in
            let v = SeitenAnsicht(m.seiten, i)
            if let (davor, bild) = alt[b.id], davor == b { v.erbe(bild) }
            return v
        }
        gebaut = m.blaetter
        zeichner.neueAnsichten()
        haengeSeiten()
    }

    /// Bei jeder Bewegung läuft AppKit durch alle Ansichten im Fenster. Darum hängen nur die Seiten um den Ausschnitt darin
    /// und die, die noch ein Bild haben: Das neu zu übergeben kostet mehr, als sie hängen zu lassen.
    func haengeSeiten() {
        guard enclosingScrollView != nil, !visibleRect.isEmpty else { return }
        let da = m.seiten.sichtbar(visibleRect), nah = (da.lowerBound - 4)...(da.upperBound + 4)
        var vor: NSView?                    // Seite 1 liegt zuoberst, jede weitere unter der vorigen
        for (i, v) in seitenAnsichten.enumerated() {
            guard nah.contains(i) || v.bytes > 0 else { if v.superview != nil { v.removeFromSuperview() }; continue }
            if v.superview == nil { papier.addSubview(v, positioned: vor == nil ? .above : .below, relativeTo: vor) }
            vor = v
        }
    }

    func zeichneNeu(_ seiten: [Int]) {
        for i in seiten {
            m.seiten.verwerfeBild(i)
            seitenAnsichten[i].veralte()
        }
        m.drehstand += 1
        zeichner.gleiche()
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); zeichner.gleiche() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); zeichner.gleiche() }

    /// Ein Bildschirmpunkt in Flächeneinheiten.
    private var punkt: CGFloat { 1 / (enclosingScrollView?.magnification ?? 1) }

    // MARK: Abgleich mit dem Modell

    func aktualisiere() {
        if m.wahl != nil { loescheTextwahl() }
        gleicheFormular()
        var rest = felder
        for k in m.kaesten where k.marke == nil {
            let v = rest.removeValue(forKey: k.id) ?? {
                let v = KastenAnsicht(k)
                felder[k.id] = v
                addSubview(v, positioned: .below, relativeTo: auswahl)
                return v
            }()
            v.setze(k, sicht: m.sicht(k), abbildung: m.seiten.abbildung(k.seite))
            v.isHidden = m.tippt && k.id == m.wahl
        }
        for (id, v) in rest { v.removeFromSuperview(); felder[id] = nil }

        gleicheMarken()

        if let k = m.gewaehlt, k.marke == nil, m.werkzeug == .auswahl {
            // Beim Schreiben dünne Klammern ohne Griffe: so sieht man, in welchem der beiden Zustände man ist.
            auswahl.setze(wahlRahmen(k), von: k.id, lage: m.lage(k), dreh: k.dreh ?? 0, griffe: m.tippt ? [] : griffe(k), schreibt: m.tippt, punkt: punkt)
        } else {
            auswahl.geh()
        }
        if let e = eingabe, let k = m.gewaehlt {
            if k.stil != eingabeStil || k.mathe != eingabeMathe, let lm = e.layoutManager as? SatzLayout {
                eingabeStil = k.stil; eingabeMathe = k.mathe
                lm.inhalt = k.inhalt
                e.textStorage?.setAttributes(Satz.attribute(k.inhalt), range: NSRange(location: 0, length: (e.string as NSString).length))
                e.typingAttributes = Satz.attribute(k.inhalt)
                lm.setzeNeu()
                e.needsDisplay = true
            }
            let r = m.aufrecht(k)
            e.textContainer?.size = CGSize(width: r.width, height: 1_000_000)
            if let g = k.dreh {
                e.frameRotation = 0
                e.frame = r
                e.frameCenterRotation = CGFloat(g)
            } else if e.frame != r { e.frame = r }
        }
        window?.invalidateCursorRects(for: self)
    }

    // MARK: Treffer

    private func griffe(_ k: Kasten) -> [Griff] {
        switch k.art {
        case .text: Griff.allCases
        case .unterschrift: [.ol, .or, .ul, .ur]
        case .haken, .strich, .marke: []
        }
    }

    /// Der sichtbare Rahmen: etwas größer als der Inhalt und nie so klein, dass sich die Griffe berühren.
    /// Aufrecht gerechnet, `m.lage` dreht ihn auf die Fläche.
    func wahlRahmen(_ k: Kasten) -> CGRect {
        let s = punkt
        var f = m.aufrecht(k).insetBy(dx: -4 * s, dy: -4 * s)
        if f.height < 28 * s { f = f.insetBy(dx: 0, dy: (f.height - 28 * s) / 2) }
        if f.width < 28 * s { f = f.insetBy(dx: (f.width - 28 * s) / 2, dy: 0) }
        return f
    }

    /// Die Trefferflächen sind rund 24 x 25 Punkte groß, die sichtbaren Griffe 9 (Ecke) und 5,5 x 12 (Seite).
    private func griffTreffer(_ p: CGPoint, _ k: Kasten) -> Griff? {
        let g = griffe(k)
        guard !g.isEmpty else { return nil }
        let p = p.applying(m.lage(k).inverted())
        let f = wahlRahmen(k), s = punkt, innen = max(5 * s, min(7 * s, f.height / 4))
        let links = p.x >= f.minX - 16 * s && p.x <= f.minX + 8 * s
        let rechts = p.x >= f.maxX - 8 * s && p.x <= f.maxX + 16 * s
        guard links || rechts else { return nil }
        if p.y >= f.minY - 18 * s && p.y <= f.minY + innen { return links ? .ol : .or }
        if p.y >= f.maxY - innen && p.y <= f.maxY + 18 * s { return links ? .ul : .ur }
        if p.y > f.minY && p.y < f.maxY && g.contains(.links) { return links ? .links : .rechts }
        return nil
    }

    private func trifft(_ p: CGPoint, _ k: Kasten) -> Bool {
        if k.marke != nil { return false }      // siehe marke(bei:), Text darunter bleibt wählbar
        if case .strich(let punkte) = k.art {
            let t = m.seiten.abbildung(k.seite), q = punkte.map { $0.applying(t) }
            return zip(q, q.dropFirst()).contains { abstand(p, $0, $1) <= 8 * punkt }
        }
        return wahlRahmen(k).contains(p.applying(m.lage(k).inverted()))
    }

    private func abstand(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy
        let t = l == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    private func koerper(_ p: CGPoint) -> Kasten? {
        if let k = m.gewaehlt, trifft(p, k) { return k }
        return m.kaesten.last { trifft(p, $0) }
    }

    func imBlatt(_ p: CGPoint, _ seite: Int) -> CGPoint {
        let b = m.seiten.flaeche(seite)
        return CGPoint(x: min(max(p.x, b.minX), b.maxX), y: min(max(p.y, b.minY), b.maxY))
    }

    // MARK: Maus

    override func rightMouseDown(with e: NSEvent) { zeigeMenue(e) }

    /// Rechtsklick, Tippen mit zwei Fingern oder ctrl-Klick: wählt das Feld und öffnet das Menü,
    /// ohne zu ziehen oder zu schreiben. Beim Schreiben behält das Eingabefeld sein eigenes Menü.
    private func zeigeMenue(_ e: NSEvent) {
        m.seitenWahl = nil
        guard m.werkzeug == .auswahl, takt == nil, !nurLesen else { return }
        let p = convert(e.locationInWindow, from: nil)
        zug = .nichts; letzterKlick = nil
        beendeTippen()
        window?.makeFirstResponder(self)
        let menue: NSMenu
        if let k = koerper(p) {
            m.wahl = k.id
            menue = Menue.feld(self, m)
        } else if textwahl != nil, textStellen.contains(where: { $0.rahmen.contains(p) }) {
            menue = Menue.marke(self, m)
        } else if textwahl == nil, let id = marke(bei: p)?.id ?? notizen.id(bei: p) {
            m.wahl = id
            menue = Menue.marke(self, m)
        } else if let seite = m.seiten.seite(bei: p) {
            m.wahl = nil
            menue = Menue.papier(self, m, seite: seite, bei: p)
        } else {
            return
        }
        kontextMenue = menue
        // Im Testbetrieb wird das Menü nur gebaut: offen würde es Maus und Tastatur des Nutzers fangen.
        if !testbetrieb { NSMenu.popUpContextMenu(menue, with: e, for: self) }
    }

    override func mouseDown(with e: NSEvent) {
        m.seitenWahl = nil
        if e.modifierFlags.contains(.control) { zeigeMenue(e); return }
        let p = convert(e.locationInWindow, from: nil)
        start = p; bewegt = false; zug = .nichts
        stoppeTakt()
        let hatteText = textwahl != nil
        loescheTextwahl()
        let schriebNotiz = notizen.schreibt != nil
        notizen.beende()
        if eingabe != nil || formEingabe != nil {
            beendeTippen()
            if koerper(p) == nil, m.gewaehlt.map({ griffTreffer(p, $0) == nil }) ?? true, m.werkzeug != .auswahl || formfeld(bei: p) == nil {
                m.wahl = nil
                // Der Klick beendet nur. Gezogen wählt er trotzdem Text.
                if m.werkzeug == .auswahl, let seite = m.seiten.seite(bei: p) { zug = .leer(seite: seite, legtAn: false) }
                return
            }
        }
        window?.makeFirstResponder(self)
        if nurLesen {
            guard let seite = m.seiten.seite(bei: p) else { return }
            zug = verweis(bei: p).map { .verweis($0, seite: seite) } ?? .leer(seite: seite, legtAn: false)
            return
        }
        switch m.werkzeug {
        case .stift:
            guard let seite = m.seiten.seite(bei: p) else { return }
            let vorher = m.kaesten
            var k = Kasten(seite: seite, art: .strich([]), stil: m.vorgabe)
            let q = p.applying(m.seiten.abbildung(seite).inverted())
            k.art = .strich([q]); k.rahmen = CGRect(origin: q, size: .zero)
            m.wahl = nil
            m.kaesten.append(k)
            zug = .strich(k.id, vorher: vorher)
        case .haken:
            guard let seite = m.seiten.seite(bei: p) else { return }
            m.hake(seite: seite, bei: p)
        case .auswahl:
            if let k = m.gewaehlt, let g = griffTreffer(p, k) {
                zug = .griff(g, original: k, vorher: m.kaesten)
            } else if let k = koerper(p) {
                m.wahl = k.id
                zug = .bewegen(original: k, vorher: m.kaesten, doppelt: e.clickCount >= 2 && letzterKlick == k.id)
            } else if let id = notizen.id(bei: p) {
                m.wahl = id
                zug = .notiz(id)
            } else if let n = formfeld(bei: p) {
                m.wahl = nil
                zug = .formular(n)
            } else if let v = verweis(bei: p), let seite = m.seiten.seite(bei: p) {
                m.wahl = nil
                zug = .verweis(v, seite: seite)
            } else if let k = marke(bei: p) {
                m.wahl = k.id       // schon beim Drücken
                zug = .marke(k.id, seite: k.seite, doppelt: e.clickCount >= 2)
            } else {
                // Der erste Klick hebt nur die Auswahl auf, erst der nächste legt ein Feld an.
                let frei = m.wahl == nil && !hatteText && !schriebNotiz
                m.wahl = nil
                if let seite = m.seiten.seite(bei: p) { zug = .leer(seite: seite, legtAn: frei) }
            }
        }
    }

    override func mouseDragged(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let dx = p.x - start.x, dy = p.y - start.y
        if case .strich = zug {} else if !bewegt && hypot(dx, dy) < 3 * punkt { return }
        if !bewegt, case .bewegen = zug, !testbetrieb { NSCursor.closedHand.set() }
        bewegt = true
        switch zug {
        case .nichts, .formular, .notiz:
            return
        case .leer(let seite, _), .verweis(_, let seite), .marke(_, let seite, _):
            guard hypot(dx, dy) > 4 * punkt else { return }
            m.wahl = nil
            zug = .text(seite: seite)
            waehleText(von: seite, bis: p)
        case .text(let seite):
            waehleText(von: seite, bis: p)
        case .bewegen(let o, _, _):
            zeiger = e.locationInWindow
            if takt == nil { starteTakt(o.id) }
            ziehe()
            return                              // das Rollen übernimmt der Takt
        case .griff(let g, let o, _):
            if let i = m.index(o.id) { m.kaesten[i] = gezogen(o, g, dx: dx, dy: dy) }
        case .strich(let id, _):
            guard let i = m.index(id), case .strich(var punkte) = m.kaesten[i].art else { return }
            let zurueck = m.seiten.abbildung(m.kaesten[i].seite).inverted()
            let q = imBlatt(p, m.kaesten[i].seite).applying(zurueck)
            if e.modifierFlags.contains(.shift) { punkte = [punkte[0], q] } else { punkte.append(q) }
            var k = m.kaesten[i]
            k.art = .strich(punkte)
            let xs = punkte.map(\.x), ys = punkte.map(\.y)
            k.rahmen = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            m.kaesten[i] = k
        }
        autoscroll(with: e)
    }

    // MARK: Ziehen über Seiten

    /// Der sichtbare Ausschnitt in Flächenkoordinaten, mit dem Rand neben den Seiten.
    private var ausschnitt: CGRect {
        guard let c = enclosingScrollView?.contentView else { return visibleRect }
        return convert(c.bounds, from: c)
    }

    /// Das Feld folgt dem Zeiger, frei über Seiten und Lücken. Der Griffpunkt bleibt im Sichtbaren.
    private func ziehe() {
        guard case .bewegen(let o, _, _) = zug, let i = m.index(o.id) else { return }
        let p = convert(zeiger, from: nil), v = ausschnitt
        let q = CGPoint(x: min(max(p.x, v.minX), v.maxX), y: min(max(p.y, v.minY), v.maxY))
        let neu = m.versetzt(o, dx: q.x - start.x, dy: q.y - start.y)
        if neu != m.kaesten[i] { m.kaesten[i] = neu }    // ruhiger Zeiger: nichts neu zeichnen
    }

    private func starteTakt(_ id: UUID) {
        if let v = felder[id] { addSubview(v, positioned: .below, relativeTo: auswahl) }   // über alle anderen Felder
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        takt = t
        letzterTakt = ProcessInfo.processInfo.systemUptime
    }

    private func stoppeTakt() {
        takt?.invalidate()
        takt = nil
    }

    /// Nah am Rand (36 Punkte) oder darüber hinaus wird gerollt, je näher desto schneller,
    /// auch wenn der Zeiger still steht.
    private func tick() {
        let v = ausschnitt, p = convert(zeiger, from: nil), s = punkt, zone = 36 * s
        let jetzt = ProcessInfo.processInfo.systemUptime
        let bilder = min(jetzt - letzterTakt, 0.1) * 60      // nach Zeit, auch wenn das Zeichnen nachhinkt
        letzterTakt = jetzt
        func tempo(_ tiefe: CGFloat) -> CGFloat {
            guard tiefe > 0 else { return 0 }
            let a = min(1, tiefe / zone)
            return (2 + 22 * a * a) * s * bilder
        }
        let x = tempo(p.x - (v.maxX - zone)) - tempo(v.minX + zone - p.x)
        let y = tempo(p.y - (v.maxY - zone)) - tempo(v.minY + zone - p.y)
        if x != 0 || y != 0 { rolle(x, y) }
        ziehe()
    }

    /// Die Felder wieder in der Reihenfolge des Modells stapeln.
    private func stapleFelder() {
        for k in m.kaesten { if let v = felder[k.id] { addSubview(v, positioned: .below, relativeTo: auswahl) } }
    }

    /// Seitengriffe ändern die Breite, der Text bricht neu um. Eckgriffe ändern die Schriftgröße,
    /// die gegenüberliegende Ecke bleibt stehen.
    private func gezogen(_ o: Kasten, _ g: Griff, dx: CGFloat, dy: CGFloat) -> Kasten {
        let t = m.lage(o), zurueck = t.inverted()
        let r = m.sicht(o).applying(zurueck), blatt = m.seiten.flaeche(o.seite).applying(zurueck)
        let (dx, dy) = (dx * zurueck.a + dy * zurueck.c, dx * zurueck.b + dy * zurueck.d)
        var k = o
        if g.seitlich {
            var x = r.minX, b = r.width
            if g == .rechts {
                b = max(24, min(r.width + dx, blatt.maxX - r.minX))
            } else {
                x = min(r.maxX - 24, max(blatt.minX, r.minX + dx))
                b = r.maxX - x
            }
            k.festeBreite = true
            m.setze(&k, sicht: CGRect(x: x, y: r.minY, width: b, height: r.height).applying(t))
            m.passeAn(&k)
            return k
        }
        let links = g == .ol || g == .ul, oben = g == .ol || g == .or
        let anker = CGPoint(x: links ? r.maxX : r.minX, y: oben ? r.maxY : r.minY)
        let ecke = g.punkt(r)
        let v = CGPoint(x: ecke.x - anker.x, y: ecke.y - anker.y)
        let w = CGPoint(x: v.x + dx, y: v.y + dy)
        let faktor = (w.x * v.x + w.y * v.y) / (v.x * v.x + v.y * v.y)
        if o.istUnterschrift {      // Bild: im Ganzen größer oder kleiner, nie über das Blatt
            let platzX = links ? anker.x - blatt.minX : blatt.maxX - anker.x
            let platzY = oben ? anker.y - blatt.minY : blatt.maxY - anker.y
            let f = max(min(faktor, platzX / r.width, platzY / r.height), min(1, 24 / r.width))
            let b = r.width * f, h = r.height * f
            m.setze(&k, sicht: CGRect(x: links ? anker.x - b : anker.x, y: oben ? anker.y - h : anker.y, width: b, height: h).applying(t))
            return k
        }
        k.stil.groesse = min(96, max(6, (o.stil.groesse * faktor * 2).rounded() / 2))
        if k.stil.groesse == o.stil.groesse { return o }
        let f = k.stil.groesse / o.stil.groesse
        var neu = CGRect(x: 0, y: 0, width: r.width * f + 0.05, height: r.height * f)
        neu.origin = CGPoint(x: links ? anker.x - neu.width : anker.x, y: oben ? anker.y - neu.height : anker.y)
        m.setze(&k, sicht: neu.applying(t))
        m.passeAn(&k)
        neu.size = m.aufrecht(k).size
        neu.origin = CGPoint(x: links ? anker.x - neu.width : anker.x, y: oben ? anker.y - neu.height : anker.y)
        m.hebe(&neu, auf: blatt)
        m.setze(&k, sicht: neu.applying(t))
        return k
    }

    override func mouseUp(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        defer { zug = .nichts }
        switch zug {
        case .nichts:
            letzterKlick = nil
        case .bewegen(let o, let vorher, let doppelt):
            if bewegt {
                stoppeTakt()
                if let i = m.index(o.id) { m.kaesten[i] = m.abgelegt(m.kaesten[i]) }
                stapleFelder()
                m.merke(vorher, T("Verschieben", "Move"))
                letzterKlick = nil
            } else {
                letzterKlick = o.id
                guard doppelt else { return }
                if o.art == .text { beginneTippen(vorher: m.kaesten, neu: false, bei: p) }
            }
        case .griff(let g, let o, let vorher):
            letzterKlick = nil
            m.merke(vorher, T("Größe", "Resize"))
            if !g.seitlich, bewegt, let k = m.gewaehlt, k.id == o.id, k.art == .text { m.vorgabe.groesse = k.stil.groesse }
        case .leer(let seite, let legtAn):
            guard !bewegt, legtAn else { return }
            neuesFeld(seite: seite, bei: p)
        case .text:
            m.textGewaehlt = textwahl != nil && !nurLesen
        case .marke(let id, _, let doppelt):
            letzterKlick = nil
            if doppelt, !bewegt { notizen.beginne(id) }
        case .notiz(let id):
            letzterKlick = nil
            if !bewegt { notizen.beginne(id) }
        case .verweis(let v, _):
            letzterKlick = nil
            if !bewegt { folge(v) }
        case .formular(let n):
            letzterKlick = nil
            if !bewegt { bedieneFormfeld(n, bei: p) }
        case .strich(let id, let vorher):
            if !bewegt, let i = m.index(id) { m.kaesten.remove(at: i) }
            m.merke(vorher, T("Strich", "Stroke"))
        }
    }

    /// Legt ein Textfeld an der Stelle an und beginnt sofort zu schreiben.
    func neuesFeld(seite: Int, bei p: CGPoint) {
        let vorher = m.kaesten
        let zeile = Satz.mass(Kasten(seite: seite, art: .text, stil: m.vorgabe).inhalt, breite: 100).height
        let b = m.seiten.flaeche(seite)
        let k = m.eingerastet(seite: seite, bei: p, zeile: zeile) ?? m.neu(.text, seite: seite, bei: CGPoint(x: min(p.x, b.maxX - 68), y: min(max(p.y - zeile / 2, b.minY), b.maxY - zeile)), stil: m.vorgabe)
        m.kaesten.append(k)
        m.wahl = k.id
        letzterKlick = nil
        beginneTippen(vorher: vorher, neu: true, bei: nil)
    }

    // MARK: Unterschrift

    /// Legt die Unterschrift gewählt in die Mitte dessen, was von der Seite zu sehen ist.
    func setzeUnterschrift(_ daten: Data) {
        let farbe = m.vorgabe.farbe
        guard let bild = Tinte.bild(daten, farbe) else { return }
        waehle(.auswahl)
        let v = ausschnitt
        func sichtbar(_ i: Int) -> CGFloat { let r = m.seiten.flaeche(i).intersection(v); return r.isNull ? 0 : r.width * r.height }
        let seite = (0..<m.seiten.zahl).max { sichtbar($0) < sichtbar($1) } ?? m.seite
        let blatt = m.seiten.flaeche(seite), da = blatt.intersection(v)
        let mitte = da.isNull ? CGPoint(x: blatt.midX, y: blatt.midY) : CGPoint(x: da.midX, y: da.midY)
        let seitenmass = CGFloat(bild.width) / CGFloat(bild.height)
        var b = min(180, blatt.width * 0.4), h = b / seitenmass
        if h > 80 { h = 80; b = h * seitenmass }
        var k = Kasten(seite: seite, art: .unterschrift(daten), stil: m.vorgabe)
        m.setze(&k, sicht: CGRect(x: mitte.x - b / 2, y: mitte.y - h / 2, width: b, height: h))
        k = m.abgelegt(k)
        m.aendere(T("Unterschrift", "Signature")) { m.kaesten.append(k); m.wahl = k.id }
    }

    func waehleUnterschrift() {
        beendeTippen()
        guard let fenster = window, fenster.attachedSheet == nil else { return }
        Unterschriftfenster.zeige(an: fenster) { [weak self] in self?.setzeUnterschrift($0) }
    }

    // MARK: Zwischenablage

    var zwischenablage: NSPasteboard { testbetrieb ? NSPasteboard(name: .init("local.blatt.test")) : .general }

    @objc func copy(_ sender: Any?) {
        guard let text = textwahlText else { m.kopiere(zwischenablage); return }
        zwischenablage.clearContents()
        zwischenablage.setString(text, forType: .string)
    }
    @objc func cut(_ sender: Any?) { if !nurLesen { m.schneideAus(zwischenablage) } }
    @objc func paste(_ sender: Any?) { if !nurLesen { m.fuegeEin(zwischenablage, seite: m.seite, bei: nil) } }

    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(copy(_:)): m.wahl != nil || textwahl != nil
        case #selector(cut(_:)): m.wahl != nil && m.gewaehlt?.marke == nil
        case #selector(paste(_:)): !nurLesen && m.kannEinfuegen(zwischenablage)
        default: true
        }
    }

    /// Verweis und Code unter dem Zeiger, für Vorschau und Kopierknopf.
    var zeigerBei: (CGPoint?) -> Void = { _ in }
    override func mouseExited(with e: NSEvent) { zeigerBei(nil) }

    override func mouseMoved(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        zeigerBei(m.werkzeug == .auswahl ? p : nil)
        if eingabe?.frame.contains(p) == true || formEingabe?.rolle.frame.contains(p) == true { NSCursor.iBeam.set(); return }
        guard m.werkzeug == .auswahl else { NSCursor.crosshair.set(); return }
        if let k = m.gewaehlt, let g = griffTreffer(p, k) {
            let ecke: NSCursor.FrameResizePosition = switch g {
            case .links: .left
            case .rechts: .right
            case .ol: .topLeft
            case .or: .topRight
            case .ul: .bottomLeft
            case .ur: .bottomRight
            }
            NSCursor.frameResize(position: k.dreh == nil ? ecke : gedreht(g, k), directions: .all).set()
        } else if koerper(p) != nil {
            NSCursor.openHand.set()
        } else if notizen.id(bei: p) != nil {
            (notizen.schreibt == nil ? NSCursor.pointingHand : .iBeam).set()
        } else if let n = formfeld(bei: p) {
            (m.formular[n].type == "text" ? NSCursor.iBeam : .pointingHand).set()
        } else if verweis(bei: p) != nil || marke(bei: p) != nil {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    /// Wo ein Griff eines gedrehten Feldes auf dem Schirm sitzt.
    private func gedreht(_ g: Griff, _ k: Kasten) -> NSCursor.FrameResizePosition {
        let f = wahlRahmen(k), t = m.lage(k)
        let q = g.punkt(f).applying(t), c = CGPoint(x: f.midX, y: f.midY).applying(t)
        let x = abs(q.x - c.x) < 0.5 ? 0 : q.x > c.x ? 1 : -1, y = abs(q.y - c.y) < 0.5 ? 0 : q.y > c.y ? 1 : -1
        return switch (x, y) {
        case (-1, 0): .left
        case (1, 0): .right
        case (0, -1): .top
        case (0, 1): .bottom
        case (-1, -1): .topLeft
        case (1, -1): .topRight
        case (-1, 1): .bottomLeft
        default: .bottomRight
        }
    }

    // MARK: Schreiben

    private func beginneTippen(vorher: [Kasten], neu: Bool, bei p: CGPoint?) {
        guard eingabe == nil, let k = m.gewaehlt, k.art == .text else { return }
        tippVorher = vorher; tippNeu = neu; eingabeStil = k.stil; eingabeMathe = k.mathe
        let r = m.aufrecht(k)
        let (speicher, lm, c) = Satz.kette(k.inhalt, breite: r.width)
        c.widthTracksTextView = false
        let t = NSTextView(frame: r, textContainer: c)
        t.textContainerInset = .zero
        t.isRichText = false; t.drawsBackground = false; t.allowsUndo = true
        t.isHorizontallyResizable = false; t.isVerticallyResizable = false
        t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false
        t.isAutomaticTextReplacementEnabled = false; t.isContinuousSpellCheckingEnabled = false
        t.typingAttributes = Satz.attribute(k.inhalt)
        t.insertionPointColor = .black
        t.clipsToBounds = false
        t.wantsLayer = true; t.layerUsesCoreImageFilters = true; Nacht.stelle(t)
        t.delegate = self
        tippUndo.removeAllActions()
        eingabe = t
        eingabeSpeicher = speicher
        if let g = k.dreh { t.frameCenterRotation = CGFloat(g) }
        addSubview(t)
        m.tippt = true
        aktualisiere()
        window?.makeFirstResponder(t)
        let stelle = p.map { p in let q = p.applying(m.lage(k).inverted()); return t.characterIndexForInsertion(at: CGPoint(x: q.x - r.minX, y: q.y - r.minY)) } ?? (t.string as NSString).length
        t.setSelectedRange(NSRange(location: stelle, length: 0))
        lm.auswahl = t.selectedRange()
        m.schreibmarke = lm.auswahl
        if lm.setzeNeu(nurBeiWechsel: true) { passeGewaehltesAn() }
    }

    private func passeGewaehltesAn() {
        guard let i = m.index(m.wahl) else { return }
        var k = m.kaesten[i]
        m.passeAn(&k)
        m.kaesten[i] = k
        eingabe?.needsDisplay = true
    }

    /// Die Schreibmarke ist gewandert: die Formel darunter zeigt ihren Quelltext, die anderen sind gesetzt.
    func textViewDidChangeSelection(_ n: Notification) {
        guard let t = eingabe, let lm = t.layoutManager as? SatzLayout, lm.auswahl != nil, t.textStorage?.editedMask.isEmpty == true else { return }
        let neu = t.selectedRange()
        guard lm.auswahl != neu else { return }
        lm.auswahl = neu
        m.schreibmarke = neu
        if lm.setzeNeu(nurBeiWechsel: true) { passeGewaehltesAn() }
    }

    func beendeTippen() {
        beendeFormTippen()
        notizen.beende()
        guard eingabe != nil else { return }
        let t = eingabe!
        eingabe = nil
        t.delegate = nil
        let hatteFokus = window?.firstResponder === t
        t.removeFromSuperview()
        eingabeSpeicher = nil
        if hatteFokus { window?.makeFirstResponder(self) }
        tippUndo.removeAllActions()
        m.tippt = false
        m.schreibmarke = nil
        // Mit Formeln gilt ab jetzt wieder das gesetzte Maß, nicht das des Quelltexts unter der Marke.
        if let i = m.index(m.wahl), !Satz.formeln(m.kaesten[i].inhalt).isEmpty { passeGewaehltesAn() }
        if let i = m.index(m.wahl) {
            if m.kaesten[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                m.kaesten.remove(at: i)
                m.wahl = nil
            } else {
                m.merkeVorgabe(m.kaesten[i].stil)
            }
        }
        m.merke(tippVorher, tippNeu ? T("Neues Feld", "New Field") : "Text")
        aktualisiere()
    }

    func textDidChange(_ n: Notification) {
        if formEingabe != nil { formGetippt(); return }
        guard let t = eingabe, let i = m.index(m.wahl) else { return }
        var k = m.kaesten[i]
        k.text = t.string
        m.schreibmarke = t.selectedRange()
        (t.layoutManager as? SatzLayout)?.auswahl = m.schreibmarke
        m.passeAn(&k)
        m.kaesten[i] = k
    }

    func textView(_ t: NSTextView, doCommandBy s: Selector) -> Bool {
        if formEingabe != nil { return formBefehl(s) }
        guard s == #selector(NSResponder.cancelOperation(_:)) else { return false }
        beendeTippen()
        return true
    }

    func undoManager(for view: NSTextView) -> UndoManager? { tippUndo }

    // MARK: Tasten und Befehle

    override func keyDown(with e: NSEvent) { if !taste(e) { super.keyDown(with: e) } }

    func taste(_ e: NSEvent) -> Bool {
        guard !schreibt, e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let weit: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
        let pfeile: [UInt16: (CGFloat, CGFloat)] = [123: (-1, 0), 124: (1, 0), 125: (0, 1), 126: (0, -1)]
        if let (x, y) = pfeile[e.keyCode] {
            if m.wahl != nil, m.gewaehlt?.marke == nil { m.verschiebe(dx: x * weit, dy: y * weit) } else { rolle(x * 40, y * 40) }
            return true
        }
        if nurLesen, e.keyCode != 53 { return false }       // geht weiter an die linke Hälfte
        switch (e.keyCode, e.charactersIgnoringModifiers?.lowercased()) {
        case (53, _): if m.seitenWahl != nil { m.seitenWahl = nil } else { abbrechen() }
        case (51, _), (117, _): if let i = m.seitenWahl, m.wahl == nil { loescheSeite(i) } else { m.loesche() }
        case (_, "1"), (_, "2"), (_, "3"), (_, "4"): return markiere(nil, Markenfarbe.allCases[Int(e.charactersIgnoringModifiers!)! - 1])
        case (_, "5"): return markiere(.underline)
        case (_, "6"): return markiere(.strike)
        case (_, "n"): schreibeNotiz()
        case (_, "s"): waehle(.stift)
        case (_, "h"): waehle(.haken)
        case (_, "u"): waehleUnterschrift()
        default: return false
        }
        return true
    }

    private func rolle(_ x: CGFloat, _ y: CGFloat) {
        guard let s = enclosingScrollView else { return }
        let c = s.contentView
        var r = c.bounds
        r.origin.x += x; r.origin.y += y
        c.scroll(to: c.constrainBoundsRect(r).origin)
        s.reflectScrolledClipView(c)
    }

    func abbrechen() {
        if schreibt { beendeTippen() }
        else if m.werkzeug != .auswahl { m.werkzeug = .auswahl }
        else if textwahl != nil { loescheTextwahl() }
        else if m.sucheOffen { schliesseSuche() }
        else { m.wahl = nil }
    }

    // MARK: Seiten

    func dreheSeite(_ i: Int, um grad: Int) {
        guard !rolltMit else { return }
        beendeTippen()
        m.dreheSeite(i, um: grad)
    }

    func loescheSeite(_ i: Int) {
        guard !rolltMit else { return }
        beendeTippen()
        m.loescheSeite(i)
    }

    func verschiebeSeite(_ i: Int, vor: Int) {
        guard !rolltMit else { return }
        beendeTippen()
        m.verschiebeSeite(i, vor: vor)
    }

    func waehle(_ w: Werkzeug) {
        m.seitenWahl = nil
        beendeTippen()
        loescheTextwahl()
        if w != .auswahl { m.wahl = nil }
        m.werkzeug = w
        window?.makeFirstResponder(self)
        if !testbetrieb { (w == .auswahl ? NSCursor.arrow : NSCursor.crosshair).set() }
    }

    func widerrufe(vor: Bool) {
        if let feld = window?.firstResponder as? NSTextView, feld.isFieldEditor {       // Suchfeld
            if vor { feld.undoManager?.redo() } else { feld.undoManager?.undo() }
        } else if schreibt {
            if vor { tippUndo.redo() } else { tippUndo.undo() }
        } else if vor {
            if m.undo.canRedo { m.undo.redo() }
        } else if m.undo.canUndo {
            m.undo.undo()
        }
    }

    var schreibt: Bool { eingabe != nil || formEingabe != nil || notizen.schreibt != nil }
    var rolltMit: Bool { takt != nil }
}

private extension CGFloat { func verhaeltnis(_ davor: CGFloat) -> CGFloat { davor > 0 ? self / davor : 1 } }
