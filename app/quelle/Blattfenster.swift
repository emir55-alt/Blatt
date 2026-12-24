// Das Fenster mit seinen Reitern. Jeder Reiter ist ein Dokument mit eigenem Modell, Wächter und Widerrufen.
import SwiftUI
import AppKit

/// Welche Dokumente offen sind und ob das Regal davor steht.
@Observable final class Lage {
    var reiter: [Steuerung] = []
    var aktiv = 0
    var regal = true
    var flug: Flug?             // ein Blatt auf dem Weg zwischen Regal und Leseplatz
    var ziehtDatei = false      // eine Datei schwebt über dem Fenster
    var steuerung: Steuerung? { reiter.indices.contains(aktiv) ? reiter[aktiv] : nil }
    @ObservationIgnored let buecher = Buecher()
}

/// Ein Blatt fliegt aus dem Regal an seinen Leseplatz oder zurück.
struct Flug: Equatable { let bild: NSImage, von: CGRect, nach: CGRect, auf: Bool }

final class Blattfenster: NSObject, NSWindowDelegate {
    private unowned let app: App
    let fenster: Hauptfenster
    let lage = Lage()
    var steuerung: Steuerung? { lage.steuerung }
    var darfWeg = false             // Ungesichertes wurde ausdrücklich verworfen
    private var wartend: [URL] = [] // kam, während ein Dialog offen war

    init(_ app: App) {
        self.app = app
        fenster = Hauptfenster(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        fenster.titlebarAppearsTransparent = true; fenster.titleVisibility = .hidden
        fenster.backgroundColor = .black; fenster.minSize = NSSize(width: 900, height: 600)
        fenster.isMovable = false   // sonst schluckt die Titelleiste Klicks oben im Fenster; verschoben wird über freie Flächen
        fenster.isReleasedWhenClosed = false
        fenster.tabbingMode = .disallowed
        fenster.oeffne = { [weak self] in self?.oeffne($0) }
        fenster.taste = { [weak self] in self?.taste($0) ?? false }
        fenster.zieht = { [lage] an in withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open) { lage.ziehtDatei = an } }
        fenster.registerForDraggedTypes([.fileURL])
        fenster.delegate = self
        fenster.title = "Blatt"
        lage.buecher.lies()
        let rahmen = fenster.frame
        let inhalt = Inhalt(rootView: AnyView(Buehne(lage: lage, b: self)))
        inhalt.sizingOptions = []   // sonst zieht der Inhalt das Fenster beim Öffnen größer
        fenster.contentView = inhalt
        fenster.setFrame(rahmen, display: true)
        DispatchQueue.main.async { self.ampel() }
    }

