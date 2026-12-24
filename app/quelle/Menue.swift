// Die Menüleiste des Macs.
import SwiftUI
import AppKit

/// Menüeintrag mit Aktion.
final class Posten: NSMenuItem, NSMenuItemValidation {
    private let tun: () -> Void
    private let geht: () -> Bool
    private let an: (() -> Bool)?
    var neuerName: (() -> String)?      // wo sich der Titel nach der Lage richtet
    init(_ titel: String, _ symbol: String, _ taste: String = "", _ mod: NSEvent.ModifierFlags = .command,
         geht: @escaping () -> Bool = { true }, an: (() -> Bool)? = nil, tun: @escaping () -> Void) {
        self.tun = tun; self.geht = geht; self.an = an
        super.init(title: titel, action: #selector(los), keyEquivalent: taste)
        keyEquivalentModifierMask = mod; target = self
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }
    func mitName(_ n: @escaping () -> String) -> Posten { neuerName = n; return self }
    required init(coder: NSCoder) { fatalError() }
    @objc private func los() { tun() }
    func validateMenuItem(_ i: NSMenuItem) -> Bool { if let neuerName { i.title = neuerName() }; state = an?() == true ? .on : .off; return geht() }
}

enum Menue {
    private static func system(_ titel: String, _ a: Selector, _ taste: String = "", _ mod: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = NSMenuItem(title: titel, action: a, keyEquivalent: taste)
        i.keyEquivalentModifierMask = mod
        return i
    }

