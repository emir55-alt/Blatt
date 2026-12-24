// Fira Sans für die ganze Oberfläche. Die Dateien liegen in Resources/Schriften, macOS lädt sie über ATSApplicationFontsPath.
import SwiftUI
import AppKit

nonisolated enum Schnitt: String {
    case normal = "FiraSans-Regular", mittel = "FiraSans-Medium", halbfett = "FiraSans-SemiBold"
    case schmal = "FiraSansCondensed-SemiBold"      // große Zahlen
}

extension Font {
    nonisolated static func fira(_ groesse: CGFloat, _ s: Schnitt = .normal) -> Font { .custom(s.rawValue, fixedSize: groesse) }
}

extension NSFont {
    nonisolated static func fira(_ groesse: CGFloat, _ s: Schnitt = .normal) -> NSFont { NSFont(name: s.rawValue, size: groesse) ?? .systemFont(ofSize: groesse) }
}
