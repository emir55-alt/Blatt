// Unterschrift: die Tinte (aus Strichen oder einem Foto), die gesicherten Unterschriften und das Blatt,
// auf dem man eine wählt oder neu anlegt. Gespeichert wird nur die Deckkraft, die Farbe kommt beim Zeichnen.
import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Tinte {
    private static var bilder: [Stiftfarbe: [Data: CGImage]] = [:]

    static func bild(_ daten: Data, _ farbe: Stiftfarbe) -> CGImage? {
        if let b = bilder[farbe]?[daten] { return b }
        guard let q = CGImageSourceCreateWithData(daten as CFData, nil), let m = CGImageSourceCreateImageAtIndex(q, 0, nil),
              let c = flaeche(m.width, m.height) else { return nil }
        let r = CGRect(x: 0, y: 0, width: m.width, height: m.height)
        c.draw(m, in: r)
        c.setBlendMode(.sourceIn)
        c.setFillColor(farbe.ns.cgColor)
        c.fill(r)
        let b = c.makeImage()
        bilder[farbe, default: [:]][daten] = b
        return b
    }

    static func flaeche(_ b: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: b, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Schneidet auf die Tinte zu, höchstens 1000 Pixel. `a`: Deckkraft je Pixel, oberste Zeile zuerst.
    static func schneide(_ a: [UInt8], _ b: Int, _ h: Int) -> Data? {
        var spalten = [Int](repeating: 0, count: b), zeilen = [Int](repeating: 0, count: h)
        for y in 0..<h { for x in 0..<b where a[y * b + x] > 127 { spalten[x] += 1; zeilen[y] += 1 } }
        // Ein einzelner Punkt in einer Zeile ist Rauschen.
        guard let x0 = spalten.firstIndex(where: { $0 > 1 }), let x1 = spalten.lastIndex(where: { $0 > 1 }),
              let y0 = zeilen.firstIndex(where: { $0 > 1 }), let y1 = zeilen.lastIndex(where: { $0 > 1 }) else { return nil }
        let l = max(0, x0 - 6), o = max(0, y0 - 6), w = min(b, x1 + 7) - l, hh = min(h, y1 + 7) - o
        var roh = [UInt8](repeating: 0, count: w * hh * 4)
        for y in 0..<hh { for x in 0..<w { roh[(y * w + x) * 4 + 3] = a[(y + o) * b + x + l] } }
        guard let geber = CGDataProvider(data: Data(roh) as CFData),
              let ganz = CGImage(width: w, height: hh, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: geber,
                                 decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let f = min(1, 1000 / CGFloat(max(w, hh)))
        let zb = max(1, Int(CGFloat(w) * f)), zh = max(1, Int(CGFloat(hh) * f))
        guard let c = flaeche(zb, zh) else { return nil }
        c.interpolationQuality = .high
        c.draw(ganz, in: CGRect(x: 0, y: 0, width: zb, height: zh))
        let png = NSMutableData()
        guard let m = c.makeImage(), let ziel = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(ziel, m, nil)
        return CGImageDestinationFinalize(ziel) ? png as Data : nil
    }

    /// Ein Foto oder Scan: Die Papierfarbe wird am Rand geschätzt (je Ecke, gegen schiefes Licht),
    /// was dunkler ist, wird weich deckend.
    static func ausBild(_ daten: Data) -> Data? {
        let wie = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                   kCGImageSourceThumbnailMaxPixelSize: 2000] as CFDictionary
        guard let q = CGImageSourceCreateWithData(daten as CFData, nil), let m = CGImageSourceCreateThumbnailAtIndex(q, 0, wie) else { return nil }
        let b = m.width, h = m.height
        guard b > 20, h > 20 else { return nil }
        var grau = [UInt8](repeating: 255, count: b * h)
        let gemalt = grau.withUnsafeMutableBytes { z -> Bool in
            guard let c = CGContext(data: z.baseAddress, width: b, height: h, bitsPerComponent: 8, bytesPerRow: b,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.draw(m, in: CGRect(x: 0, y: 0, width: b, height: h))      // Durchsichtiges bleibt weiß
            return true
        }
        guard gemalt else { return nil }
        let rand = max(4, min(b, h) / 25)
        var ecken = [[Int]](repeating: [Int](repeating: 0, count: 256), count: 4)
        for y in 0..<h {
            for x in 0..<b where x < rand || x >= b - rand || y < rand || y >= h - rand {
                ecken[(y * 2 / h) * 2 + x * 2 / b][Int(grau[y * b + x])] += 1
            }
        }
        func mitte(_ h: [Int]) -> Float {
            var rest = h.reduce(0, +) / 2
            return Float(h.firstIndex { rest -= $0; return rest < 0 } ?? 255)
        }
        let p = ecken.map(mitte)
        var dunkel = [Float](repeating: 0, count: b * h)
        var stufen = [Int](repeating: 0, count: 101)
        for y in 0..<h {
            let v = Float(y) / Float(h - 1)
            let links = p[0] + (p[2] - p[0]) * v, rechts = p[1] + (p[3] - p[1]) * v
            for x in 0..<b {
                let papier = max(1, links + (rechts - links) * Float(x) / Float(b - 1))
                let d = max(0, (papier - Float(grau[y * b + x])) / papier)
                dunkel[y * b + x] = d
                if d > 0.12 { stufen[min(100, Int(d * 100))] += 1 }
            }
        }
        let viele = stufen.reduce(0, +)
        guard viele > 20 else { return nil }
        var rest = viele / 20      // die kräftigsten 5 % geben an, wie dunkel diese Tinte ist
        let stark = Float(stufen.indices.reversed().first { rest -= stufen[$0]; return rest < 0 } ?? 50) / 100
        let ab = max(0.1, stark * 0.25), bis = max(ab + 0.08, stark * 0.7)
        return schneide(dunkel.map { d in
            let t = max(0, min(1, (d - ab) / (bis - ab)))
            return UInt8(t * t * (3 - 2 * t) * 255)
        }, b, h)
    }
}

/// Die gesicherten Unterschriften, nur für den Besitzer lesbar.
enum Unterschriften {
    static var ordner: URL {
        testbetrieb ? FileManager.default.temporaryDirectory.appendingPathComponent("blatt-test-unterschriften")
                    : URL.applicationSupportDirectory.appendingPathComponent("Blatt/Unterschriften")
    }

    static func alle() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent > $1.lastPathComponent }     // neueste zuerst
    }

    static func sichere(_ daten: Data) -> Bool {
        let f = FileManager.default
        do {
            try f.createDirectory(at: ordner, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try f.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ordner.path)
        } catch { return false }
        let name = String(format: "%013.0f-%@.png", Date().timeIntervalSince1970 * 1000, String(UUID().uuidString.prefix(4)))
        return f.createFile(atPath: ordner.appendingPathComponent(name).path, contents: daten, attributes: [.posixPermissions: 0o600])
    }
}

