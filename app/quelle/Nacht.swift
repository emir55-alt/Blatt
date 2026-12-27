// Dunkles Papier: Die Helligkeit dreht sich um, die Farbtöne bleiben. Rot bleibt Rot, Papier wird fast schwarz.
import AppKit
import SwiftUI
import Accelerate

nonisolated enum Nacht {
    nonisolated(unsafe) static var an = false      // gilt für alle Dokumente

    // neu = 0,91 + 0,8 * alt - 1,6 * Helligkeit. Weiß wird 0,11, Schwarz wird 0,91.
    private static let gewicht: [CGFloat] = [0.2126, 0.7152, 0.0722]
    static var papier: CGColor { an ? CGColor(gray: 0.11, alpha: 1) : CGColor(gray: 1, alpha: 1) }

    /// Der Kontext von `Zeichner`: vier Bytes je Bildpunkt, Blau zuerst.
    static func faerbe(_ k: CGContext) {
        guard let d = k.data else { return }
        var b = vImage_Buffer(data: d, height: vImagePixelCount(k.height), width: vImagePixelCount(k.width), rowBytes: k.bytesPerRow)
        let g = [gewicht[2], gewicht[1], gewicht[0]]
        var m = [Int16](repeating: 0, count: 16)
        for ein in 0..<3 { for aus in 0..<3 { m[ein * 4 + aus] = Int16((((ein == aus ? 0.8 : 0) - 1.6 * g[ein]) * 256).rounded()) } }
        m[15] = 256
        let plus = Int32(0.91 * 255 * 256)
        vImageMatrixMultiply_ARGB8888(&b, &b, m, 256, nil, [plus, plus, plus, 0], vImage_Flags(kvImageNoFlags))
    }

    /// Eigene Felder liegen als Ansichten über dem Papier, sie wechseln mit einem Filter.
    @MainActor static func stelle(_ v: NSView) {
        guard an, let f = CIFilter(name: "CIColorMatrix") else { v.layer?.filters = nil; v.layer?.shouldRasterize = false; return }
        for (n, name) in ["inputRVector", "inputGVector", "inputBVector"].enumerated() {
            let z = (0..<3).map { (n == $0 ? 0.8 : 0) - 1.6 * gewicht[$0] }
            f.setValue(CIVector(x: z[0], y: z[1], z: z[2], w: 0), forKey: name)
        }
        f.setValue(CIVector(x: 0.91, y: 0.91, z: 0.91, w: 0), forKey: "inputBiasVector")
        v.layer?.filters = [f]
        // Sonst rechnet der Filter in Punkten und die Schrift wird weich.
        // shortcut: fest vierfach, ab etwa doppelter Größe leicht weich; an die Vergrößerung koppeln, falls es stört
        v.layer?.rasterizationScale = 4; v.layer?.shouldRasterize = true
    }
}

/// „Bewegung reduzieren“ in den Bedienungshilfen.
var bewegungRuhig: Bool { ruhigImTest || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
/// Einmal gelesen: `environment` baut bei jedem Zugriff das ganze Verzeichnis neu, und gefragt wird in jedem Bild.
private let ruhigImTest = ProcessInfo.processInfo.environment["BLATT_RUHIG"] != nil

extension View {
    /// Der Text wechselt sofort, nur sein Platz bewegt sich mit. Sonst zeichnet SwiftUI ihn auf dem Hauptthread in jedem Bild neu
    /// und wartet dabei auf den Bildschirm, bis zu 13 ms für eine einzige Zeile.
    func festerText() -> some View { transaction { $0.animation = nil }.geometryGroup() }
}
