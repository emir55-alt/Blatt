// Was Menüleiste, Knöpfe und Tasten gemeinsam tun.
import SwiftUI
import AppKit
import PDFKit

/// Was die Oberfläche je Dokument zeigt. Nichts davon steht in der Datei.
@Observable final class Stand {
    enum Leiste { case ruhe, fuellen, ansicht }
    var leiste = Leiste.ruhe
    var treffer = true              // die Trefferliste ist offen
    var doppelt = false
    var raster = false
    var zweite: Steuerung?          // geteilt: dieselbe Datei noch einmal
    var blaettert: Int?             // Seite unter dem Daumen
    var daumenY: CGFloat = 0
    var verlauf = (0, 0)
    var frei: CGFloat = 0           // schwarzer Rand links vom Papier
    var verweis: Zeig?
    var code: Zeig?
    var zeigtMarken = false         // linke Spalte: Notizen statt Inhalt
    var gewechselt = 0              // Nachtpapier: Bilder neu holen
}

/// Etwas auf dem Papier, zu dem die Oberfläche etwas zeigt. `rahmen` im Fenster, von oben links.
struct Zeig: Equatable {
    let id: String, rahmen: CGRect, text: String
    var seite = "", bild: CGImage? = nil
}

final class Steuerung {
    let m: Modell
    let stand = Stand()
    var erste: Stelle?          // wo es beim Öffnen weitergeht
    private var liegt = false
    var waechter: Waechter?
    private(set) lazy var rettung = Rettung(m)
    var verpasst = false        // außen geändert, während hier Ungesichertes steht
    var vorDoppelt: Stelle?     // wo eine Seite allein lag, bevor zwei nebeneinander kamen
    /// Die Datei, die der Nutzer geöffnet hat: bei einem Bild das Bild, nicht das PDF dahinter.
    var quelle: URL { m.bild ?? m.url }
    var kennung: ObjectIdentifier { ObjectIdentifier(self) }
    weak var daumen: Daumenkino?
    private lazy var gleiter = Feder(rolle) { [weak self] y in
        guard let self else { return }
        self.rolleZu(CGPoint(x: self.rolle.contentView.bounds.minX, y: y))
    }
    /// So viel vom Fenster liegt oben unter den Titeln.
    static let kopf: CGFloat = 64
    private var kopf: CGFloat { Self.kopf / rolle.magnification }
    let flaeche: Blattflaeche
    let rolle: NSScrollView
    weak var fenster: NSWindow?
    var druckDok: AnyObject?        // lebt, solange der Druckdialog offen ist
    private var beobachter: [NSObjectProtocol] = []
    deinit { beobachter.forEach(NotificationCenter.default.removeObserver) }

    static let stufen: [CGFloat] = [0.5, 0.75, 1, 1.25, 1.5, 2, 2.5, 3, 4]
    static let groessen: [CGFloat] = [6, 7, 8, 9, 10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 32, 36, 48, 64, 72, 96]