    /// Einmal gebaut. Jeder Eintrag gilt dem Reiter, der gerade vorn ist.
    static func baue(_ app: App) {
        var s: Steuerung? { app.steuerung }
        var m: Modell? { s?.m }
        var f: Blattflaeche? { s?.flaeche }
        let da = { s != nil }
        let ablage = { s?.ohneDialog == true }
        let frei = { f?.schreibt == false }
        let mitWahl = { f?.schreibt == false && m?.wahl != nil }
        let mitMarke = { f?.schreibt == false && f?.nurLesen == false && (f?.textwahl != nil || m?.gewaehlt?.marke != nil) }
        let mitText = { m?.gewaehlt?.art == .text }      // gilt fürs ganze Feld, auch beim Schreiben
        let menues: [(String, [NSMenuItem])] = [
            ("Blatt", [system(T("Über Blatt", "About Blatt"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
                       system(T("Blatt ausblenden", "Hide Blatt"), #selector(NSApplication.hide(_:)), "h"),
                       system(T("Andere ausblenden", "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), .separator(),
                       system(T("Blatt beenden", "Quit Blatt"), #selector(NSApplication.terminate(_:)), "q")]),
            (T("Ablage", "File"), [Posten(T("Öffnen …", "Open…"), "folder", "o") { app.vorn?.nachVorn(); app.vorn?.dialog() }, .separator(),
                        Posten(T("Sichern", "Save"), "square.and.arrow.down", "s", geht: ablage) { s?.sichern() },
                        Posten(T("Als Kopie sichern …", "Save As…"), "plus.square.on.square", "s", [.command, .shift], geht: ablage) { s?.sichernAls() },
                        Posten(Markenliste.hatHeft ? T("Notizen nach Heft", "Send Notes to Heft") : Markenliste.heftName, "text.book.closed", geht: { ablage() && (m.map { !Markenliste.baue($0).isEmpty } ?? false) }) { if let s { Markenliste.nachHeft(s) } }.mitName { Markenliste.hatHeft ? T("Notizen nach Heft", "Send Notes to Heft") : Markenliste.heftName },
                        Posten(T("Als feste Kopie exportieren …", "Export as Flattened Copy…"), "square.and.arrow.up", "e", [.command, .shift], geht: ablage) { s?.exportieren() }, .separator(),
                        Posten(T("Drucken …", "Print…"), "printer", "p", geht: ablage) { s?.drucken() }, .separator(),
                        Posten(T("Schließen", "Close"), "xmark", "w", geht: { app.vorn?.fenster.attachedSheet == nil }) { app.vorn?.schliesseVorn() }]),
            (T("Bearbeiten", "Edit"), [Posten(T("Widerrufen", "Undo"), "arrow.uturn.backward", "z", geht: da) { f?.widerrufe(vor: false) },
                            Posten(T("Wiederholen", "Redo"), "arrow.uturn.forward", "z", [.command, .shift], geht: da) { f?.widerrufe(vor: true) }, .separator(),
                            system(T("Ausschneiden", "Cut"), #selector(NSText.cut(_:)), "x"), system(T("Kopieren", "Copy"), #selector(NSText.copy(_:)), "c"),
                            system(T("Einsetzen", "Paste"), #selector(NSText.paste(_:)), "v"), system(T("Alles auswählen", "Select All"), #selector(NSText.selectAll(_:)), "a"), .separator(),
                            Posten(T("Feld löschen", "Delete Field"), "trash", geht: mitWahl) { m?.loesche() }, .separator(),
                            Posten(T("Suchen …", "Find…"), "magnifyingglass", "f", geht: da) { f?.oeffneSuche() },
                            Posten(T("Weitersuchen", "Find Next"), "chevron.down", "g", geht: da) { f?.weitersuchen(1) },
                            Posten(T("Rückwärts suchen", "Find Previous"), "chevron.up", "g", [.command, .shift], geht: da) { f?.weitersuchen(-1) }]),
            ("Format", [Posten(T("Unterstreichen", "Underline"), "underline", "u", geht: mitText, an: { m?.gewaehlt?.stil.unterstrichen == true }) { m?.schalte(T("Unterstreichen", "Underline"), \.unterstrichen) },
                        Posten(T("Fett", "Bold"), "bold", "b", geht: mitText, an: { m?.gewaehlt?.stil.fett == true }) { m?.schalte(T("Fett", "Bold"), \.fett) },
                        Posten(T("Kursiv", "Italic"), "italic", "i", geht: mitText, an: { m?.gewaehlt?.stil.kursiv == true }) { m?.schalte(T("Kursiv", "Italic"), \.kursiv) }, .separator(),
                        schriften(mitText) { m },
                        Posten(T("Breite wächst mit dem Text", "Width Grows with Text"), "arrow.left.and.right.text.vertical", geht: mitText, an: { m?.gewaehlt?.festeBreite == false }) { s?.breiteAutomatisch() }]),
            // Ohne Menükürzel: Eine Taste ohne ⌘ würde die Menüleiste auch beim Schreiben für sich beanspruchen.
            // Esc, S, H und ⌫ nimmt die Zeichenfläche selbst an.
            (T("Werkzeug", "Tools"), [Posten(T("Auswahl", "Select"), "cursorarrow", geht: frei, an: { m?.werkzeug == .auswahl }) { f?.abbrechen() },
                          Posten(T("Stift", "Pen"), "pencil.tip", geht: frei, an: { m?.werkzeug == .stift }) { f?.waehle(.stift) },
                          Posten(T("Häkchen", "Checkmark"), "checkmark", geht: frei, an: { m?.werkzeug == .haken }) { f?.waehle(.haken) }, .separator(),
                          Posten(T("Unterschrift …", "Signature…"), "signature", geht: { frei() && ablage() }) { f?.waehleUnterschrift() }, .separator(),
                          Posten(T("Markieren", "Highlight"), "highlighter", geht: mitMarke) { if let m { f?.markiere(nil, m.markenfarbe) } },
                          Posten(T("Unterstreichen", "Underline"), "underline", geht: mitMarke) { f?.markiere(.underline) },
                          Posten(T("Durchstreichen", "Strikethrough"), "strikethrough", geht: mitMarke) { f?.markiere(.strike) },
                          Posten(T("Notiz", "Note"), "note.text", geht: mitMarke) { f?.schreibeNotiz() }, .separator(),
                          Posten(T("Seite nach links drehen", "Rotate Page Left"), "rotate.left", "l", geht: ablage) { if let f, let m { f.dreheSeite(m.seitenWahl ?? m.seite, um: -90) } },
                          Posten(T("Seite nach rechts drehen", "Rotate Page Right"), "rotate.right", "r", geht: ablage) { if let f, let m { f.dreheSeite(m.seitenWahl ?? m.seite, um: 90) } }]),
            (T("Darstellung", "View"), [Posten(T("Regal", "Shelf"), "books.vertical", "e", geht: { app.vorn?.lage.reiter.isEmpty == false && app.vorn?.fenster.attachedSheet == nil }, an: { app.vorn?.lage.regal == true }) { app.vorn?.regalUm() }, .separator(),
                             Posten(T("Eine Seite", "Single Page"), "rectangle.portrait", geht: da, an: { s?.stand.doppelt == false }) { s?.setzeDoppelt(false) },
                             Posten(T("Zwei Seiten", "Two Pages"), "rectangle.split.2x1", geht: da, an: { s?.stand.doppelt == true }) { s?.setzeDoppelt(true) },
                             Posten(T("Geteilt", "Split View"), "square.split.2x1", geht: da, an: { s?.stand.zweite != nil }) { withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.panelIn) { s?.geteiltUm() } },
                             Posten(T("Alle Seiten", "All Pages"), "square.grid.3x3", geht: da, an: { s?.stand.raster == true }) { withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.panelIn) { s?.stand.raster.toggle() } },
                             Posten(T("Nachtpapier", "Night Paper"), "moon", "d", [.command, .shift], geht: da, an: { Nacht.an }) {
                                 if let g = s?.flaeche.window?.contentView?.frame { s?.nachtUm(ab: CGPoint(x: g.midX, y: g.midY)) }
                             }, .separator(),
                             Posten(T("Vergrößern", "Zoom In"), "plus.magnifyingglass", "+", geht: da) { s?.groesser() },
                             Posten(T("Verkleinern", "Zoom Out"), "minus.magnifyingglass", "-", geht: da) { s?.kleiner() },
                             Posten(T("Originalgröße", "Actual Size"), "1.magnifyingglass", "0", geht: da) { s?.zoome(1) },
                             Posten(T("An die Breite anpassen", "Zoom to Fit Width"), "arrow.left.and.right", "9", geht: da) { s?.breite() }, .separator(),
                             Posten(T("Zurück", "Back"), "chevron.backward", "[", geht: { s?.zurueckListe.isEmpty == false }) { s?.zurueck() },
                             Posten(T("Vor", "Forward"), "chevron.forward", "]", geht: { s?.vorListe.isEmpty == false }) { s?.vor() }, .separator(),
                             system(T("Vollbild", "Enter Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])]),
            (T("Fenster", "Window"), [system(T("Im Dock ablegen", "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
                         system(T("Zoomen", "Zoom"), #selector(NSWindow.performZoom(_:)))]),
        ]
        let haupt = NSMenu()
        for (titel, posten) in menues {
            let i = NSMenuItem(title: titel, action: nil, keyEquivalent: "")
            let n = NSMenu(title: titel)
            posten.forEach(n.addItem)
            i.submenu = n
            haupt.addItem(i)
            if n.items.first?.action == #selector(NSWindow.performMiniaturize(_:)) { NSApp.windowsMenu = n }
        }
        NSApp.mainMenu = haupt
    }
}

// Die Menüs am Zeiger.
extension Menue {
    private static func menue(_ posten: [NSMenuItem]) -> NSMenu {
        let n = NSMenu()
        posten.forEach(n.addItem)
        return n
    }

    private static func schriften(_ geht: @escaping () -> Bool, _ m: @escaping () -> Modell?) -> NSMenuItem {
        let i = NSMenuItem(title: T("Schrift", "Font"), action: nil, keyEquivalent: "")
        i.image = NSImage(systemSymbolName: "textformat", accessibilityDescription: nil)
        i.submenu = menue(Stil.schriften.map { n in
            Posten(n, "textformat", geht: geht, an: { m()?.gewaehlt?.stil.schrift == n }) { m()?.setzeStil(T("Schrift", "Font")) { $0.schrift = n } }
        })
        return i
    }

    private static func farben(_ m: Modell) -> NSMenuItem {
        let i = NSMenuItem(title: T("Farbe", "Color"), action: nil, keyEquivalent: "")
        i.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
        i.submenu = menue(Stiftfarbe.allCases.map { f in
            let p = Posten(f.name, "circle.fill", an: { m.gewaehlt?.stil.farbe == f }) { m.setzeStil(T("Farbe", "Color")) { $0.farbe = f } }
            p.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
                f.ns.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
                return true
            }
            return p
        })
        return i
    }

    static func feld(_ f: Blattflaeche, _ m: Modell) -> NSMenu {
        var posten: [NSMenuItem] = []
        let text = m.gewaehlt?.art == .text
        if text {
            posten += [Posten(T("Unterstreichen", "Underline"), "underline", "u", an: { m.gewaehlt?.stil.unterstrichen == true }) { m.schalte(T("Unterstreichen", "Underline"), \.unterstrichen) },
                       Posten(T("Fett", "Bold"), "bold", "b", an: { m.gewaehlt?.stil.fett == true }) { m.schalte(T("Fett", "Bold"), \.fett) },
                       Posten(T("Kursiv", "Italic"), "italic", "i", an: { m.gewaehlt?.stil.kursiv == true }) { m.schalte(T("Kursiv", "Italic"), \.kursiv) }, .separator()]
        }
        if text { posten.append(schriften({ true }) { m }) }
        posten.append(farben(m))
        if text { posten.append(Posten(m.zeigtFormel ? T("Als Text", "As Text") : T("Als Formel", "As Formula"), m.zeigtFormel ? "textformat" : "function") { m.schalteMathe() }) }
        posten += [.separator(),
                   Posten(T("Duplizieren", "Duplicate"), "plus.square.on.square") { m.dupliziere() },
                   Posten(T("Ausschneiden", "Cut"), "scissors", "x") { f.cut(nil) },
                   Posten(T("Kopieren", "Copy"), "doc.on.doc", "c") { f.copy(nil) }, .separator(),
                   Posten(T("Löschen", "Delete"), "trash") { m.loesche() }]
        return menue(posten)
    }

    /// Für gewählten Text und für eine Marke.
    static func marke(_ f: Blattflaeche, _ m: Modell) -> NSMenu {
        let da = { m.gewaehlt?.marke }
        var posten: [NSMenuItem] = Markenfarbe.allCases.enumerated().map { i, c in
            let p = Posten(c.name, "circle.fill", "\(i + 1)", [], an: { da()?.farbe == c }) { f.markiere(nil, c) }
            p.image = NSImage(size: NSSize(width: 18, height: 12), flipped: false) { r in
                c.tag.setFill(); r.insetBy(dx: 0, dy: 2).fill()
                return true
            }
            return p
        }
        posten += [.separator(),
                   Posten(T("Unterstreichen", "Underline"), "underline", "5", [], an: { da()?.sorte == .underline }) { f.markiere(.underline) },
                   Posten(T("Durchstreichen", "Strikethrough"), "strikethrough", "6", [], an: { da()?.sorte == .strike }) { f.markiere(.strike) },
                   Posten(T("Notiz", "Note"), "note.text", "n", []) { f.schreibeNotiz() }, .separator(),
                   Posten(T("Kopieren", "Copy"), "doc.on.doc", "c") { f.copy(nil) }]
        if da() != nil { posten.append(Posten(T("Löschen", "Delete"), "trash") { m.loesche() }) }
        return menue(posten)
    }

    static func papier(_ f: Blattflaeche, _ m: Modell, seite: Int, bei p: CGPoint) -> NSMenu {
        menue([Posten(T("Einfügen", "Paste"), "doc.on.clipboard", "v", geht: { m.kannEinfuegen(f.zwischenablage) }) { m.fuegeEin(f.zwischenablage, seite: seite, bei: p) },
               Posten(T("Neues Feld hier", "New Field Here"), "plus") { f.neuesFeld(seite: seite, bei: p) }])
    }
}
