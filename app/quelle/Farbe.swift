// Jede Farbe kennt ihren dunklen und ihren hellen Wert. Hell ist für den Beamer: kräftigere Schrift, dunkleres Orange und Sand.
import SwiftUI
import AppKit

enum Farbe {
    nonisolated static func ns(_ dunkel: NSColor, _ hell: NSColor) -> NSColor {
        NSColor(name: nil) { a in a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dunkel : hell }
    }
    nonisolated static func grau(_ d: CGFloat, _ h: CGFloat) -> NSColor { ns(NSColor(white: d, alpha: 1), NSColor(white: h, alpha: 1)) }
    nonisolated static func schrift(_ d: CGFloat, _ h: CGFloat) -> NSColor { ns(NSColor(white: 1, alpha: d), NSColor(white: 0, alpha: h)) }
    nonisolated static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

    static let nsGrund = grau(0, 0.925)
    static let nsTinte = grau(1, 0)
    static let nsSandSchrift = ns(rgb(0.84, 0.78, 0.63), rgb(0.50, 0.36, 0.06))
    static let nsFehler = ns(.systemRed, rgb(0.78, 0.07, 0.07))

    static let grund = Color(nsColor: nsGrund)
    static let karte = Color(nsColor: grau(0.07, 1))
    static let erhaben = Color(nsColor: grau(0.145, 0.945))
    static let tinte = Color(nsColor: nsTinte)                    // Schrift und Flächen darauf: weiß auf dunkel, schwarz auf hell
    static let gegen = Color(nsColor: grau(0, 1))                 // Schrift auf einer Fläche in tinte
    static let sand = Color(nsColor: ns(rgb(0.84, 0.78, 0.63), rgb(0.83, 0.66, 0.30)))   // die gewählte Zeile, überall dieselbe Farbe
    static let offen = Color(nsColor: ns(.systemOrange, rgb(0.76, 0.33, 0)))             // ungesichert, wie der Timer der Notch
    static let fehler = Color(nsColor: nsFehler)
    static let tisch = Color(nsColor: grau(0.07, 0.968))          // die Karte, auf der die Seiten liegen
}

/// Die Sprache kommt nur von macOS (System oder App-Sprache in den Systemeinstellungen), fest beim Start.
nonisolated let englisch = Bundle.main.preferredLocalizations.first?.hasPrefix("de") != true
/// Text in der Sprache der Oberfläche.
nonisolated func T(_ de: String, _ en: String) -> String { englisch ? en : de }
