// Liest Scans mit Apples Texterkennung (Vision), alles auf dem Mac. Aus den Wörtern entsteht ein PDF nur mit
// unsichtbarem Text an denselben Stellen: Suche, Auswahl und Marken arbeiten damit wie mit echtem Text.
import Foundation
import PDFKit
import Vision
import CryptoKit

nonisolated enum Texterkennung {
    /// Ein Wort und sein Rahmen in der Seite, wie man sie sieht, y nach oben, 0 bis 1.
    struct Wort: Codable, Sendable { let t: String, r: CGRect }

    /// So wenige Buchstaben hat nur ein Scan oder ein leeres Blatt.
    static func istScan(_ text: String) -> Bool { text.unicodeScalars.lazy.filter(CharacterSet.alphanumerics.contains).prefix(20).count < 20 }

    static let lager = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(testbetrieb ? "local.blatt.test/schrift" : "local.blatt.app/schrift")

    /// Der erkannte Text dieser Seiten als PDF, eine Seite je `ids`. `merken`: nicht für Dateien mit Passwort.
    static func lies(_ dok: CGPDFDocument, _ ids: [Int], merken: Bool) -> Data? {
        let aus = NSMutableData()
        guard let ziel = CGDataConsumer(data: aus), let k = CGContext(consumer: ziel, mediaBox: nil, nil) else { return nil }
        for id in ids {
            guard !Task.isCancelled, let s = dok.page(at: id + 1) else { return nil }
            autoreleasepool { schreibe(woerter(s, merken: merken), s, in: k) }
        }
        k.closePDF()
        // Die Drehung kennt der Zeichenkontext nicht, sie kommt danach an die Seite.
        guard let pdf = PDFDocument(data: aus as Data) else { return nil }
        for (n, id) in ids.enumerated() { pdf.page(at: n)?.rotation = Int(dok.page(at: id + 1)!.rotationAngle) }
        return pdf.dataRepresentation()
    }

    /// Dasselbe neben dem Hauptthread, dazu das Verzeichnis davon. `daten`: die Datei, sie wird nur gelesen.
    static func lies(_ daten: Data, pfad: URL, _ ids: [Int], passwort: String?) async -> (Data, Verzeichnis)? {
        await Task.detached(priority: .utility) {
            func oeffne(_ d: Data) -> CGPDFDocument? { CGDataProvider(data: d as CFData).flatMap(CGPDFDocument.init) }
            var dok = oeffne(daten)
            // Wie PDFKit nimmt auch CoreGraphics manche Umlaut-Passwörter nicht.
            if let d = dok, !d.isUnlocked, let passwort, !d.unlockWithPassword(passwort) {
                dok = (try? Kern.klartext(pfad, passwort: passwort)).flatMap(oeffne)
            }
            guard let dok, dok.isUnlocked,
                  let pdf = lies(dok, ids, merken: passwort == nil),
                  let v = await Verzeichnis.lies(pdf), v.pages.count == ids.count else { return nil }
            return (pdf, v)
        }.value
    }

    /// Von der Seite, wie man sie sieht (0 bis 1, y nach oben), zu PDF-Punkten.
    private static func lage(_ s: CGPDFPage) -> (CGAffineTransform, CGSize) {
        let b = s.getBoxRect(.cropBox), quer = (Int(s.rotationAngle) % 180) != 0
        let g = quer ? CGSize(width: b.height, height: b.width) : b.size
        let t = switch (Int(s.rotationAngle) % 360 + 360) % 360 {
        case 90: CGAffineTransform(a: 0, b: b.height, c: -b.width, d: 0, tx: b.maxX, ty: b.minY)
        case 180: CGAffineTransform(a: -b.width, b: 0, c: 0, d: -b.height, tx: b.maxX, ty: b.maxY)
        case 270: CGAffineTransform(a: 0, b: -b.height, c: b.width, d: 0, tx: b.minX, ty: b.maxY)
        default: CGAffineTransform(a: b.width, b: 0, c: 0, d: b.height, tx: b.minX, ty: b.minY)
        }
        return (t, g)
    }

    private static func woerter(_ s: CGPDFPage, merken: Bool) -> [Wort] {
        let (t, g) = lage(s)
        // 200 Punkte je Zoll reichen für Fußnoten, darüber wird es nur langsamer.
        let zoom = min(200 / 72, 3600 / max(g.width, g.height, 1))
        guard let k = CGContext(data: nil, width: max(1, Int(g.width * zoom)), height: max(1, Int(g.height * zoom)), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        k.setFillColor(gray: 1, alpha: 1); k.fill(CGRect(x: 0, y: 0, width: k.width, height: k.height))
        k.scaleBy(x: CGFloat(k.width), y: CGFloat(k.height)); k.concatenate(t.inverted())
        k.interpolationQuality = .high
        k.drawPDFPage(s)
        guard let bild = k.makeImage(), let roh = k.data else { return [] }
        // Am Bild erkannt: Das gilt auch noch nach Umsortieren, Markieren und Umbenennen.
        let name = SHA256.hash(data: UnsafeRawBufferPointer(start: roh, count: k.bytesPerRow * k.height)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let datei = lager.appendingPathComponent(name + ".json")
        if merken, let d = try? Data(contentsOf: datei), let w = try? JSONDecoder().decode([Wort].self, from: d) { return w }

        let frage = VNRecognizeTextRequest()
        frage.recognitionLevel = .accurate
        frage.recognitionLanguages = ["de-DE", "en-US"]
        frage.usesLanguageCorrection = true
        guard (try? VNImageRequestHandler(cgImage: bild).perform([frage])) != nil else { return [] }
        var aus: [Wort] = []
        for z in frage.results ?? [] {
            guard let bester = z.topCandidates(1).first else { continue }
            let text = bester.string
            for teil in text.split(separator: " ") {
                guard let r = try? bester.boundingBox(for: teil.startIndex..<teil.endIndex)?.boundingBox, r.width > 0 else { continue }
                // Höhe und Grundlinie kommen von der Zeile, sonst springt die Auswahl von Wort zu Wort.
                aus.append(Wort(t: String(teil), r: CGRect(x: r.minX, y: z.boundingBox.minY, width: r.width, height: z.boundingBox.height)))
            }
        }
        if merken {
            try? FileManager.default.createDirectory(at: lager, withIntermediateDirectories: true)
            try? JSONEncoder().encode(aus).write(to: datei, options: .atomic)
        }
        return aus
    }

    private static func schreibe(_ w: [Wort], _ s: CGPDFPage, in k: CGContext) {
        var b = s.getBoxRect(.cropBox)
        let (t, g) = lage(s)
        k.beginPDFPage([kCGPDFContextMediaBox: Data(bytes: &b, count: MemoryLayout<CGRect>.size)] as CFDictionary)
        k.setTextDrawingMode(.invisible)
        // Drehung und Verschiebung ohne das Strecken: Die Schrift misst in Punkten.
        k.concatenate(CGAffineTransform(scaleX: 1 / g.width, y: 1 / g.height).concatenating(t))
        func setze(_ text: String, _ r: CGRect) {
            let schrift = CTFontCreateWithName("Helvetica" as CFString, r.height * 0.8, nil)
            let zeile = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: schrift]))
            let breite = CTLineGetTypographicBounds(zeile, nil, nil, nil)
            guard breite > 0, r.width > 0 else { return }
            k.saveGState()
            k.translateBy(x: r.minX, y: r.minY + r.height * 0.2)
            k.scaleBy(x: r.width / breite, y: 1)
            k.textPosition = .zero
            CTLineDraw(zeile, k)
            k.restoreGState()
        }
        for (n, x) in w.enumerated() {
            let r = CGRect(x: x.r.minX * g.width, y: x.r.minY * g.height, width: x.r.width * g.width, height: x.r.height * g.height)
            setze(x.t, r)
            // Die Lücke bis zum nächsten Wort ist ein echtes Leerzeichen, sonst kleben die Wörter zusammen.
            if n + 1 < w.count, w[n + 1].r.minY == x.r.minY, w[n + 1].r.height == x.r.height {
                setze(" ", CGRect(x: r.maxX, y: r.minY, width: max(w[n + 1].r.minX * g.width - r.maxX, 0.5), height: r.height))
            }
        }
        k.endPDFPage()
    }
}