/// Zeichnen mit dem Finger auf dem Trackpad (wie in der Vorschau) oder durch Ziehen mit der Maus.
/// Solange der Finger zeichnet, steht der Zeiger still und ist versteckt: `lasse()` auf jedem Weg hinaus.
final class Zeichenfeld: NSView {
    private(set) var striche: [[CGPoint]] = [] { didSet { needsDisplay = true } }
    private(set) var gefangen = false
    var farbe = NSColor.black
    private var finger: (NSCopying & NSObjectProtocol)?
    private var start: CGPoint?
    private var zieht = false
    private var waechter: [NSObjectProtocol] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = [.indirect]
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { testbetrieb }

    func leere() { lasse(); striche = [] }

    private func fange() {
        guard !gefangen else { return }
        // Im Testbetrieb bleibt der Zeiger des Nutzers, wie er ist.
        if !testbetrieb {
            guard CGAssociateMouseAndMouseCursorPosition(0) == .success else { return }
            NSCursor.hide()
        }
        gefangen = true
        let z = NotificationCenter.default
        waechter = [(NSApplication.didResignActiveNotification, nil), (NSWindow.didResignKeyNotification, window as AnyObject?)].map { name, von in
            z.addObserver(forName: name, object: von, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.lasse() } }
        }
        needsDisplay = true
    }

    func lasse() {
        guard gefangen else { return }
        gefangen = false
        finger = nil
        if !testbetrieb { CGAssociateMouseAndMouseCursorPosition(1); NSCursor.unhide() }
        waechter.forEach(NotificationCenter.default.removeObserver)
        waechter = []
        needsDisplay = true
    }

    override func viewWillMove(toWindow w: NSWindow?) { if w == nil { lasse() }; super.viewWillMove(toWindow: w) }

    private func dazu(_ p: CGPoint) {
        guard let q = striche.last?.last, hypot(p.x - q.x, p.y - q.y) >= 1.5 else { return }
        striche[striche.count - 1].append(p)
    }

    /// Die Fläche des Trackpads, in ihrem Seitenverhältnis in das Feld gelegt.
    private func stelle(_ t: NSTouch) -> CGPoint {
        let g = t.deviceSize, f = min(bounds.width / max(1, g.width), bounds.height / max(1, g.height))
        let b = g.width * f, h = g.height * f
        return CGPoint(x: (bounds.width - b) / 2 + t.normalizedPosition.x * b, y: (bounds.height - h) / 2 + (1 - t.normalizedPosition.y) * h)
    }

    override func touchesBegan(with e: NSEvent) {
        guard gefangen, finger == nil, let t = e.touches(matching: .began, in: self).first else { return }
        finger = t.identity
        striche.append([stelle(t)])
    }
    override func touchesMoved(with e: NSEvent) {
        if let t = e.touches(matching: .moved, in: self).first(where: { $0.identity.isEqual(finger) }) { dazu(stelle(t)) }
    }
    override func touchesEnded(with e: NSEvent) {
        if e.touches(matching: [.ended, .cancelled], in: self).contains(where: { $0.identity.isEqual(finger) }) { finger = nil }
    }
    override func touchesCancelled(with e: NSEvent) { touchesEnded(with: e) }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        guard !gefangen else { return }         // Tippen aufs Trackpad setzt Punkte, es klickt nicht
        start = convert(e.locationInWindow, from: nil); zieht = false
    }
    override func mouseDragged(with e: NSEvent) {
        guard !gefangen, let a = start else { return }
        let p = convert(e.locationInWindow, from: nil)
        if !zieht {
            guard hypot(p.x - a.x, p.y - a.y) > 2 else { return }
            zieht = true
            striche.append([a])
        }
        dazu(p)
    }
    /// Ein Klick ohne Ziehen beginnt das Zeichnen mit dem Finger.
    override func mouseUp(with e: NSEvent) {
        if start != nil && !zieht && !gefangen { fange() }
        start = nil
    }

    private func male(_ farbe: NSColor) {
        farbe.setStroke(); farbe.setFill()
        for s in striche {
            guard let a = s.first else { continue }
            if s.count < 2 { NSBezierPath(ovalIn: CGRect(x: a.x - 2, y: a.y - 2, width: 4, height: 4)).fill(); continue }
            // Weich: von Mitte zu Mitte, die Punkte selbst ziehen die Kurve.
            let p = NSBezierPath()
            p.move(to: a)
            for i in 1..<s.count - 1 {
                p.curve(to: CGPoint(x: (s[i].x + s[i + 1].x) / 2, y: (s[i].y + s[i + 1].y) / 2), controlPoint: s[i])
            }
            p.line(to: s[s.count - 1])
            p.lineWidth = 3.2; p.lineCapStyle = .round; p.lineJoinStyle = .round
            p.stroke()
        }
    }

    override func draw(_ r: NSRect) {
        NSColor.white.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        NSColor(white: 0.82, alpha: 1).setFill()
        CGRect(x: 36, y: bounds.height * 0.72, width: bounds.width - 72, height: 1).fill()
        male(farbe)
        let hinweis = gefangen ? T("Mit dem Finger schreiben. Eine Taste beendet, Return übernimmt.", "Write with your finger. Any key stops, Return accepts.")
                               : striche.isEmpty ? T("Klicken und mit dem Finger schreiben, oder mit der Maus ziehen.", "Click and write with your finger, or drag with the mouse.") : ""
        let merkmale: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 0.45, alpha: 1)]
        let breite = (hinweis as NSString).size(withAttributes: merkmale).width
        (hinweis as NSString).draw(at: CGPoint(x: (bounds.width - breite) / 2, y: bounds.height - 26), withAttributes: merkmale)
    }

    func maske() -> Data? {
        let b = Int(bounds.width) * 2, h = Int(bounds.height) * 2
        guard b > 0, h > 0, let c = Tinte.flaeche(b, h) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 2, y: -2)
        let vorher = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        male(.black)
        NSGraphicsContext.current = vorher
        guard let d = c.data else { return nil }
        let roh = d.assumingMemoryBound(to: UInt8.self), schritt = c.bytesPerRow
        var a = [UInt8](repeating: 0, count: b * h)
        for y in 0..<h { for x in 0..<b { a[y * b + x] = roh[y * schritt + x * 4 + 3] } }
        return Tinte.schneide(a, b, h)
    }
}