    func nachVorn() {
        if testbetrieb { fenster.orderFront(nil); return }
        fenster.deminiaturize(nil)
        fenster.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Reiter

    /// Öffnet eine Datei in einem Reiter. `ab`: wo das Buch im Regal steht.
    func oeffne(_ url: URL, passwort: String? = nil, ab: (NSImage, CGRect)? = nil) {
        // Ein Dialog gilt dem Reiter, den man sieht. Bis er zu ist, wechselt hier nichts.
        guard fenster.attachedSheet == nil else { wartend.append(url); return }
        if let i = lage.reiter.firstIndex(where: { Dokument.dieselbe($0.quelle, url) }) { waehle(i, ab: ab); return }
        let d: Dokument
        do { d = try Dokument.ladeDatei(url, passwort: passwort) } catch {
            nachVorn()
            if let f = error as? Fehler, f.code.hasPrefix("password") {
                // Es bleibt nur im Speicher, bis der Reiter zu ist.
                let feld = NSSecureTextField()
                feld.placeholderString = T("Passwort", "Password")
                frage(fenster, T("„\(url.lastPathComponent)“ ist geschützt", "“\(url.lastPathComponent)” is protected"), passwort == nil ? T("Gib das Passwort ein, um die Datei zu öffnen.", "Enter the password to open the file.") : T("Das Passwort stimmt nicht. Versuch es noch einmal.", "The password is incorrect. Try again."), [T("Öffnen", "Open"), T("Abbrechen", "Cancel")], feld: feld) { [weak self] in
                    if $0 == 0 { self?.oeffne(url, passwort: feld.stringValue, ab: ab) }
                }
                return
            }
            frage(fenster, T("„\(url.lastPathComponent)“ lässt sich nicht öffnen", "“\(url.lastPathComponent)” can’t be opened"), (error as? Fehler)?.text ?? error.localizedDescription)
            return
        }
        let s = baue(d, ab: Stellen.lies(d.bild ?? d.url))
        Stellen.merke(s.quelle, s.erste)
        lage.reiter.append(s)
        waehle(lage.reiter.count - 1, ab: ab)
        s.rettung.hole()
    }

    private func baue(_ d: Dokument, ab stelle: Steuerung.Stelle?) -> Steuerung {
        let m = Modell(d), s = Steuerung(m)
        s.fenster = fenster; s.flaeche.testbetrieb = testbetrieb
        s.erste = stelle
        if let i = stelle.flatMap({ m.jetzt($0.id) }) { m.seite = i }
        m.umgezogen = { [weak self, weak s] in
            guard let self, let s else { return }
            beobachte(s)
            Stellen.merke(s.quelle, s.merkbar)
        }
        beobachte(s)
        return s
    }

    func waehle(_ i: Int, ab: (NSImage, CGRect)? = nil) {
        guard lage.reiter.indices.contains(i), fenster.attachedSheet == nil else { return }
        if i != lage.aktiv { steuerung?.flaeche.beendeTippen() }
        lage.aktiv = i
        if lage.regal { regal(false, ab: ab) }
        uebernimm()
    }

    /// Titel, Tasten und Schreibmarke gehen an den Reiter, der jetzt vorn ist.
    private func uebernimm() {
        fenster.flaeche = steuerung?.flaeche
        fenster.title = steuerung?.m.dateiname ?? "Blatt"
        DispatchQueue.main.async { [self] in
            ampel()     // ein neuer Titel rückt die Knöpfe zurück
            guard let s = steuerung else { return }
            if !lage.regal, s.flaeche.window != nil { fenster.makeFirstResponder(s.flaeche) }
            if s.verpasst { vonAussen(s) }
            lage.buecher.bereite(s.quelle)
        }
    }

    func schliesse(_ i: Int) {
        guard lage.reiter.indices.contains(i), fenster.attachedSheet == nil else { return }
        let s = lage.reiter[i]
        if offen(s) { waehle(i) }       // man sieht, worum es geht
        frageSichern(s) { [weak self] in
            // Nach „Ins Bild sichern“ steht an derselben Stelle ein neu gelesenes Dokument.
            guard let self else { return }
            entferne(lage.reiter.firstIndex { $0 === s } ?? i)
        }
    }

    /// ⌘W: der Reiter, den man sieht. Vor dem Regal das Fenster.
    func schliesseVorn() { if lage.regal { fenster.performClose(nil) } else { schliesse(lage.aktiv) } }

    private func entferne(_ i: Int) {
        guard lage.reiter.indices.contains(i) else { return }
        let s = lage.reiter[i]
        s.waechter = nil
        s.rettung.raeume()
        Stellen.merke(s.quelle, s.merkbar)
        withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.retract) {
            lage.reiter.remove(at: i)
            if lage.aktiv >= i, lage.aktiv > 0, lage.aktiv > i || lage.aktiv == lage.reiter.count { lage.aktiv -= 1 }
        }
        if lage.reiter.isEmpty { regal(true) }
        uebernimm()
    }

