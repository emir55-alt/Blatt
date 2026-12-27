// Testbetrieb (BLATT_TEST=1): Schritte kommen über stdin, Maus und Tasten gehen als NSEvent an das
// eigene Fenster, also durch dieselbe Trefferprüfung wie echte Eingaben. Der Zeiger bewegt sich nie.
// Antwort je Schritt: eine Zeile „STAND {json}“. Gesteuert von test.py.
import SwiftUI
import AppKit

final class Probe {
    private unowned let app: App
    private var s: Steuerung { app.steuerung! }
    private var fenster: NSWindow { app.vorn!.fenster }
    private var rest = ""
    private var trifft = ""
    private var antwort: Any = ""
    private var messer: Taktmesser?, gemessen: Any = "läuft"
    private var gehalten: (CGPoint, Int)?        // gedrückt und noch nicht losgelassen, für Bilder mitten im Ziehen

    init(_ app: App) {
        self.app = app
        FileHandle.standardInput.readabilityHandler = { [weak self] h in
            let text = String(decoding: h.availableData, as: UTF8.self)
            if text.isEmpty { h.readabilityHandler = nil }
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self?.lies(text) } }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }

    private func lies(_ text: String) {
        if text.isEmpty { app.darfWeg(); NSApp.terminate(nil) }    // Steuerung weg: nicht als Waise weiterlaufen
        rest += text
        while let i = rest.firstIndex(of: "\n") {
            let zeile = String(rest[..<i])
            rest = String(rest[rest.index(after: i)...])
            tue(zeile)
            RunLoop.main.add(Timer(timeInterval: 0.3, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.melde() } }, forMode: .common)
        }
    }

    // MARK: Ereignisse

    private func maus(_ t: NSEvent.EventType, _ p: CGPoint, _ klicks: Int, _ mod: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: p, modifierFlags: mod, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: fenster.windowNumber, context: nil, eventNumber: 0, clickCount: klicks, pressure: 1)!
    }

    /// Ein Mausgriff in Fensterkoordinaten (AppKit, unten links): drücken, in Schritten ziehen, loslassen.
    private func geste(von a: CGPoint, um d: CGVector, klicks: Int, mod: NSEvent.ModifierFlags = [], halten: Bool = false) {
        let treffer = fenster.contentView!.superview!.hitTest(a)
        let imEingabefeld = (fenster.firstResponder as? NSTextView).map { treffer?.isDescendant(of: $0) == true } ?? false
        trifft = treffer.map { String(describing: type(of: $0)) } ?? "nichts"
        for n in 1...klicks {
            let letzter = n == klicks
            // Ein Textfeld wartet beim Drücken selbst auf das Loslassen, das muss vorher in der Schlange liegen.
            if imEingabefeld { NSApp.postEvent(maus(.leftMouseUp, a, n, mod), atStart: false) }
            fenster.sendEvent(maus(.leftMouseDown, a, n, mod))
            var ende = a
            if letzter && (d.dx != 0 || d.dy != 0) {
                for i in 1...8 {
                    let f = CGFloat(i) / 8
                    ende = CGPoint(x: a.x + d.dx * f, y: a.y + d.dy * f)
                    fenster.sendEvent(maus(.leftMouseDragged, ende, n, mod))
                }
            }
            if halten && letzter { gehalten = (ende, n) }
            else if !imEingabefeld { fenster.sendEvent(maus(.leftMouseUp, ende, n, mod)) }
        }
    }

    private func imFenster(_ seite: Int, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let o = s.m.seiten.flaeche(seite).origin
        return s.flaeche.convert(CGPoint(x: o.x + x, y: o.y + y), to: nil)
    }

    private func zeige(_ r: CGRect) {
        s.flaeche.scrollToVisible(r.insetBy(dx: -60, dy: -60))
        fenster.layoutIfNeeded()
    }

    private func taste(_ teile: [String]) {
        let tabelle: [String: (String, UInt16)] = ["links": ("\u{F702}", 123), "rechts": ("\u{F703}", 124), "runter": ("\u{F701}", 125), "hoch": ("\u{F700}", 126),
                                                   "esc": ("\u{1b}", 53), "weg": ("\u{7f}", 51), "enter": ("\r", 36)]
        let (zeichen, code) = tabelle[teile[0]] ?? (teile[0], 0)
        var mod: NSEvent.ModifierFlags = []
        if teile.contains("shift") { mod.insert(.shift) }
        if teile.contains("cmd") { mod.insert(.command) }
        if code >= 123 { mod.formUnion([.function, .numericPad]) }
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mod, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: fenster.windowNumber, context: nil, characters: zeichen, charactersIgnoringModifiers: zeichen, isARepeat: false, keyCode: code)!
        fenster.sendEvent(e)
    }

    /// Ein Tastendruck, wie ihn die eingestellte Tastatur liefert. Er wird nur gebaut, nie ins System gesendet.
    private func kuerzel(_ name: String, cmd: Bool, shift: Bool) -> NSEvent {
        let zeichen = ["weg": "\u{7f}", "esc": "\u{1b}"][name] ?? name
        let quelle = CGEventSource(stateID: .privateState)     // unabhängig davon, was der Nutzer gerade drückt
        let code = (0..<128).first { c in
            let e = CGEvent(keyboardEventSource: quelle, virtualKey: CGKeyCode(c), keyDown: true)
            e?.flags = []       // sonst zählt, was der Nutzer gerade drückt
            return e.flatMap { NSEvent(cgEvent: $0) }?.charactersIgnoringModifiers == zeichen
        } ?? 0
        let e = CGEvent(keyboardEventSource: quelle, virtualKey: CGKeyCode(code), keyDown: true)!
        var f: CGEventFlags = []
        if cmd { f.insert(.maskCommand) }
        if shift { f.insert(.maskShift) }
        e.flags = f
        return NSEvent(cgEvent: e)!
    }

    private func rechtsklick(_ p: CGPoint, strg: Bool) {
        trifft = fenster.contentView!.superview!.hitTest(p).map { String(describing: type(of: $0)) } ?? "nichts"
        s.flaeche.kontextMenue = nil      // sonst nimmt `waehle` nach einem Klick ohne Menü das alte
        fenster.sendEvent(maus(strg ? .leftMouseDown : .rightMouseDown, p, 1, strg ? .control : []))
        fenster.sendEvent(maus(strg ? .leftMouseUp : .rightMouseUp, p, 1, strg ? .control : []))
    }

    // MARK: Schritte

    private func tue(_ zeile: String) {
        let t = zeile.split(separator: " ").map(String.init)
        guard let befehl = t.first else { return }
        trifft = ""; antwort = ""
        let rest = String(zeile.dropFirst(befehl.count + 1))
        switch befehl {
        case "messe":          // messe SEKUNDEN BEFEHL: misst, während der Befehl läuft. „gemessen“ holt das Ergebnis.
            gemessen = "läuft"
            messer = Taktmesser(fenster, dauer: Double(t[1])!, s: { [weak self] in self?.app.steuerung }) { [weak self] in self?.gemessen = $0; self?.messer = nil }
            tue(t.dropFirst(2).joined(separator: " "))
            return
        case "gemessen": antwort = gemessen; return
        case "oeffne": app.vorn!.oeffne(URL(fileURLWithPath: rest)); return
        case "schliessen": fenster.performClose(nil); return     // wie ⌘W, das ohne aktives Fenster ins Leere ginge
        case "beenden": NSApp.terminate(nil); return
        case "menueleiste":    // alle Titel der Menüleiste, Untermenüs eingeschlossen
            func titel(_ m: NSMenu) -> [String] { m.update(); return m.items.filter { !$0.isSeparatorItem }.flatMap { [$0.title] + ($0.submenu.map(titel) ?? []) } }
            antwort = NSApp.mainMenu.map(titel) ?? []
            return
        case "knopf":          // knopf TITEL: ein Knopf im offenen Dialog
            func knoepfe(_ v: NSView) -> [NSButton] { (v as? NSButton).map { [$0] } ?? v.subviews.flatMap(knoepfe) }
            if let b = fenster.attachedSheet?.contentView.map(knoepfe)?.first(where: { $0.title == rest }) { b.performClick(nil) } else { antwort = "kein Knopf" }
            return
        case "passwort":       // passwort TEXT: ins Feld des offenen Dialogs
            func felder(_ v: NSView) -> [NSSecureTextField] { (v as? NSSecureTextField).map { [$0] } ?? v.subviews.flatMap(felder) }
            if let f = fenster.attachedSheet?.contentView.map(felder)?.first { f.stringValue = rest } else { antwort = "kein Passwortfeld" }
            return
        case "ende": app.darfWeg(); app.steuerung?.flaeche.zwischenablage.releaseGlobally(); NSApp.terminate(nil); return
        case "fenster":
            let g = rest.split(separator: " ").compactMap { Double($0) }
            if g.count == 2 { fenster.setContentSize(NSSize(width: g[0], height: g[1])) }
            return
        case "regal": app.vorn!.regal(rest == "an"); return
        case "schritt": app.vorn!.lage.buecher.schritt(Int(rest) ?? 1); return
        case "nimm": if let b = app.vorn!.lage.buecher.gewaehlt { app.vorn!.oeffne(b.url, ab: app.vorn!.lage.buecher.vorne) }; return
        case "zu": app.vorn!.schliesse(Int(rest) ?? 0); return
        case "reiter": app.vorn!.waehle(Int(rest) ?? 0); return
        case "klick": let h = fenster.contentView!.frame.height; geste(von: CGPoint(x: Double(t[1])!, y: h - Double(t[2])!), um: .zero, klicks: 1); return
        default: break
        }
        guard app.steuerung != nil else { if befehl != "stand" { antwort = "kein Dokument" }; return }
        func z(_ i: Int) -> CGFloat { CGFloat(Double(t[i]) ?? 0) }
        func n(_ i: Int) -> Int { Int(t[i]) ?? 0 }
        let m = s.m
        switch befehl {
        case "us":             // us auf|zeichne|male X1 Y1 X2 Y2|fertig|nimm N|weg N|datei PFAD|zu
            guard t[1] != "auf" else { s.flaeche.waehleUnterschrift(); return }
            guard let u = fenster.attachedSheet as? Unterschriftfenster else { antwort = "kein Blatt"; return }
            switch t[1] {
            case "zeichne": u.wahl.zeichne()
            case "male": u.male(CGPoint(x: z(2), y: z(3)), CGPoint(x: z(4), y: z(5)))
            case "fertig": u.wahl.fertig()
            case "nimm": u.wahl.nimm(n(2))
            case "weg": u.wahl.loesche(n(2))
            case "datei": u.wahl.lies(URL(fileURLWithPath: String(rest.dropFirst(6))))
            case "zu": u.wahl.schliesse()
            default: antwort = "unbekannt"
            }
        case "kopie": s.kopiere(nach: URL(fileURLWithPath: rest))
        case "export": s.exportiere(nach: URL(fileURLWithPath: rest))
        case "stand": break
        case "zeiger":         // zeiger SEITE X Y: Zeiger auf dem Papier
            let o = m.seiten.flaeche(n(1)).origin
            s.zeiger(t[1] == "weg" ? nil : CGPoint(x: o.x + z(2), y: o.y + z(3)))
        case "leistenmodus": withAnimation(NotchAnimations.open) { s.stand.leiste = ["fuellen": .fuellen, "ansicht": .ansicht][t[1]] ?? .ruhe }
        case "liste": withAnimation(NotchAnimations.open) { s.stand.treffer = t[1] == "an" }
        case "doppelt": s.setzeDoppelt(t[1] == "an")
        case "raster": withAnimation(NotchAnimations.panelIn) { s.stand.raster = t[1] == "an" }
        case "nacht": s.nachtUm(ab: CGPoint(x: z(1), y: z(2)))
        case "geteilt": s.geteiltUm()
        case "drehblatt": s.daumen?.probe(z(1))
        case "feld":           // feld NUMMER: Klick mitten auf ein Formularfeld
            let r = m.formSicht(n(1))
            zeige(r)
            geste(von: s.flaeche.convert(CGPoint(x: r.midX, y: r.midY), to: nil), um: .zero, klicks: 1)
        case "kopiere": NSApp.sendAction(#selector(NSText.copy(_:)), to: fenster.firstResponder, from: nil)
        case "drucke": antwort = s.drucken(probe: URL(fileURLWithPath: rest))
        case "box", "halte":   // box I TEIL DX DY [KLICKS]: DX nach rechts, DY nach unten, in Bildschirmpunkten
            let k = m.kaesten[n(1)]
            zeige(m.sicht(k))
            let f = s.flaeche.wahlRahmen(k)
            let p = (Griff(rawValue: t[2])?.punkt(f) ?? CGPoint(x: f.midX, y: f.midY)).applying(m.lage(k))
            geste(von: s.flaeche.convert(p, to: nil), um: CGVector(dx: z(3), dy: -z(4)), klicks: t.count > 5 ? n(5) : 1, halten: befehl == "halte")
        case "zum":            // zum X Y: den gehaltenen Zeiger dorthin ziehen (Fensterkoordinaten von oben links)
            if let (a, klicks) = gehalten {
                let b = CGPoint(x: z(1), y: fenster.contentView!.frame.height - z(2))
                for i in 1...8 {
                    let f = CGFloat(i) / 8
                    fenster.sendEvent(maus(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), klicks, []))
                }
                gehalten = (b, klicks)
            }
        case "los":
            if let (p, klicks) = gehalten { fenster.sendEvent(maus(.leftMouseUp, p, klicks, [])); gehalten = nil }
        case "wisch":          // wisch X1 Y1 X2 Y2: Ziehen in Fensterkoordinaten von oben links (Seitenleiste)
            let h = fenster.contentView!.frame.height
            geste(von: CGPoint(x: z(1), y: h - z(2)), um: CGVector(dx: z(3) - z(1), dy: z(2) - z(4)), klicks: 1)
        case "seitenmenue":    // seitenmenue SEITE links|rechts|weg: dasselbe wie das Menü am Vorschaubild
            if t[2] == "weg" { s.flaeche.loescheSeite(n(1)) } else { s.flaeche.dreheSeite(n(1), um: t[2] == "links" ? -90 : 90) }
        case "widerruf": s.flaeche.widerrufe(vor: false)
        case "seitenzieh": m.verschiebeSeite(n(1), vor: n(2))     // wie das Ziehen in der Seitenleiste
        case "tempo":          // tempo ANZAHL: ms je Zeichen im Eingabefeld, dann je Seitensprung
            func ms(_ tun: (Int) -> Void) -> Double {
                let t0 = ProcessInfo.processInfo.systemUptime
                for i in 0..<n(1) { tun(i); CATransaction.flush() }
                return (ProcessInfo.processInfo.systemUptime - t0) * 1000 / Double(n(1))
            }
            let tv = fenster.firstResponder as? NSTextView
            antwort = tv.map { tv in [ms { _ in tv.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0)) }] } ?? [ms { s.springe($0 % m.seiten.zahl) }]
        case "rechts":         // rechts I [strg]: Rechtsklick (oder ctrl-Klick) mitten auf das Feld
            let k = m.kaesten[n(1)]
            zeige(m.sicht(k))
            let f = s.flaeche.wahlRahmen(k).applying(m.lage(k))
            rechtsklick(s.flaeche.convert(CGPoint(x: f.midX, y: f.midY), to: nil), strg: t.count > 2)
        case "rechtsbei":      // rechtsbei SEITE X Y
            let o = m.seiten.flaeche(n(1)).origin
            zeige(CGRect(x: o.x + z(2), y: o.y + z(3), width: 1, height: 1))
            rechtsklick(imFenster(n(1), z(2), z(3)), strg: false)
        case "waehle":         // waehle Titel oder Titel|Untertitel im zuletzt gebauten Menü
            var menue = s.flaeche.kontextMenue
            let pfad = String(zeile.dropFirst(7)).split(separator: "|").map(String.init)
            for (i, titel) in pfad.enumerated() {
                menue?.update()
                guard let posten = menue?.items.first(where: { $0.title == titel }), posten.isEnabled else { antwort = "gesperrt oder fehlt"; break }
                if i == pfad.count - 1 { menue?.performActionForItem(at: menue!.index(of: posten)) } else { menue = posten.submenu }
            }
        case "ablage":         // ablage TEXT: die Zwischenablage des Testbetriebs füllen
            s.flaeche.zwischenablage.clearContents()
            s.flaeche.zwischenablage.setString(String(zeile.dropFirst(7)), forType: .string)
        case "marke":          // marke STELLE [LÄNGE]: Schreibmarke im Eingabefeld
            (fenster.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: n(1), length: t.count > 2 ? n(2) : 0))
        case "bei":            // bei SEITE X Y [KLICKS]: Klick in Seitenpunkten
            let o = m.seiten.flaeche(n(1)).origin
            zeige(CGRect(x: o.x + z(2), y: o.y + z(3), width: 1, height: 1))
            geste(von: imFenster(n(1), z(2), z(3)), um: .zero, klicks: t.count > 4 ? n(4) : 1)
        case "zieh":           // zieh SEITE X1 Y1 X2 Y2 [shift]
            let o = m.seiten.flaeche(n(1)).origin
            zeige(CGRect(x: o.x + min(z(2), z(4)), y: o.y + min(z(3), z(5)), width: abs(z(4) - z(2)), height: abs(z(5) - z(3))))
            let a = imFenster(n(1), z(2), z(3)), b = imFenster(n(1), z(4), z(5))
            geste(von: a, um: CGVector(dx: b.x - a.x, dy: b.y - a.y), klicks: 1, mod: t.count > 6 ? .shift : [])
        case "taste": taste(Array(t.dropFirst()))
        case "tippe":
            if let tv = fenster.firstResponder as? NSTextView {
                tv.insertText(String(zeile.dropFirst(6)).replacingOccurrences(of: "\\n", with: "\n"), replacementRange: NSRange(location: NSNotFound, length: 0))
            } else { antwort = "kein Eingabefeld" }
        case "menue":          // menue TASTE [shift] [cmd]: wie ein Tastenkürzel durch die Menüleiste
            let e = kuerzel(t[1], cmd: t.contains("cmd"), shift: t.contains("shift"))
            antwort = NSApp.mainMenu!.performKeyEquivalent(with: e)
        case "zoom": s.zoome(z(1))
        case "rolle":          // rolle TEMPO: nur in „messe“, Punkte je Sekunde, am Ende kehrt es um
            var v = z(1)
            messer?.schritt = { [unowned s] dt in
                let c = s.rolle.contentView, y = c.bounds.minY
                c.scroll(to: CGPoint(x: c.bounds.minX, y: y + v * min(dt, 0.05)))
                if abs(c.bounds.minY - y) < 0.01 { v = -v }
                s.rolle.reflectScrolledClipView(c)
            }
        case "zoomfahrt":      // zoomfahrt BIS: nur in „messe“, wie zwei Finger, eine Sekunde hin
            let ab = s.rolle.magnification, bis = z(1), mitte = CGPoint(x: s.rolle.contentView.bounds.midX, y: s.rolle.contentView.bounds.midY)
            var t0 = 0.0
            messer?.schritt = { [unowned s] dt in
                guard t0 < 1 else { return }
                t0 = min(1, t0 + min(dt, 0.05))
                s.rolle.setMagnification(ab + (bis - ab) * t0, centeredAt: mitte)
                if t0 == 1 { NotificationCenter.default.post(name: NSScrollView.didEndLiveMagnifyNotification, object: s.rolle) }
            }
        case "notizen": withAnimation(NotchAnimations.panelIn) { s.stand.zeigtMarken = t[1] == "an" }
        case "heft": Markenliste.nachHeft(s)
        case "zeige": s.zeige(Markenliste.baue(s.m)[Int(z(1))])
        case "waehlebar": s.flaeche.m.textGewaehlt = s.flaeche.textwahl != nil        // wie nach dem Loslassen der Maus
        case "seite": s.springe(n(1))
        case "suche":          // suche TEXT: wie im Suchfeld getippt
            if !m.sucheOffen { s.flaeche.oeffneSuche() }
            s.flaeche.suche(rest)
        case "zurueck": s.zurueck()
        case "vor": s.vor()
        case "textwahl":       // textwahl SEITE X1 Y1 X2 Y2: Ziehen, und was ⌘C daraus macht
            s.flaeche.start = CGPoint(x: m.seiten.flaeche(n(1)).minX + z(2), y: m.seiten.flaeche(n(1)).minY + z(3))
            s.flaeche.waehleText(von: n(1), bis: CGPoint(x: m.seiten.flaeche(n(1)).minX + z(4), y: m.seiten.flaeche(n(1)).minY + z(5)))
            antwort = s.flaeche.textwahlText ?? ""
        case "miss":           // miss TEXT: Dauer einer Suche in ms
            let t0 = ProcessInfo.processInfo.systemUptime
            s.flaeche.suche(rest)
            antwort = (ProcessInfo.processInfo.systemUptime - t0) * 1000
        case "stil":           // stil schrift|groesse|farbe WERT
            let wert = t.dropFirst(2).joined(separator: " ")
            switch t[1] {
            case "schrift": m.setzeStil("Schrift") { $0.schrift = wert }
            case "farbe": m.setzeStil("Farbe") { $0.farbe = Stiftfarbe(rawValue: wert) ?? .schwarz }
            default: s.groesseSchritt(Int(wert) ?? 1)
            }
        case "drehe":          // drehe SEITE GRAD: nur im Speicher, prüft die Abbildung
            m.seiten.drehe(n(1), um: n(2))
            s.flaeche.baueSeiten()
            s.flaeche.aktualisiere()
            m.drehstand += 1
        default: antwort = "unbekannt"
        }
    }

    private func menuepunkte() -> [[Any]] {
        guard let menue = s.flaeche.kontextMenue else { return [] }
        menue.update()
        return menue.items.filter { !$0.isSeparatorItem }.map { [$0.title, $0.state == .on, $0.isEnabled, $0.keyEquivalent] }
    }

    /// Alle offenen Fenster: Datei und ob etwas ungesichert ist.
    private var alle: [[Any]] { app.vorn!.lage.reiter.map { [$0.m.url.lastPathComponent, $0.m.geaendert, dialog] } }

    private var dialog: [String] {
        func texte(_ v: NSView) -> [String] { (v as? NSTextField).map { $0 is NSSecureTextField ? [] : [$0.stringValue] } ?? v.subviews.flatMap(texte) }     // das Passwort gehört in keine Ausgabe
        return fenster.attachedSheet?.contentView.map(texte)?.filter { !$0.isEmpty } ?? []
    }

    private func melde() {
        guard app.steuerung != nil else {
            let leer: [String: Any] = ["datei": "", "dialog": dialog, "regal": app.vorn!.lage.regal, "antwort": antwort, "fenster": fenster.windowNumber, "alle": alle]
            print("STAND " + String(decoding: try! JSONSerialization.data(withJSONObject: leer), as: UTF8.self))
            fflush(stdout)
            return
        }
        let m = s.m
        let kaesten: [[String: Any]] = m.kaesten.map { k in
            let r = m.sicht(k), o = m.seiten.flaeche(k.seite).origin
            var d: [String: Any] = ["nm": m.nm(k.id), "art": k.name, "seite": k.seite, "x": r.minX - o.x, "y": r.minY - o.y, "w": r.width, "h": r.height,
                                    "groesse": k.stil.groesse, "schrift": k.stil.schrift, "farbe": k.stil.farbe.rawValue, "text": k.text, "fest": k.festeBreite,
                                    "fett": k.stil.fett, "kursiv": k.stil.kursiv, "unter": k.stil.unterstrichen, "mathe": k.mathe.rawValue,
                                    "pdf": [k.rahmen.minX, k.rahmen.minY, k.rahmen.width, k.rahmen.height]]
            d["dreh"] = k.dreh ?? 0
            if k.art == .text { d["zeilen"] = Satz.zeilen(k.inhalt, breite: r.width); d["formeln"] = Satz.formeln(k.inhalt).count }
            if case .strich(let p) = k.art { d["punkte"] = p.count }
            if let k = k.marke { d["marke"] = [k.sorte.rawValue, k.farbe.rawValue, k.zeilen.count, k.auszug] }
            return d
        }
        func liste(_ r: CGRect) -> [CGFloat] { [r.minX, r.minY, r.width, r.height] }
        let clip = s.rolle.contentView
        let karte = clip.convert(clip.bounds, to: nil)
        let stand: [String: Any] = ["datei": m.url.path, "dialog": dialog, "meldung": m.meldung ?? "", "ausschnitt": liste(s.flaeche.convert(clip.bounds, from: clip)),
                                    "karte": liste(CGRect(x: karte.minX, y: fenster.contentView!.frame.height - karte.maxY, width: karte.width, height: karte.height)),
                                    "blaetter": (0..<m.seiten.zahl).map { liste(m.seiten.flaeche($0)) },
                                    "seiten": m.blaetter.map { [$0.id, $0.dreh] }, "seitenwahl": m.seitenWahl ?? -1,
                                    "punkteRot": (0..<m.seiten.zahl).filter { m.geaendert(seite: $0) },
                                    "rolltMit": s.flaeche.rolltMit,
                                    "menue": menuepunkte(),
                                    "gesetzt": ((fenster.firstResponder as? NSTextView)?.layoutManager as? SatzLayout)?.gesetzt.count ?? -1,
                                    "wahl": m.index(m.wahl) ?? -1, "tippt": fenster.firstResponder is NSTextView, "schreibt": s.flaeche.schreibt,
                                    "modus": m.werkzeug.rawValue, "zoom": s.rolle.magnification, "geaendert": m.geaendert, "seite": m.seite,
                                    "vorgabe": [m.vorgabe.schrift, m.vorgabe.groesse, m.vorgabe.farbe.rawValue], "trifft": trifft, "antwort": antwort,
                                    "fenster": fenster.windowNumber, "alle": alle, "kaesten": kaesten,
                                    "us": (fenster.attachedSheet as? Unterschriftfenster).map { [$0.windowNumber, $0.wahl.liste.count] } ?? [],
                                    "textwahl": s.flaeche.textwahl?.string ?? "", "zwischen": s.flaeche.zwischenablage.string(forType: .string) ?? "",
                                    "textGewaehlt": m.textGewaehlt, "markenliste": Markenliste.baue(m).map { [$0.auszug, $0.notiz, $0.abschnitt ?? "", $0.farbe.rawValue, $0.seite] }, "fremde": m.fremde.count,
                                    "rand": s.flaeche.notizen.lagen.compactMap { l in m.index(l.id).map { i -> [Any] in
                                        let o = m.seiten.flaeche(m.kaesten[i].seite).origin
                                        return [m.nm(l.id), l.zeichen, l.rahmen.minX - o.x, l.rahmen.minY - o.y, l.rahmen.width, l.rahmen.height] } }, "suche": [m.sucheOffen, m.suchtext, m.trefferNr, m.trefferZahl],
                                    "liest": m.liest, "scans": m.scans, "buecher": app.vorn!.lage.buecher.liste.map(\.url.lastPathComponent), "verzeichnis": m.verzeichnis?.pages.count ?? 0, "kapitel": m.verzeichnis?.outline.count ?? 0,
                                    "druckseite": m.druckseite(m.seite) ?? "", "geoeffnet": s.geoeffnet, "verlauf": [s.zurueckListe.count, s.vorListe.count],
                                    "bilder": s.flaeche.seitenAnsichten.reduce(0) { $0 + $1.bytes }, "gezeichnet": s.flaeche.zeichner.gezeichnet,
                                    "altePapiere": s.flaeche.papier.subviews.count - s.flaeche.seitenAnsichten.count { $0.superview != nil },
                                    "formular": m.formular.map { [$0.name, $0.type, m.werte[$0.name] ?? ""] }]
        let daten = try! JSONSerialization.data(withJSONObject: stand)
        print("STAND " + String(decoding: daten, as: UTF8.self))
        fflush(stdout)
    }
}
