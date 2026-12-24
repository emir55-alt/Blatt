// Satzmodul: Umbruch, Mathe und Zeichnen eines Textfelds. Kennt nichts von der App und kann
// unverändert übernommen werden. Alle Maße in PDF-Punkten.
import Foundation

/// Ob Mathematik von selbst erkannt wird oder der Nutzer sie erzwingt oder abstellt.
nonisolated enum Mathewahl: String, Codable { case auto, formel, text }

/// Alles, was ein Textfeld ausmacht. Versioniert und als JSON speicherbar (später in /BlattSource).
nonisolated struct Satzinhalt: Codable, Equatable {
    static let fassung = 1
    var version = Satzinhalt.fassung
    var quelle: String
    var schrift = "Helvetica"
    var groesse = 12.0
    var farbe = [0.0, 0.0, 0.0]         // sRGB
    var fett = false
    var kursiv = false
    var unterstrichen = false
    var mathe = Mathewahl.auto
    var breite: Double?                 // nil: das Feld wächst mit
}