private struct Feldhalter: NSViewRepresentable {
    let feld: Zeichenfeld
    func makeNSView(context: Context) -> Zeichenfeld { feld }
    func updateNSView(_ v: Zeichenfeld, context: Context) {}
}

@Observable final class Unterschriftwahl {
    struct Eintrag: Identifiable { let id: URL; let daten: Data }
    var liste: [Eintrag] = []
    var zeichnet = false
    var fehler: String?
    @ObservationIgnored let feld = Zeichenfeld(frame: .zero)
    @ObservationIgnored var fertigMit: (Data?) -> Void = { _ in }
    @ObservationIgnored var bildWaehlen: () -> Void = {}
    @ObservationIgnored var vomTelefon: () -> Void = {}

    init() { lade() }
    func lade() { liste = Unterschriften.alle().compactMap { u in (try? Data(contentsOf: u)).map { Eintrag(id: u, daten: $0) } } }
    func zeichne() { fehler = nil; feld.leere(); zeichnet = true }
    func zurueck() { feld.leere(); zeichnet = false }
    func schliesse() { feld.lasse(); fertigMit(nil) }
    func nimm(_ i: Int) { if liste.indices.contains(i) { fertigMit(liste[i].daten) } }
    func loesche(_ i: Int) {
        guard liste.indices.contains(i) else { return }
        try? FileManager.default.removeItem(at: liste[i].id)
        lade()
    }
    private func behalte(_ daten: Data) {
        guard Unterschriften.sichere(daten) else { fehler = T("Die Unterschrift ließ sich nicht sichern.", "The signature couldn’t be saved."); return }
        fertigMit(daten)
    }
    func fertig() {
        feld.lasse()
        guard zeichnet, let d = feld.maske() else { fehler = T("Noch nichts gezeichnet.", "Nothing drawn yet."); return }
        behalte(d)
    }
    func lies(_ url: URL) { lies(bild: try? Data(contentsOf: url)) }
    func lies(bild: Data?) {
        feld.lasse()
        guard let bild, let d = Tinte.ausBild(bild) else { fehler = T("Auf dem Bild ist keine Unterschrift zu erkennen.", "No signature found in the image."); return }
        behalte(d)
    }
}

