// Blatt: PDFs lesen und ausfüllen. Ein Fenster, je Reiter ein Dokument.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Nur der eine Wert, den NotchShape braucht (sonst liegt er in NotchMetrics).
enum NotchMetrics { static let continuousCornerLegFactor: CGFloat = 1.30 }

/// Die Titelleiste liegt über dem Inhalt. Ohne das hier gehören Klicks dort dem Fenster.
final class Inhalt: NSHostingView<AnyView> {
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Tasten, die sonst niemand nimmt, gehen an die Zeichenfläche, egal was zuletzt angeklickt war.
/// Ein PDF, das aufs Fenster gezogen wird, wird geöffnet.
final class Hauptfenster: NSWindow, NSDraggingDestination {
    weak var flaeche: Blattflaeche?
    var oeffne: (URL) -> Void = { _ in }
    var zieht: (Bool) -> Void = { _ in }
    /// Regal und Reiter kommen zuerst dran.
    var taste: (NSEvent) -> Bool = { _ in false }
    /// Was in einem Eingabefeld getippt wird (Suche), geht nie an die Fläche.
    override func keyDown(with e: NSEvent) { if firstResponder is NSText || (!taste(e) && flaeche?.taste(e) != true) { super.keyDown(with: e) } }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { e.modifierFlags.contains(.command) && taste(e) || super.performKeyEquivalent(with: e) }

    private func dateien(_ z: NSDraggingInfo) -> [URL] {
        let nur: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.pdf.identifier, UTType.image.identifier]]
        return z.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nur) as? [URL] ?? []
    }
    func draggingEntered(_ z: NSDraggingInfo) -> NSDragOperation {
        guard !dateien(z).isEmpty else { return [] }
        zieht(true)
        return .copy
    }
    func draggingExited(_ z: NSDraggingInfo?) { zieht(false) }
    func draggingEnded(_ z: NSDraggingInfo) { zieht(false) }
    func performDragOperation(_ z: NSDraggingInfo) -> Bool {
        let neu = dateien(z)
        DispatchQueue.main.async { neu.forEach(self.oeffne) }
        return !neu.isEmpty
    }
}

let testbetrieb = ProcessInfo.processInfo.environment["BLATT_TEST"] != nil

final class App: NSObject, NSApplicationDelegate {
    private(set) var vorn: Blattfenster?
    var probe: Probe?
    private var wartend: [URL] = []     // „Öffnen mit“ kommt vor dem Fenster

    /// Das Dokument, dem Menü und Tasten gelten. Vor dem Regal keins: Was man nicht sieht, ändert sich nicht.
    var steuerung: Steuerung? { vorn.flatMap { $0.lage.regal ? nil : $0.steuerung } }

    func applicationWillFinishLaunching(_ n: Notification) {
        // Den Pfad als Argument liest Blatt selbst, AppKit soll ihn nicht ein zweites Mal öffnen.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO", "NSFullScreenMenuItemEverywhere": false])
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func application(_ a: NSApplication, open urls: [URL]) {
        let dateien = urls.filter(\.isFileURL)
        guard let vorn else { wartend += dateien; return }
        vorn.nachVorn()
        dateien.forEach { vorn.oeffne($0) }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        Nacht.an = !testbetrieb && UserDefaults.standard.bool(forKey: "nacht")
        Menue.baue(self)
        let b = Blattfenster(self)
        vorn = b
        if testbetrieb {
            // Nie auf dem Bildschirm des Nutzers: ohne zweiten Bildschirm gibt es kein Fenster. Nur BLATT_SCHIRM=haupt erlaubt ihn, für echte 120 Hz.
            let haupt = ProcessInfo.processInfo.environment["BLATT_SCHIRM"] == "haupt"
            guard haupt || NSScreen.screens.count > 1, let s = haupt ? NSScreen.screens.first : NSScreen.screens.last else { exit(2) }
            b.fenster.setFrameOrigin(NSPoint(x: s.frame.minX + 80, y: s.frame.minY + 80))
            if haupt { b.fenster.level = .floating }     // verdeckt stünde der Takt still
            probe = Probe(self)
        } else {
            b.fenster.center()
        }
        // "-Name Wert" sind Voreinstellungen (etwa -AppleLanguages "(de)"), der Wert ist keine Datei.
        var rest = CommandLine.arguments.dropFirst()
        while rest.first?.hasPrefix("-") == true { rest = rest.dropFirst(2) }
        let argument = rest.first
        (wartend.isEmpty ? argument.map { [URL(fileURLWithPath: $0)] } ?? [] : wartend).forEach { b.oeffne($0) }
        b.nachVorn()
    }

    /// Nach „Ins Bild sichern“ und nach dem Sichern geänderter Seiten.
    func ersetze(_ m: Modell, durch bild: URL) { vorn?.ersetze(m, durch: bild) }
    func ladeNeu(_ m: Modell) { vorn?.ladeNeu(m) }

    // MARK: Beenden

    func darfWeg() { vorn?.darfWeg = true }

    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        vorn?.darfGehen { NSApp.terminate(nil) } == false ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ n: Notification) {
        if vorn?.fenster.isVisible == true { vorn?.merkeStellen() }
        vorn?.lage.reiter.forEach { $0.rettung.raeume() }      // was offen war, ist gesichert oder verworfen
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(testbetrieb ? .accessory : .regular)
app.run()