    /// Dieselbe Datei neu gelesen: Stelle, Suche und Verlauf bleiben, die alten Bilder stehen, bis die neuen da sind.
    private func tausche(_ i: Int, _ d: Dokument) {
        let alt = lage.reiter[i], st = alt.stand
        d.seiten.doppelt = st.doppelt
        let s = baue(d, ab: alt.merkeGenau)
        d.seiten.erbe(alt.m.seiten)
        for (neu, davor) in zip(s.flaeche.seitenAnsichten, alt.flaeche.seitenAnsichten) where neu.frame.size == davor.frame.size { neu.erbe(davor) }
        s.flaeche.zeichner.neueAnsichten()
        s.zurueckListe = alt.zurueckListe; s.vorListe = alt.vorListe
        s.m.sucheOffen = alt.m.sucheOffen; s.m.suchtext = alt.m.suchtext
        s.flaeche.trefferNr = alt.flaeche.trefferNr
        s.m.vorgabe = alt.m.vorgabe; s.m.werkzeug = alt.m.werkzeug
        s.vorDoppelt = alt.vorDoppelt
        s.stand.leiste = st.leiste; s.stand.treffer = st.treffer; s.stand.doppelt = st.doppelt; s.stand.raster = st.raster
        // Schon vor dem ersten Bild an die Stelle, sonst blitzt der Anfang auf.
        s.rolle.frame = alt.rolle.frame
        (s.rolle.contentView as? MittelClip)?.links = (alt.rolle.contentView as? MittelClip)?.links ?? 0
        s.rolle.tile()
        s.lege()
        if let z = st.zweite { s.teile(an: z.stelle) }
        alt.waechter = nil
        alt.rettung.raeume()        // neu gelesen ist nichts ungesichert, was noch liegt, ist alt
        lage.reiter[i] = s
        if i == lage.aktiv { uebernimm() }
    }

    /// Nach „Ins Bild sichern“: Das Bild wird neu gelesen und ist wieder das Dokument.
    func ersetze(_ m: Modell, durch bild: URL) {
        guard let i = lage.reiter.firstIndex(where: { $0.m === m }), let d = try? Dokument.ladeDatei(bild) else { return }
        tausche(i, d)
    }

    /// Die Datei neu lesen, an derselben Stelle. Nur wenn dabei nichts verloren geht.
    func ladeNeu(_ m: Modell) {
        guard let i = lage.reiter.firstIndex(where: { $0.m === m }), !darfWeg, !m.geaendert, let d = try? Dokument.lade(m.url, passwort: m.passwort) else { return }
        tausche(i, d)
    }

    // MARK: Regal

    /// Zwischen Regal und Leseplatz. Das Blatt nimmt den Weg hin wie zurück.
    func regal(_ an: Bool, ab: (NSImage, CGRect)? = nil) {
        guard fenster.attachedSheet == nil else { return }
        let groesse = fenster.contentView!.frame.size, l = lage.buecher
        var start = ab
        if an {
            if let s = steuerung { s.flaeche.beendeTippen(); Stellen.merke(s.quelle, s.merkbar) }
            l.lies()
            if let s = steuerung { l.waehle(s.quelle) }
            fenster.makeFirstResponder(nil)
            start = steuerung == nil ? nil : l.gewaehlt?.bild.map { ($0, Regal.platz($0.size, in: groesse)) }
        } else if let s = steuerung {
            if start == nil, l.gewaehlt?.id == s.quelle.path { start = l.vorne }
        }
        // Noch nicht auf dem Bildschirm: Mit einer Datei geöffnet beginnt Blatt gleich beim Lesen.
        guard fenster.isVisible else { lage.regal = an; return }
        guard lage.regal != an else { return }
        var flug: Flug?
        // Das Blatt landet dort, wo die Seite gleich steht.
        if !bewegungRuhig, let s = steuerung, let (bild, von) = start {
            var platz = s.rahmen(in: groesse)
            platz.size.height = platz.width * von.height / max(von.width, 1)
            flug = Flug(bild: bild, von: an ? platz : von, nach: an ? von : platz, auf: !an)
        }
        // Einen Durchlauf später: Sonst zeichnet SwiftUI den offenen Reiter noch mit dem alten `regal` und holt es erst nach dem Flug nach.
        DispatchQueue.main.async { [lage] in
            withAnimation(bewegungRuhig ? NotchAnimations.reduced : .spring(duration: 0.5, bounce: 0)) { lage.flug = flug; lage.regal = an } completion: {
                guard !lage.regal else { return }
                lage.buecher.raeume()
                if lage.reiter.indices.contains(lage.aktiv) { lage.buecher.bereite(lage.reiter[lage.aktiv].quelle) }
            }
        }
    }