    init(_ m: Modell) {
        self.m = m
        flaeche = Blattflaeche(m)
        rolle = Rollflaeche.baue(flaeche)
        rolle.contentView.postsBoundsChangedNotifications = true
        let z = NotificationCenter.default
        beobachter = [
            z.addObserver(forName: NSView.boundsDidChangeNotification, object: rolle.contentView, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.gerollt() }
            },
            z.addObserver(forName: NSView.frameDidChangeNotification, object: rolle.contentView, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.flaeche.gerollt() }
            },
            z.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: rolle, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.gezoomt() }
            },
        ]
        beobachter.append(z.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: rolle, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.gleiter.halt(); self?.rollt = true; self?.gerollt() }
        })
        beobachter.append(z.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: rolle, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.rollt = false }
        })
        (rolle.contentView as? MittelClip)?.breiteNeu = { [weak self] in self?.lege(); self?.neueBreite() }     // unter Last kommt die Breite erst nach dem ersten `lege`
        flaeche.zeigerBei = { [weak self] in self?.zeiger($0) }
        rolle.contentView.postsFrameChangedNotifications = true
        flaeche.folge = { [weak self] in self?.folge($0) }
        let gezeichnet = m.nachher, geordnet = m.neueSeiten
        m.nachher = { [weak self] in gezeichnet(); self?.spiegle(); self?.rettung.geaendert() }
        m.neueSeiten = { [weak self] in
            geordnet()
            self?.rettung.geaendert()
            // Rechts steht die Datei, wie sie gesichert ist. Mit umgelegten Seiten passt das nicht mehr zusammen.
            if let self, self.m.seitenGeaendert { teilungZu() }     // nicht das `m` von oben: Das hielte sich selbst fest
        }
        guard m.bild == nil else { return }     // ein Bild hat keinen Text
        m.liest = true
        Task { [weak self, url = m.url, passwort = m.passwort] in
            let v = await Verzeichnis.lies(url, passwort: passwort)
            guard let self else { return }
            self.m.liest = false
            // Eine inzwischen ersetzte Datei kann andere Seiten haben.
            if let v, v.pages.count == self.m.seiten.gesamt { self.m.verzeichnis = v }
            self.flaeche.sucheNeu()
            self.flaeche.markiere()
            self.flaeche.aktualisiere()       // jetzt ist bekannt, wie breit die Ränder sind
            self.liesScans()
        }
    }

    /// Erkennt den Text gescannter Seiten, von der offenen Seite nach außen. Die Datei bleibt, wie sie ist.
    private func liesScans() {
        guard var rest = m.verzeichnis?.scans, !rest.isEmpty else { return }
        m.scans = rest.count
        Task { [weak self, daten = m.datei, pfad = m.url, passwort = m.passwort] in
            var schub = 1       // die offene Seite sofort, dann in größeren Schüben
            while !rest.isEmpty {
                guard let hier = self.map({ s in s.m.blaetter.indices.contains(s.m.seite) ? s.m.blaetter[s.m.seite].id : 0 }) else { return }
                rest.sort { abs($0 - hier) < abs($1 - hier) }
                let ids = Array(rest.prefix(schub))
                rest.removeFirst(ids.count)
                schub = min(schub * 2, 16)
                let gelesen = await Texterkennung.lies(daten, pfad: pfad, ids, passwort: passwort)
                guard let self else { return }      // der Reiter ist zu
                self.m.scans = rest.count
                guard let (pdf, v) = gelesen, let d = PDFDocument(data: pdf) else { continue }
                self.m.verzeichnis?.ergaenze(v, ids)
                self.m.seiten.setze(schrift: Dictionary(uniqueKeysWithValues: ids.enumerated().compactMap { n, id in d.page(at: n).map { (id, $0) } }))
                self.flaeche.sucheNeu()
                self.flaeche.markiere()
                self.flaeche.aktualisiere()
            }
        }
    }

    /// Fährt SwiftUI die Ansicht größer oder kleiner herein, rundet AppKit die Stelle in jedem Bild neu und sie wandert.
    /// Solange niemand rollt, bleibt sie deshalb an der letzten genauen.
    private var genau = CGPoint.zero, rollt = false, haelt = false
    private func halte() {
        let c = rolle.contentView, b = c.bounds.origin
        let schief = abs(rolle.convert(CGSize(width: 1, height: 1), to: nil).width - 1) > 1e-7
        guard schief, !rollt, abs(b.x - genau.x) < 3, abs(b.y - genau.y) < 3 else { genau = b; return }
        guard b != genau else { return }
        haelt = true
        c.setBoundsOrigin(genau)
        haelt = false
    }

    private func gerollt() {
        guard !haelt else { return }
        halte()
        let r = flaeche.visibleRect
        // Auf dem Weg zu einem Ziel gilt schon das Ziel, sonst zählen Seitenzahl und Gliederung unterwegs hin und her.
        let s = m.seiten.naechste(y: (gleiter.laeuft ? gleiter.ziel : r.minY) + r.height * 0.35)
        if m.seite != s { m.seite = s }
        flaeche.gerollt()
        daumen?.folge(position)
        if stand.verweis != nil || stand.code != nil { zeiger(nil) }
        messe()
    }

    /// Der schwarze Rand links vom Papier, davon hängt die Gliederung ab.
    func messe() {
        let c = rolle.contentView, r = c.convert(CGRect(origin: .zero, size: m.seiten.flaechenGroesse), from: flaeche)
        // Mehr als die Gliederung braucht, zählt nicht: Sonst rechnet die ganze Bühne beim Zoomen in jedem Bild neu.
        let frei = min(Gliederung.breite, max(0, ((r.minX - c.bounds.minX) * rolle.magnification).rounded()))
        if stand.frei != frei { stand.frei = frei }
    }

    // MARK: Blättern

    /// Wo im Stapel das Papier gerade steht: 12.0 heißt, Seite 12 liegt vor einem.
    var position: CGFloat {
        let r = flaeche.visibleRect, y = r.minY + r.height * 0.35, i = m.seiten.naechste(y: y), f = m.seiten.flaeche(i)
        let t = min(1, max(0, (y - f.minY) / (f.height + Seiten.abstand)))
        return min(CGFloat(m.seiten.zahl - 1), max(0, CGFloat(i) + (t - 0.35) * (stand.doppelt ? 2 : 1)))
    }

    func blaettereZu(_ p: CGFloat) {
        gleiter.halt()
        let q = min(CGFloat(m.seiten.zahl - 1), max(0, p)), i = Int((q + 0.35).rounded(.down)), f = m.seiten.flaeche(min(i, m.seiten.zahl - 1))
        let y = f.minY + (q + 0.35 - CGFloat(i)) * (f.height + Seiten.abstand)
        rolleZu(CGPoint(x: rolle.contentView.bounds.minX, y: y - flaeche.visibleRect.height * 0.35))
    }

    /// Von weit her kommt das Papier nur das letzte Stück, aus der richtigen Richtung.
    private func gleite(zu p: CGPoint) {
        let c = rolle.contentView
        var r = c.bounds; r.origin = p
        let ziel = c.constrainBoundsRect(r).origin, ab = c.bounds.minY, weg = ziel.y - ab, hoechstens = c.bounds.height * 0.7
        rolleZu(CGPoint(x: ziel.x, y: ab))
        gleiter.zu(ziel.y, ab: abs(weg) > hoechstens ? ziel.y - (weg > 0 ? hoechstens : -hoechstens) : ab, tempo: 0, dauer: 0.5, sprung: 0.04, genau: 0.2)
    }

    // MARK: Ansicht

    /// Beim ersten Mal im Fenster: an die letzte Stelle, sonst an den Anfang in guter Größe.
    func lege() {
        guard !liegt, rolle.contentView.frame.width > 100 else { return }
        liegt = true
        if let e = erste { gehe(e, mitZoom: true) } else {
            rolle.magnification = passend
            m.zoom = rolle.magnification
            rolleZu(CGPoint(x: 0, y: 0))
        }
        folgt = erste?.passt == true || abs(rolle.magnification - passend) < 0.005
        messe()
    }

    /// Die Seite liegt in Lesegröße und folgt der Fensterbreite, bis jemand selbst zoomt.
    private var folgt = false
    func neueBreite() { if rolle.contentView.frame.width > 100, einpassen || folgt && abs(rolle.magnification - passend) > 0.001 { passeEin() } }

    /// Wo die Seite, die man liest, im Fenster steht. Vor dem ersten Zeigen gerechnet.
    func rahmen(in g: CGSize) -> CGRect {
        let f = m.seiten.flaeche(m.seite), z: CGFloat, ecke: CGPoint
        if liegt {
            z = rolle.magnification
            let b = rolle.contentView.bounds.origin
            ecke = CGPoint(x: (f.minX - b.x) * z, y: (f.minY - b.y) * z)
        } else {
            let breit = g.width - Daumenkino.breite, links = m.bild == nil ? Gliederung.breite : 0
            let gut = passend(CGSize(width: breit, height: g.height), links: links)
            z = erste.map { $0.passt == true ? gut : $0.zoom } ?? gut
            let papier = m.seiten.flaechenGroesse.width * z, frei = breit - links
            let x = papier <= frei ? links + (frei - papier) / 2 : max(0, breit - papier)
            ecke = CGPoint(x: x + f.minX * z, y: erste.map { Self.kopf - ($0.y + Self.kopf / $0.zoom) * z } ?? f.minY * z)
        }
        return CGRect(x: ecke.x, y: ecke.y, width: f.width * z, height: f.height * z)
    }

    func setzeDoppelt(_ an: Bool) {
        teilungZu()
        guard stand.doppelt != an else { return }
        let i = m.seite, davor = an ? nil : vorDoppelt
        vorDoppelt = an ? merkbar : nil
        stand.doppelt = an
        m.seiten.doppelt = an
        flaeche.ordneNeu {
            // Noch dasselbe Seitenpaar: genau dorthin zurück, wo man vorher war.
            if let v = davor, let j = m.jetzt(v.id), (j + 1) / 2 == (i + 1) / 2 { gehe(v, mitZoom: true); return }
            rolle.magnification = davor?.zoom ?? passend
            m.zoom = rolle.magnification
            rolleZu(CGPoint(x: 0, y: m.seiten.flaeche(i).minY - kopf))
        }
        folgt = abs(rolle.magnification - passend) < 0.005
        messe()
    }

    /// Eine Seite so groß, dass man sie gut liest, ohne die Gliederung zu verdecken. Zwei Seiten: ganz zu sehen.
    var passend: CGFloat { passend(rolle.contentView.frame.size, links: (rolle.contentView as? MittelClip)?.links ?? 0) }
    private func passend(_ c: CGSize, links: CGFloat) -> CGFloat {
        let f = m.seiten.flaechenGroesse
        guard c.width > 0 else { return 1 }
        if stand.doppelt { return min(4, max(0.5, min(c.width / f.width, (c.height - Self.kopf - 20) / m.seiten.flaeche(m.seite).height))) }
        // Im schmalen Fenster geht das Papier vor, die Gliederung macht Platz.
        let frei = c.width - links < 640 ? c.width : c.width - links
        return min(4, max(0.5, min(frei / f.width, 1.35)))
    }

    /// Tag und Nacht: Das neue Papier breitet sich vom Knopf her aus.
    func nachtUm(ab p: CGPoint) {
        guard let h = flaeche.window?.contentView?.frame.height else { return }
        Nacht.an.toggle()
        let q = flaeche.convert(CGPoint(x: p.x, y: h - p.y), from: nil)
        for (i, v) in flaeche.seitenAnsichten.enumerated() { v.wechsle(ab: CGPoint(x: q.x - v.frame.minX, y: q.y - v.frame.minY)); m.seiten.verwerfeBild(i) }
        for v in flaeche.subviews where v is KastenAnsicht { Nacht.stelle(v) }
        flaeche.markenNacht()
        flaeche.zeichner.gleiche()
        stand.gewechselt += 1
        daumen?.neueBilder()
        stand.zweite?.nachtMit()
        for s in (NSApp.delegate as? App)?.vorn?.lage.reiter ?? [] where s !== self { s.nachtMit(); s.stand.zweite?.nachtMit() }
        if !testbetrieb { UserDefaults.standard.set(Nacht.an, forKey: "nacht") }
    }
    private func nachtMit() {
        for (i, v) in flaeche.seitenAnsichten.enumerated() { v.wechsle(ab: .zero); m.seiten.verwerfeBild(i) }
        for v in flaeche.subviews where v is KastenAnsicht { Nacht.stelle(v) }
        flaeche.markenNacht()
        flaeche.zeichner.gleiche()
        stand.gewechselt += 1
        daumen?.neueBilder()
    }

    // MARK: Zeiger auf dem Papier

    private var warte: Task<Void, Never>?

    private func knopfPlatz(_ r: CGRect) -> CGRect { CGRect(x: r.maxX, y: r.minY - 10, width: 150 / m.zoom, height: 40 / m.zoom) }

    func zeiger(_ p: CGPoint?) {
        guard let p, let v = m.verzeichnis, let i = m.seiten.seite(bei: p) else { warte?.cancel(); warte = nil; stand.verweis = nil; stand.code = nil; return }
        let id = m.blaetter[i].id, lage = v.pages[id].matrix.concatenating(m.seiten.abbildung(i))
        // Knopf und Papier dazwischen gehören noch zum Block, sonst verschwindet er auf dem Weg dorthin.
        let block = v.pages[id].code.firstIndex { $0.rahmen.applying(lage).insetBy(dx: -14, dy: -18).union(knopfPlatz($0.rahmen.applying(lage))).contains(p) }
        let code = block.map { n -> Zeig in
            let b = v.pages[id].code[n]
            return Zeig(id: "\(id)c\(n)", rahmen: imFenster(b.rahmen.applying(lage)), text: b.text)
        }
        if stand.code != code { stand.code = code }
        guard let n = v.pages[id].links.firstIndex(where: { $0.rahmen.applying(lage).insetBy(dx: -2, dy: -2).contains(p) }) else {
            warte?.cancel(); warte = nil
            if stand.verweis != nil { stand.verweis = nil }
            return
        }
        let name = "\(id)l\(n)", ziel = v.pages[id].links[n], rahmen = imFenster(ziel.rahmen.applying(lage))
        guard stand.verweis?.id != name, warte == nil else { return }
        warte = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self else { return }
            var z = Zeig(id: name, rahmen: rahmen, text: ziel.uri ?? "")
            if let zid = ziel.page, let j = self.m.jetzt(zid) {
                let g = self.m.seiten.flaeche(j).size, hoch: CGFloat = min(g.height, g.width * 0.52)
                let y = CGPoint(x: 0, y: ziel.y ?? 0).applying(v.pages[zid].matrix.concatenating(self.m.seiten.abbildung(j))).y - self.m.seiten.flaeche(j).minY
                let teil = CGRect(x: g.width * 0.06, y: min(max(0, y - 14), g.height - hoch), width: g.width * 0.88, height: hoch), vorlage = self.m.seiten.vorlage(j)
                z.bild = await Task.detached(priority: .userInitiated) { Zeichner.zeichne(vorlage, teil: teil, mass: 760 / teil.width, raum: nil)?.makeImage() }.value
                z.seite = self.m.druckseite(j) ?? "\(j + 1)"
            }
            guard !Task.isCancelled else { return }
            self.stand.verweis = z
            self.warte = nil
        }
    }

    private func imFenster(_ r: CGRect) -> CGRect {
        let w = flaeche.convert(r, to: nil), h = flaeche.window?.contentView?.frame.height ?? 0
        return CGRect(x: w.minX, y: h - w.maxY, width: w.width, height: w.height)
    }

    func geteiltUm() {
        if stand.zweite != nil { teilungZu(); return }
        setzeDoppelt(false)
        teile(an: stelle)
    }

    private func teilungZu() {
        guard stand.zweite != nil else { return }
        einpassen = true
        stand.zweite = nil
    }

    /// Rechts dieselbe Datei zum Nachschlagen. Ausgefüllt wird links, rechts sieht man es sofort.
    func teile(an wo: Stelle) {
        // shortcut: rechts liegen die Seiten wie in der Datei, ändern, wenn jemand umgelegte Seiten geteilt lesen will.
        guard !m.seitenGeaendert else { m.melde(T("Zum Teilen erst die geänderten Seiten sichern", "Save the changed pages before splitting")); return }
        guard let d = try? Dokument.lade(m.url, passwort: m.passwort) else { m.melde(T("Die Datei lässt sich gerade nicht lesen", "The file can’t be read right now")); return }
        einpassen = true
        let s = Steuerung(Modell(d))
        s.fenster = fenster; s.flaeche.testbetrieb = testbetrieb
        s.m.seite = m.seite
        s.einpassen = true
        s.einpassenAn = wo
        s.flaeche.nurLesen = true
        stand.zweite = s
        spiegle()
    }

    private func spiegle() {
        guard let z = stand.zweite, !m.seitenGeaendert else { return }
        z.m.kaesten = m.kaesten
        z.m.werte = m.werte
    }

    private var einpassen = false
    private var einpassenAn: Stelle?

    /// Nach dem Teilen hat jede Hälfte eine andere Breite: Die Seite passt sich ein, die Stelle bleibt oben.
    private func passeEin() {
        einpassen = false
        lege()
        let hier = einpassenAn ?? stelle, vorher = Self.kopf / hier.zoom
        einpassenAn = nil
        rolle.magnification = passend
        folgt = true
        m.zoom = rolle.magnification
        if let i = m.jetzt(hier.id) { rolleZu(CGPoint(x: 0, y: m.seiten.flaeche(i).minY + hier.y + vorher - kopf)) }
        gerollt()
        flaeche.aktualisiere()
    }

    private func gezoomt() {
        folgt = false
        m.zoom = rolle.magnification
        flaeche.aktualisiere()
    }

    /// Zoomt um das gewählte Feld, sonst um die Mitte des Sichtbaren.
    func zoome(_ z: CGFloat) {
        let sicht = flaeche.visibleRect
        var mitte = CGPoint(x: sicht.midX, y: sicht.midY)
        if let k = m.gewaehlt {
            let r = m.sicht(k)
            if sicht.intersects(r) { mitte = CGPoint(x: r.midX, y: r.midY) }
        }
        rolle.setMagnification(min(4, max(0.5, z)), centeredAt: rolle.contentView.convert(mitte, from: flaeche))
        gezoomt()
    }
    func groesser() { zoome(Self.stufen.first { $0 > rolle.magnification + 0.01 } ?? 4) }
    func kleiner() { zoome(Self.stufen.last { $0 < rolle.magnification - 0.01 } ?? 0.5) }
    func breite() { zoome(rolle.contentView.frame.width / flaeche.frame.width) }

    func merkeFuerZurueck() { merkeStelle() }

    func springe(_ seite: Int) {
        merkeStelle()
        flaeche.beendeTippen()
        gleite(zu: CGPoint(x: rolle.contentView.bounds.minX, y: m.seiten.flaeche(seite).minY - kopf))
        m.seite = seite
    }

    private func rolleZu(_ p: CGPoint) {
        let c = rolle.contentView
        var r = c.bounds
        r.origin = p
        genau = c.constrainBoundsRect(r).origin
        c.scroll(to: genau)
        rolle.reflectScrolledClipView(c)
    }

    // MARK: Stellen

    /// Die linke obere Ecke des Sichtbaren, gemessen an einer Seite. Übersteht Umsortieren und Neuladen.
    /// `passt`: Die Größe kam vom Fenster, nicht von Hand. In einem anderen Fenster gilt dann dessen Größe.
    struct Stelle: Codable, Equatable { var id: Int, x: CGFloat, y: CGFloat, zoom: CGFloat, passt: Bool? }

    var stelle: Stelle {
        // Mitten im Gleiten zählt, wohin es geht.
        let b = rolle.contentView.bounds, p = CGPoint(x: b.minX, y: gleiter.laeuft ? gleiter.ziel : b.minY)
        // Dieselbe Seite, die auch die Leiste nennt, nicht der Rest der vorigen unter der Kopfzeile.
        let i = m.seiten.naechste(y: p.y + b.height * 0.35), o = m.seiten.flaeche(i).origin
        return Stelle(id: m.blaetter[i].id, x: p.x - o.x, y: p.y - o.y, zoom: rolle.magnification, passt: folgt ? true : nil)
    }

    /// Was für das nächste Öffnen gilt. Dann liegt wieder eine Seite allein.
    var merkbar: Stelle? {
        guard liegt else { return erste }
        guard stand.doppelt else {
            // Beim Aufschlagen rundet AppKit um ein, zwei Punkte. Wer nicht gerollt hat, behält seine Stelle, sonst wandert sie mit jedem Öffnen.
            let s = stelle
            if var e = erste, e.id == s.id, e.zoom == s.zoom, abs(e.x - s.x) < 3, abs(e.y - s.y) < 3 { e.passt = s.passt; return e }
            return s
        }
        let z = vorDoppelt?.zoom ?? 1.35
        return Stelle(id: m.blaetter[m.seite].id, x: vorDoppelt?.x ?? 0, y: -Self.kopf / z, zoom: z, passt: vorDoppelt?.passt)
    }
    /// Dieselbe Ansicht, dieselbe Stelle: fürs Neuladen.
    var merkeGenau: Stelle? { liegt ? stelle : erste }

    func gehe(_ s: Stelle, mitZoom: Bool = false, gleitend: Bool = false) {
        guard let i = m.jetzt(s.id) else { return }
        if mitZoom, abs(rolle.magnification - s.zoom) > 0.001 { rolle.magnification = min(4, max(0.5, s.zoom)); gezoomt() }
        let o = m.seiten.flaeche(i).origin
        let p = CGPoint(x: o.x + s.x, y: o.y + s.y)
        if gleitend { gleite(zu: p); return }
        rolleZu(p)
        gerollt()
    }

    var zurueckListe: [Stelle] = [] { didSet { stand.verlauf.0 = zurueckListe.count } }
    var vorListe: [Stelle] = [] { didSet { stand.verlauf.1 = vorListe.count } }

    private func merkeStelle() {
        if zurueckListe.last != stelle { zurueckListe = zurueckListe.suffix(99) + [stelle] }
        vorListe = []
    }

    func zurueck() {
        guard let s = zurueckListe.popLast() else { return }
        vorListe.append(stelle)
        flaeche.beendeTippen()
        gehe(s, gleitend: true)
    }

    func vor() {
        guard let s = vorListe.popLast() else { return }
        zurueckListe.append(stelle)
        flaeche.beendeTippen()
        gehe(s, gleitend: true)
    }

    /// Zu einer Stelle in der Datei: Verweise und Gliederung. `y` in Seitenpunkten des Kerns.
    func gehe(zu id: Int, y: CGFloat?) {
        guard let v = m.verzeichnis, v.pages.indices.contains(id), let i = m.jetzt(id) else { m.melde(T("Diese Seite gibt es nicht mehr", "This page no longer exists")); return }
        guard let y else { springe(i); return }
        merkeStelle()
        flaeche.beendeTippen()
        let ziel = CGPoint(x: 0, y: y).applying(v.pages[id].matrix.concatenating(m.seiten.abbildung(i)))
        gleite(zu: CGPoint(x: rolle.contentView.bounds.minX, y: max(ziel.y - 10, m.seiten.flaeche(i).minY) - kopf))
    }

    /// Aus der Liste zur Marke: Sie kommt ins obere Drittel und hebt sich dort hervor.
    func zeige(_ f: Fundstelle) {
        merkeStelle()
        flaeche.beendeTippen()
        flaeche.loescheTextwahl()
        gleite(zu: CGPoint(x: rolle.contentView.bounds.minX, y: max(f.oben.minY - rolle.contentView.bounds.height * 0.3, m.seiten.flaeche(f.seite).minY - kopf)))
        m.wahl = f.marke
    }

    var geoeffnet = ""          // im Testbetrieb statt des Browsers

    func folge(_ v: Verzeichnis.Verweis) {
        if let id = v.page { gehe(zu: id, y: v.y); return }
        // shortcut: Verweise auf andere Dateien öffnen nichts, ändern wenn jemand sie braucht.
        guard let u = v.uri.flatMap({ URL(string: $0) }), ["http", "https", "mailto"].contains(u.scheme?.lowercased()) else {
            m.melde(T("Dieser Verweis lässt sich nicht öffnen", "This link can’t be opened")); return
        }
        if flaeche.testbetrieb { geoeffnet = u.absoluteString } else { NSWorkspace.shared.open(u) }
    }

    func groesseSchritt(_ richtung: Int) {
        let g = (m.gewaehlt?.stil ?? m.vorgabe).groesse
        guard let neu = richtung > 0 ? Self.groessen.first(where: { $0 > g }) : Self.groessen.last(where: { $0 < g }) else { return }
        m.setzeStil(T("Schriftgröße", "Font Size")) { $0.groesse = neu }
    }

    func breiteAutomatisch() {
        guard let i = m.index(m.wahl) else { return }
        m.aendere(T("Breite", "Width")) {
            var k = m.kaesten[i]
            k.festeBreite = false
            m.passeAn(&k)
            m.kaesten[i] = k
        }
    }
}