private struct Unterschriftansicht: View {
    let w: Unterschriftwahl

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(T("Unterschrift", "Signature")).font(.system(size: 20, weight: .semibold))
            Group {
                if w.zeichnet {
                    Feldhalter(feld: w.feld)
                } else if w.liste.isEmpty {
                    Text(T("Noch keine Unterschrift gesichert.\nZeichne eine oder zieh ein Foto hierher.", "No signature saved yet.\nDraw one or drag a photo here."))
                        .font(NotchType.subtitle).foregroundStyle(NotchInk.tertiary).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Farbe.erhaben, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    ScrollView(.vertical) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                            ForEach(Array(w.liste.enumerated()), id: \.element.id) { i, e in karte(i, e) }
                        }
                    }
                    .scrollIndicators(.never)
                }
            }
            .frame(width: 520, height: 330)
            Text(w.fehler ?? " ").font(NotchType.subtitle).foregroundStyle(Farbe.fehler)
            HStack(spacing: 8) {
                if w.zeichnet {
                    knopf(T("Zurück", "Back"), w.zurueck)
                    Spacer()
                    knopf(T("Neu", "Clear"), w.zeichne)
                    knopf(T("Fertig", "Done"), w.fertig)
                } else {
                    knopf(T("Zeichnen", "Draw"), w.zeichne)
                    knopf(T("Aus Bild …", "From Image…"), w.bildWaehlen)
                    knopf(T("Vom iPhone", "From iPhone"), w.vomTelefon)
                    Spacer()
                    knopf(T("Abbrechen", "Cancel"), w.schliesse)
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 470, alignment: .top)
        .background(Farbe.karte)
        .foregroundStyle(Farbe.tinte)
        .allowsWindowActivationEvents(testbetrieb ? true : nil)
    }

    private func knopf(_ titel: String, _ tun: @escaping () -> Void) -> some View {
        Button(titel, action: tun).buttonStyle(NotchPillButtonStyle())
    }

    private func karte(_ i: Int, _ e: Unterschriftwahl.Eintrag) -> some View {
        Button { w.nimm(i) } label: {
            Group {
                if let b = Tinte.bild(e.daten, .schwarz) { Image(decorative: b, scale: 1).resizable().scaledToFit() }
            }
            .padding(14)
            .frame(maxWidth: .infinity).frame(height: 100)
            .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.97))
        .accessibilityLabel("\(T("Unterschrift", "Signature")) \(i + 1)")
        .overlay(alignment: .topTrailing) {
            CircleIconButton(system: "trash", label: T("Unterschrift löschen", "Delete signature"), size: 26, symbolSize: 11, tint: .black) { w.loesche(i) }.padding(4)
        }
    }
}