    func regalUm() {
        if !lage.regal { regal(true) } else if !lage.reiter.isEmpty { regal(false); uebernimm() }
    }

    private func taste(_ e: NSEvent) -> Bool {
        if e.modifierFlags.contains(.command) {
            // ⌘9 bleibt „An die Breite anpassen“.
            guard !lage.regal, let z = e.charactersIgnoringModifiers.flatMap(Int.init), z < 9, lage.reiter.indices.contains(z - 1) else { return false }
            waehle(z - 1)
            return true
        }
        guard lage.regal else { return false }
        switch e.keyCode {
        case 123, 126: lage.buecher.schritt(-1)
        case 124, 125: lage.buecher.schritt(1)
        case 36, 49: if let b = lage.buecher.gewaehlt { oeffne(b.url, ab: lage.buecher.vorne) } else { dialog() }
        case 53: if !lage.reiter.isEmpty { regalUm() }
        default: break
        }
        return true
    }

    func dialog() {
        guard fenster.attachedSheet == nil else { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf, .image]
        p.allowsMultipleSelection = true
        p.beginSheetModal(for: fenster) { r in
            p.orderOut(nil)
            guard r == .OK else { return }
            let dateien = p.urls
            DispatchQueue.main.async { dateien.forEach { self.oeffne($0) } }
        }
    }

    func windowDidEndSheet(_ n: Notification) {
        guard !wartend.isEmpty else { return }
        DispatchQueue.main.async { [self] in
            let dran = wartend
            wartend = []
            dran.forEach { oeffne($0) }     // was wieder auf einen Dialog trifft, wartet noch einmal
        }
    }

    // MARK: Ungesichertes

    private func offen(_ s: Steuerung) -> Bool {
        s.flaeche.beendeTippen()
        return !darfWeg && (s.m.geaendert || Dokument.felderVerloren(s.m))
    }

    /// Ruft `weiter` nur, wenn nichts verloren geht oder der Nutzer das so will.
    private func frageSichern(_ s: Steuerung, _ weiter: @escaping () -> Void) {
        guard offen(s) else { weiter(); return }
        frage(fenster, T("Änderungen an „\(s.m.dateiname)“ sichern?", "Save changes to “\(s.m.dateiname)”?"), T("Ohne Sichern gehen sie verloren.", "Your changes will be lost if you don’t save them."), [T("Sichern", "Save"), T("Abbrechen", "Cancel"), T("Nicht sichern", "Don’t Save")]) { i in
            if i == 0 { s.sichern { if $0 { weiter() } } } else if i == 2 { weiter() }
        }
    }

    /// Fragt Reiter für Reiter und zeigt jeden davor. „Abbrechen“ lässt alles, wie es ist.
    private func frageReihe(_ rest: [Steuerung], _ dann: @escaping () -> Void) {
        guard let s = rest.first else { darfWeg = true; dann(); return }
        if let i = lage.reiter.firstIndex(where: { $0 === s }) { waehle(i) }
        frageSichern(s) { [weak self] in
            // Der nächste Dialog kommt erst, wenn dieser ganz weg ist.
            DispatchQueue.main.async { self?.frageReihe(Array(rest.dropFirst()), dann) }
        }
    }

    /// `true`: Es darf gleich losgehen. Sonst wird gefragt und danach `dann` gerufen.
    func darfGehen(_ dann: @escaping () -> Void) -> Bool {
        let rest = lage.reiter.filter(offen)
        guard fenster.attachedSheet == nil else { return rest.isEmpty && darfWeg }
        guard !rest.isEmpty else { return true }
        nachVorn()
        frageReihe(rest, dann)
        return false
    }

