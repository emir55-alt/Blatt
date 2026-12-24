// Bilder (PNG, JPG, HEIC …) bearbeiten: beim Öffnen wird daraus eine einseitige PDF in einem
// privaten Ordner, sodass alle Werkzeuge gleich arbeiten. Sichern geht als PDF daneben oder zurück ins Bild.
import AppKit
import PDFKit
import UniformTypeIdentifiers
import ImageIO

enum Bild {
    /// Längste Seite der Arbeits-PDF in Punkten: so passen Schriftgrößen wie auf einem Blatt Papier.
    static let laengste: CGFloat = 1000

    static func ist(_ url: URL) -> Bool {
        guard let t = UTType(filenameExtension: url.pathExtension) else { return false }
        return t.conforms(to: .image) && !t.conforms(to: .pdf)
    }

    /// Das Bild aufrecht (EXIF-Drehung angewandt), in voller Auflösung.
    private static func aufrecht(_ url: URL) throws -> CGImage {
        guard let q = CGImageSourceCreateWithURL(url as CFURL, nil),
              let e = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as? [CFString: Any],
              let w = e[kCGImagePropertyPixelWidth] as? Int, let h = e[kCGImagePropertyPixelHeight] as? Int else {
            throw Fehler(code: "io", text: T("Das Bild lässt sich nicht lesen.", "The image can’t be read."))
        }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: max(w, h), kCGImageSourceShouldCacheImmediately: true]
        guard let b = CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary) else { throw Fehler(code: "io", text: T("Das Bild lässt sich nicht lesen.", "The image can’t be read.")) }
        return b
    }

    /// Legt `<name>.pdf` in einen frischen privaten Ordner und gibt den Pfad zurück.
    static func alsPDF(_ url: URL) throws -> URL {
        let b = try aufrecht(url)
        let s = min(1, laengste / CGFloat(max(b.width, b.height)))
        var blatt = CGRect(x: 0, y: 0, width: (CGFloat(b.width) * s).rounded(), height: (CGFloat(b.height) * s).rounded())
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("blatt-bild-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let ziel = ordner.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".pdf")
        guard let c = CGContext(ziel as CFURL, mediaBox: &blatt, nil) else { throw Fehler(code: "io", text: T("Das Bild lässt sich nicht umwandeln.", "The image can’t be converted.")) }
        c.beginPDFPage(nil)
        c.interpolationQuality = .high
        c.draw(b, in: blatt)
        c.endPDFPage()
        c.closePDF()
        return ziel
    }

    /// Zeichnet Seite 1 von `pdf` in der Auflösung des Originals und ersetzt damit `bild`.
    /// Das Original wandert vorher als Kopie in den Papierkorb.
    static func schreibe(_ pdf: URL, nach bild: URL) throws {
        let alt = try aufrecht(bild)
        let dok = PDFDocument(url: pdf)
        guard let seite = dok?.page(at: 0) else { throw Fehler(text: T("Die Seite ließ sich nicht zeichnen.", "The page couldn’t be drawn.")) }
        let r = seite.bounds(for: .mediaBox)
        let w = alt.width, h = alt.height
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Fehler(text: T("Die Seite ließ sich nicht zeichnen.", "The page couldn’t be drawn.")) }
        c.interpolationQuality = .high
        c.scaleBy(x: CGFloat(w) / r.width, y: CGFloat(h) / r.height)
        c.translateBy(x: -r.minX, y: -r.minY)
        seite.draw(with: .mediaBox, to: c)
        withExtendedLifetime(dok) {}
        guard let neu = c.makeImage() else { throw Fehler(text: T("Die Seite ließ sich nicht zeichnen.", "The page couldn’t be drawn.")) }

        let typ = (CGImageSourceCreateWithURL(bild as CFURL, nil).flatMap(CGImageSourceGetType) as String?) ?? UTType.png.identifier
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("blatt-bild-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: ordner) }
        let tmp = ordner.appendingPathComponent(bild.lastPathComponent)
        guard let d = CGImageDestinationCreateWithURL(tmp as CFURL, typ as CFString, 1, nil) else { throw Fehler(text: T("Dieses Bildformat kann Blatt nicht schreiben.", "Blatt can’t write this image format.")) }
        CGImageDestinationAddImage(d, neu, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw Fehler(code: "io", text: T("Das Bild wurde nicht geschrieben.", "The image wasn’t written.")) }

        // Sicherung: eine Kopie des Originals in den Papierkorb, erst dann ersetzen.
        let kopie = ordner.appendingPathComponent("Original " + bild.lastPathComponent)
        try FileManager.default.copyItem(at: bild, to: kopie)
        try FileManager.default.trashItem(at: kopie, resultingItemURL: nil)
        _ = try FileManager.default.replaceItemAt(bild, withItemAt: tmp)
    }
}