/// Nimmt Bilder an: hineingezogen oder von der Kamera des iPhones.
private final class Bildablage: NSView, NSServicesMenuRequestor {
    var bild: (Data?) -> Void = { _ in }
    override var acceptsFirstResponder: Bool { true }

    private func daten(_ brett: NSPasteboard) -> Data? {
        let nur: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]
        if let u = (brett.readObjects(forClasses: [NSURL.self], options: nur) as? [URL])?.first { return try? Data(contentsOf: u) }
        if let t = brett.availableType(from: NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) }) { return brett.data(forType: t) }
        return NSImage(pasteboard: brett)?.tiffRepresentation
    }
    override func draggingEntered(_ z: NSDraggingInfo) -> NSDragOperation { daten(z.draggingPasteboard) == nil ? [] : .copy }
    override func performDragOperation(_ z: NSDraggingInfo) -> Bool {
        guard let d = daten(z.draggingPasteboard) else { return false }
        DispatchQueue.main.async { self.bild(d) }
        return true
    }

    override func validRequestor(forSendType s: NSPasteboard.PasteboardType?, returnType r: NSPasteboard.PasteboardType?) -> Any? {
        if s == nil, let r, NSImage.imageTypes.contains(r.rawValue) { return self }
        return super.validRequestor(forSendType: s, returnType: r)
    }
    func readSelection(from brett: NSPasteboard) -> Bool {
        guard let d = daten(brett) else { return false }
        DispatchQueue.main.async { self.bild(d) }
        return true
    }
}

final class Unterschriftfenster: NSPanel {
    let wahl = Unterschriftwahl()

    override var canBecomeKey: Bool { true }

    static func zeige(an fenster: NSWindow, dann: @escaping (Data) -> Void) {
        let f = Unterschriftfenster(contentRect: NSRect(x: 0, y: 0, width: 560, height: 470), styleMask: [.titled], backing: .buffered, defer: false)
        f.isReleasedWhenClosed = false
        let ablage = Bildablage(frame: NSRect(x: 0, y: 0, width: 560, height: 470))
        let inhalt = NSHostingView(rootView: Unterschriftansicht(w: f.wahl))
        inhalt.frame = ablage.bounds
        ablage.addSubview(inhalt)
        ablage.registerForDraggedTypes([.fileURL, .png, .tiff])
        f.contentView = ablage
        let w = f.wahl
        w.feld.farbe = .black
        ablage.bild = { [weak w] in w?.lies(bild: $0) }
        w.fertigMit = { [weak f, weak fenster] d in
            guard let f, let fenster else { return }
            f.wahl.feld.lasse()
            fenster.endSheet(f)
            if let d { dann(d) }
        }
        w.bildWaehlen = { [weak f] in
            guard let f else { return }
            let p = NSOpenPanel()
            p.allowedContentTypes = [.image]
            p.beginSheetModal(for: f) { r in
                p.orderOut(nil)
                if r == .OK, let u = p.url { DispatchQueue.main.async { f.wahl.lies(u) } }
            }
        }
        w.vomTelefon = { [weak f, weak ablage] in
            guard let f, let ablage, let e = NSApp.currentEvent else { return }
            f.makeFirstResponder(ablage)
            let menue = NSMenu()
            let posten = NSMenuItem()
            posten.identifier = NSMenuItem.importFromDeviceIdentifier
            menue.addItem(posten)
            NSMenu.popUpContextMenu(menue, with: e, for: ablage)
        }
        fenster.beginSheet(f)
    }

    /// Tasten: Beim Fingerzeichnen beendet jede, Return übernimmt. Sonst geht Esc einen Schritt zurück.
    override func sendEvent(_ e: NSEvent) {
        guard e.type == .keyDown else { super.sendEvent(e); return }
        let enter = e.keyCode == 36 || e.keyCode == 76
        if wahl.feld.gefangen {
            wahl.feld.lasse()
            if enter { wahl.fertig() }
        } else if e.keyCode == 53 {
            if wahl.zeichnet { wahl.zurueck() } else { wahl.schliesse() }
        } else if enter && wahl.zeichnet {
            wahl.fertig()
        } else {
            super.sendEvent(e)
        }
    }

    /// Nur für den Test: ein Zug mit der Maus im Zeichenfeld, Punkte von dessen linker oberer Ecke.
    func male(_ a: CGPoint, _ b: CGPoint) {
        func ereignis(_ t: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: wahl.feld.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        sendEvent(ereignis(.leftMouseDown, a))
        for i in 1...12 {
            let f = CGFloat(i) / 12
            sendEvent(ereignis(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f + 18 * sin(f * 9))))
        }
        sendEvent(ereignis(.leftMouseUp, b))
    }
}