    func windowShouldClose(_ w: NSWindow) -> Bool { darfGehen { w.close() } }

    /// Der Reiter, den man zuletzt gesehen hat, steht danach im Regal vorn.
    func merkeStellen() {
        for s in lage.reiter where s !== steuerung { Stellen.merke(s.quelle, s.merkbar) }
        if let s = steuerung { Stellen.merke(s.quelle, s.merkbar) }
    }
    func windowWillClose(_ n: Notification) { merkeStellen(); lage.reiter.forEach { $0.waechter = nil } }

    // MARK: Änderungen von außen

    private func beobachte(_ s: Steuerung) {
        s.verpasst = false
        s.waechter = s.m.bild == nil ? Waechter(s.m.url) { [weak self, weak s] in if let s { self?.vonAussen(s) } } : nil
    }

    /// Ein anderes Programm hat die Datei geschrieben. Ungesichertes und angefangener Text gehen immer vor.
    private func vonAussen(_ s: Steuerung) {
        guard let jetzt = try? Data(contentsOf: s.m.url), jetzt != s.m.datei else { s.verpasst = false; return }
        if fenster.attachedSheet != nil || s.flaeche.schreibt || s.flaeche.rolltMit { s.verpasst = false; s.waechter?.spaeter(); return }
        if s.m.geaendert || Dokument.felderVerloren(s.m) {
            if !s.verpasst { s.m.melde(T("Die Datei wurde von einem anderen Programm geändert", "The file was changed by another app")) }
            s.verpasst = true
            return
        }
        s.verpasst = false
        ladeNeu(s.m)        // halb geschrieben und noch nicht lesbar: Der Wächter meldet sich beim nächsten Schreiben
    }

    // MARK: Fenster

    func ampel() {
        for (i, b) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
            guard let k = fenster.standardWindowButton(b), let o = k.superview else { continue }
            let y: CGFloat = 28
            k.setFrameOrigin(NSPoint(x: 22 + CGFloat(i) * 23, y: o.isFlipped ? y - k.frame.height / 2 : o.frame.height - y - k.frame.height / 2))
        }
    }
    func windowDidResize(_ n: Notification) { ampel() }
    func windowDidBecomeKey(_ n: Notification) { ampel(); if let s = steuerung, s.verpasst { vonAussen(s) } }
    func windowDidResignKey(_ n: Notification) { ampel() }
}

/// Wo jede Datei zuletzt offen war. Nur auf diesem Mac, in den Einstellungen von Blatt.
enum Stellen {
    /// Ohne `stelle`: geöffnet, aber noch nie gezeigt.
    private struct Eintrag: Codable { let stelle: Steuerung.Stelle?, wann: Date }
    private static let ablage = testbetrieb ? UserDefaults(suiteName: "local.blatt.test")! : .standard
    private static var alle: [String: Eintrag] {
        get { ablage.data(forKey: "stellen").flatMap { try? JSONDecoder().decode([String: Eintrag].self, from: $0) } ?? [:] }
        set { ablage.set(try? JSONEncoder().encode(newValue), forKey: "stellen") }
    }

    static func lies(_ url: URL) -> Steuerung.Stelle? { alle[url.path]?.stelle }

    /// Die zuletzt offenen Dateien, soweit es sie noch gibt.
    static func zuletzt(_ hoechstens: Int) -> [URL] {
        Array(alle.sorted { $0.value.wann > $1.value.wann }.lazy.map { URL(fileURLWithPath: $0.key) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }.prefix(hoechstens))
    }

    static func merke(_ url: URL, _ s: Steuerung.Stelle?) {
        var a = alle
        a[url.path] = Eintrag(stelle: s, wann: .now)
        if a.count > 300, let alt = a.min(by: { $0.value.wann < $1.value.wann }) { a[alt.key] = nil }
        alle = a
    }
}
