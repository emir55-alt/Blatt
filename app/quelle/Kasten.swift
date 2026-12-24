// Das, was auf einem Blatt liegt: Textfeld (auch mit Formeln), Stiftstrich oder Häkchen. Maße in PDF-Punkten.
import AppKit

enum Werkzeug: String { case auswahl, stift, haken }

/// Farben auf dem Papier. Fest, weil das Papier auch im dunklen Modus weiß bleibt.
enum Stiftfarbe: String, CaseIterable, Codable {
    case schwarz, blau, rot, gruen
    var ns: NSColor {
        switch self {
        case .schwarz: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        case .blau: NSColor(srgbRed: 0.05, green: 0.24, blue: 0.72, alpha: 1)
        case .rot: NSColor(srgbRed: 0.80, green: 0.10, blue: 0.08, alpha: 1)
        case .gruen: NSColor(srgbRed: 0.04, green: 0.48, blue: 0.20, alpha: 1)
        }
    }
    var name: String {
        switch self {
        case .schwarz: T("Schwarz", "Black")
        case .blau: T("Blau", "Blue")
        case .rot: T("Rot", "Red")
        case .gruen: T("Grün", "Green")
        }
    }
}

struct Stil: Equatable, Codable {
    var schrift = "Helvetica"
    var groesse: CGFloat = 12
    var farbe = Stiftfarbe.schwarz
    var fett = false
    var kursiv = false
    var unterstrichen = false
    static let schriften = ["Helvetica", "Times New Roman", "Courier New", "Noteworthy"]
}

/// Farben der Textmarker. Am Tag deckt Multiplizieren sie über das Papier, nachts hellt `nacht` den Grund auf.
enum Markenfarbe: String, CaseIterable, Codable {
    case gelb, gruen, rosa, blau
    var rgb: [CGFloat] {
        switch self {
        case .gelb: [1, 0.894, 0.361]
        case .gruen: [0.659, 0.922, 0.627]
        case .rosa: [1, 0.702, 0.812]
        case .blau: [0.663, 0.831, 1]
        }
    }
    var tag: NSColor { NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1) }
    /// Mit Aufhellen gelegt: Der Text bleibt hell, nur der Grund bekommt Farbe.
    var nacht: NSColor {
        switch self {
        case .gelb: NSColor(srgbRed: 0.38, green: 0.29, blue: 0.02, alpha: 1)
        case .gruen: NSColor(srgbRed: 0.07, green: 0.33, blue: 0.12, alpha: 1)
        case .rosa: NSColor(srgbRed: 0.42, green: 0.10, blue: 0.24, alpha: 1)
        case .blau: NSColor(srgbRed: 0.06, green: 0.24, blue: 0.46, alpha: 1)
        }
    }
    /// Für Unterstreichen, Durchstreichen und alles, was ohne Text darauf zu sehen sein muss.
    var linie: NSColor {
        switch self {
        case .gelb: NSColor(srgbRed: 0.93, green: 0.66, blue: 0.02, alpha: 1)
        case .gruen: NSColor(srgbRed: 0.22, green: 0.68, blue: 0.30, alpha: 1)
        case .rosa: NSColor(srgbRed: 0.91, green: 0.27, blue: 0.52, alpha: 1)
        case .blau: NSColor(srgbRed: 0.20, green: 0.52, blue: 0.93, alpha: 1)
        }
    }
    var name: String {
        switch self {
        case .gelb: T("Gelb", "Yellow")
        case .gruen: T("Grün", "Green")
        case .rosa: T("Rosa", "Pink")
        case .blau: T("Blau", "Blue")
        }
    }
}

/// Eine Marke auf dem Text der Datei. Sie liegt in PDF-Koordinaten fest und dreht sich mit der Seite.
struct Marke: Equatable, Codable {
    enum Sorte: String, Codable { case highlight, underline, strike }      // so heißen sie im Vertrag
    var sorte: Sorte
    var farbe: Markenfarbe
    /// Je Zeile links oben, rechts oben, links unten, rechts unten, wie zu sehen, in Lesereihenfolge.
    var zeilen: [[CGFloat]]
    var auszug: String
    /// So steht die Farbe in der Datei.
    var rgb: [CGFloat] {
        guard sorte != .highlight else { return farbe.rgb }
        let f = farbe.linie
        return [f.redComponent, f.greenComponent, f.blueComponent]
    }

    /// Die Zeilen als Rechtecke auf der Zeichenfläche.
    func flaechen(_ t: CGAffineTransform) -> [CGRect] {
        zeilen.map { z in
            let p = stride(from: 0, to: 8, by: 2).map { CGPoint(x: z[$0], y: z[$0 + 1]).applying(t) }
            let x = p.map(\.x), y = p.map(\.y)
            return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
        }
    }
}

struct Kasten: Identifiable, Equatable, Codable {
    enum Art: Equatable, Codable { case text, strich([CGPoint]), haken, unterschrift(Data), marke(Marke) }   // PNG: nur die Deckkraft der Tinte
    var id = UUID()
    var seite: Int
    var art: Art
    var rahmen = CGRect.zero        // PDF-Koordinaten der Seite
    var text = ""                   // Quelltext, Formeln stehen darin so wie getippt
    var stil = Stil()
    var mathe = Mathewahl.auto
    var festeBreite = false         // false: das Feld wächst mit dem Text auch in die Breite
    var dreh: Int?                  // 90, 180, 270: mit der Seite gedreht, nil: aufrecht

    var istStrich: Bool { if case .strich = art { true } else { false } }
    var istUnterschrift: Bool { if case .unterschrift = art { true } else { false } }
    /// Bei einer Marke ist `text` ihre Notiz.
    var marke: Marke? { if case .marke(let m) = art { m } else { nil } }

    /// Was das Satzmodul zum Umbrechen und Zeichnen braucht.
    var inhalt: Satzinhalt {
        let f = stil.farbe.ns
        return Satzinhalt(quelle: text, schrift: stil.schrift, groesse: stil.groesse, farbe: [f.redComponent, f.greenComponent, f.blueComponent],
                          fett: stil.fett, kursiv: stil.kursiv, unterstrichen: stil.unterstrichen, mathe: mathe)
    }

    /// Besteht das Feld nur aus einer Formel?
    private var nurFormel: Bool {
        let f = Satz.formeln(inhalt)
        return f.count == 1 && f[0].length == text.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count
    }

    /// Nur für den Testbetrieb, deshalb nicht übersetzt.
    var name: String {
        switch art {
        case .text: nurFormel ? "Formel" : "Textfeld"
        case .strich: "Stiftstrich"
        case .haken: "Häkchen"
        case .unterschrift: "Unterschrift"
        case .marke: "Marke"
        }
    }
}
