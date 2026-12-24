// Findet Mathematik in normalem Text. Grundsatz: Im Zweifel bleibt es Text.
// Als Formel gilt ein Ausdruck nur mit einem klaren Zeichen dafür: ^ _ sqrt · * pi, f'(…),
// ein Bruch mit Klammern, oder ein Vergleich mit Variable oder Bruch.
import Foundation

nonisolated enum Abstand { case ohne, binaer, relation, satz }

nonisolated indirect enum Knoten {
    case zahl(String)
    case buchstabe(String)                  // Variable, kursiv
    case wort(String)                       // aufrecht: Funktionsname, Einheit, Wort
    case zeichen(String, Abstand)
    case luecke
    case reihe([Knoten])
    case bruch(Knoten, Knoten)
    case wurzel(Knoten)
    case klammer(Knoten)
    case skript(Knoten, tief: Knoten?, hoch: Knoten?, striche: Int)
}

nonisolated struct Formeltreffer {
    let range: NSRange                      // UTF-16, wie NSTextStorage
    let knoten: Knoten
}

nonisolated enum Formelsuche {
    static func finde(_ text: String, _ wahl: Mathewahl) -> [Formeltreffer] {
        guard wahl != .text, !text.isEmpty else { return [] }
        let z = Array(text)
        var stelle = [0]
        for c in z { stelle.append(stelle.last! + c.utf16.count) }
        func bereich(_ a: Int, _ b: Int) -> NSRange { NSRange(location: stelle[a], length: stelle[b] - stelle[a]) }
        var treffer: [Formeltreffer] = []
        var anfang = 0
        while anfang < z.count {
            var ende = anfang
            while ende < z.count && !z[ende].isNewline { ende += 1 }
            if wahl == .formel {
                var a = anfang, b = ende
                while a < b && z[a].isWhitespace { a += 1 }
                while b > a && z[b - 1].isWhitespace { b -= 1 }
                if a < b { treffer.append(Formeltreffer(range: bereich(a, b), knoten: erzwungen(z, a, b))) }
            } else {
                suche(z, anfang, ende) { a, b, k in treffer.append(Formeltreffer(range: bereich(a, b), knoten: k)) }
            }
            anfang = ende + 1
        }
        return treffer
    }

    private static func suche(_ z: [Character], _ von: Int, _ bis: Int, _ gefunden: (Int, Int, Knoten) -> Void) {
        let tabu = ausgeschlossen(z, von, bis)
        var s = von
        while s < bis {
            if z[s].isWhitespace || tabu.contains(where: { $0.contains(s) }) || !darfBeginnen(z, s, von) { s += 1; continue }
            let grenze = tabu.first { $0.lowerBound > s }?.lowerBound ?? bis
            var leser = Leser(z: z, p: s, ende: grenze)
            if let k = leser.ausdruck(), leser.stark, darfEnden(z, leser.p, bis) {
                gefunden(s, leser.p, k)
                s = leser.p
            } else {
                s += 1
            }
        }
    }

    /// Nie mitten in einem Wort, Pfad oder Datum anfangen.
    private static func darfBeginnen(_ z: [Character], _ s: Int, _ von: Int) -> Bool {
        guard s > von else { return true }
        let v = z[s - 1]
        if v.isLetter || v.isNumber || "_^/\\.@#'".contains(v) { return false }
        if v == "," && s - 2 >= von && z[s - 2].isNumber && z[s].isNumber { return false }
        return true
    }

    private static func darfEnden(_ z: [Character], _ p: Int, _ bis: Int) -> Bool {
        guard p < bis else { return true }
        let n = z[p]
        if n.isLetter || n.isNumber || "_^@/\\".contains(n) { return false }
        if n == "." && p + 1 < bis && z[p + 1].isLetter { return false }
        return true
    }

    /// Adressen, Pfade und Dateinamen bleiben immer Text.
    private static func ausgeschlossen(_ z: [Character], _ von: Int, _ bis: Int) -> [Range<Int>] {
        var liste: [Range<Int>] = []
        var a = von
        while a < bis {
            if z[a].isWhitespace { a += 1; continue }
            var b = a
            while b < bis && !z[b].isWhitespace { b += 1 }
            let w = String(z[a..<b])
            let pfad = ["/", "~/", "./", "../", "www."].contains { w.hasPrefix($0) && w.count > $0.count }
            let datei = w.range(of: "[A-Za-z0-9_]\\.[A-Za-z]{1,5}($|[^A-Za-z(])", options: .regularExpression) != nil
            let tief = w.filter { $0 == "/" }.count >= 2 && !w.contains("(") && w.contains { $0.isLetter }
            if pfad || datei || tief || w.contains("://") || w.contains("@") || w.contains("\\") { liste.append(a..<b) }
            a = b
        }
        return liste
    }

    /// „Als Formel“: die ganze Zeile wird gesetzt, was sich nicht lesen lässt, steht aufrecht da.
    private static func erzwungen(_ z: [Character], _ a: Int, _ b: Int) -> Knoten {
        var leser = Leser(z: z, p: a, ende: b, frei: true)
        var teile: [Knoten] = []
        while leser.p < b {
            if z[leser.p].isWhitespace { teile.append(.luecke); leser.p += 1; continue }
            if z[leser.p] == "°" && leser.p + 1 < b && "CF".contains(z[leser.p + 1]) {
                teile.append(.wort("°" + String(z[leser.p + 1]))); leser.p += 2; continue
            }
            let merk = leser
            if let k = leser.ausdruck(), leser.p > merk.p { teile.append(k); continue }
            leser = merk
            teile.append(.zeichen(String(z[leser.p]), .ohne))
            leser.p += 1
        }
        return .reihe(teile)
    }
}

/// Liest einen Ausdruck ab `p`. Wird beim Zurücksetzen als Ganzes kopiert, samt Merkmalen.
private nonisolated struct Leser {
    let z: [Character]
    var p: Int
    let ende: Int
    var frei = false
    var stark = false               // sicher Mathematik
    private var variable = false
    private var hatBruch = false
    private var lauf = 0            // bis hier gelten Buchstaben einzeln (4ac)

    init(z: [Character], p: Int, ende: Int, frei: Bool = false) {
        self.z = z; self.p = p; self.ende = ende; self.frei = frei
    }

    private static let funktionen: Set<String> = ["sin", "cos", "tan", "cot", "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh", "ln", "log", "lg", "exp", "lim", "max", "min"]
    private static let einheiten: Set<String> = ["km", "cm", "mm", "dm", "nm", "kg", "mg", "ml", "cl", "dl", "hl", "kW", "MW", "Hz", "kHz", "MHz", "GHz", "Pa", "hPa", "kPa", "ms", "min", "Std", "KB", "MB", "GB", "TB", "kJ", "MJ", "kN", "mol", "bar", "Uhr"]
    private static let vergleiche: [(String, String)] = [("<=", "≤"), (">=", "≥"), ("!=", "≠"), ("~=", "≈"), ("->", "→"), ("=", "="), ("<", "<"), (">", ">"), ("≈", "≈"), ("≤", "≤"), ("≥", "≥"), ("≠", "≠"), ("→", "→")]
    private static let rechnen: [Character: String] = ["+": "+", "-": "−", "−": "−", "·": "·", "*": "·", "×": "×", "±": "±"]

    private func da(_ c: Character) -> Bool { p < ende && z[p] == c }
    private mutating func nimm(_ c: Character) -> Bool { if da(c) { p += 1; return true }; return false }
    private mutating func leerraum() { while p < ende && (z[p] == " " || z[p] == "\t") { p += 1 } }

    private mutating func vergleich() -> String? {
        for (quelle, zeichen) in Self.vergleiche where p + quelle.count <= ende && String(z[p..<p + quelle.count]) == quelle {
            p += quelle.count
            return zeichen
        }
        return nil
    }

    /// Glieder, verbunden durch Rechen- und Vergleichszeichen.
    mutating func ausdruck() -> Knoten? {
        var teile: [Knoten] = []
        let start = self
        if let v = vergleich() { teile.append(.zeichen(v, .relation)); leerraum() }
        guard let erstes = glied() else { self = start; return nil }
        teile.append(erstes)
        var verglichen = false
        while true {
            let merk = self
            leerraum()
            if let v = vergleich() {
                leerraum()
                if let g = glied() { teile += [.zeichen(v, .relation), g]; verglichen = true; continue }
            } else if p < ende, let o = Self.rechnen[z[p]] {
                p += 1
                leerraum()
                if let g = glied() {
                    teile += [.zeichen(o, .binaer), g]
                    if o == "·" { stark = true }
                    continue
                }
            }
            self = merk
            break
        }
        if verglichen && (variable || hatBruch) { stark = true }
        return teile.count == 1 ? teile[0] : .reihe(teile)
    }

    /// Ein Glied: Vorzeichen, Produkt, Brüche.
    private mutating func glied() -> Knoten? {
        let start = self
        var vorzeichen: String?
        if p < ende, let o = Self.rechnen[z[p]], o == "−" || o == "+" || o == "±" { vorzeichen = o; p += 1; leerraum() }
        guard var g = produkt() else { self = start; return nil }
        while true {
            let merk = self
            leerraum()
            if nimm("/") {
                leerraum()
                if let n = produkt() {
                    let a = Self.ohneKlammer(g), b = Self.ohneKlammer(n)
                    if (a.1 && b.1) || (a.1 && Self.zusammengesetzt(a.0)) || (b.1 && Self.zusammengesetzt(b.0)) { stark = true }
                    g = .bruch(a.0, b.0)
                    hatBruch = true
                    continue
                }
            }
            self = merk
            break
        }
        if let v = vorzeichen { return .reihe([.zeichen(v, .ohne), g]) }
        return g
    }

    private static func ohneKlammer(_ k: Knoten) -> (Knoten, Bool) {
        if case .klammer(let i) = k { return (i, true) }
        return (k, false)
    }

    private static func zusammengesetzt(_ k: Knoten) -> Bool { if case .reihe = k { true } else { false } }

    /// Faktoren ohne Zeichen und ohne Leerraum dazwischen: 2a, 4ac, f(x).
    private mutating func produkt() -> Knoten? {
        guard let erster = faktor(nachZahl: false) else { return nil }
        var teile = [erster]
        while p < ende && (z[p].isLetter || z[p] == "(" || z[p] == "√") {
            let merk = self
            var nachZahl = false
            if case .zahl = teile.last! { nachZahl = true }
            guard let f = faktor(nachZahl: nachZahl) else { self = merk; break }
            teile.append(f)
        }
        return teile.count == 1 ? teile[0] : .reihe(teile)
    }

    private mutating func faktor(nachZahl: Bool) -> Knoten? {
        guard var basis = atom(nachZahl: nachZahl) else { return nil }
        var tief: Knoten?, hoch: Knoten?, striche = 0
        while p < ende {
            let merk = self
            if z[p] == "'" || z[p] == "′" {
                p += 1; striche += 1
                if da("(") { stark = true }
            } else if z[p] == "_" && tief == nil {
                p += 1
                guard let i = index() else { self = merk; break }
                tief = i; stark = true
            } else if z[p] == "^" && hoch == nil {
                p += 1
                guard let e = exponent() else { self = merk; break }
                hoch = e; stark = true
            } else if z[p] == "²" || z[p] == "³" {
                hoch = .zahl(z[p] == "²" ? "2" : "3"); p += 1
            } else if z[p] == "%" {
                p += 1; basis = .reihe([basis, .zeichen("%", .ohne)])
            } else if z[p] == "°" {
                p += 1
                var teile: [Knoten] = [basis, .zeichen("°", .ohne)]
                if p < ende && "CF".contains(z[p]) && !(p + 1 < ende && z[p + 1].isLetter) { teile.append(.wort(String(z[p]))); p += 1 }
                basis = .reihe(teile)
            } else {
                break
            }
        }
        if tief == nil && hoch == nil && striche == 0 { return basis }
        return .skript(basis, tief: tief, hoch: hoch, striche: striche)
    }

    private mutating func buchstaben() -> String {
        var s = ""
        while p < ende && z[p].isLetter { s.append(z[p]); p += 1 }
        return s
    }

    private mutating func ziffern() -> String {
        var s = ""
        while p < ende {
            if z[p].isNumber && z[p].isASCII { s.append(z[p]); p += 1 }
            else if (z[p] == "," || z[p] == ".") && !s.isEmpty && p + 1 < ende && z[p + 1].isNumber { s.append(z[p]); p += 1 }
            else { break }
        }
        return s
    }

    private static func variableErlaubt(_ c: Character) -> Bool {
        c.isLetter && (c.isASCII || ("α"..."ω").contains(c) || "ΓΔΘΛΞΠΣΦΨΩ".contains(c))
    }

    private mutating func index() -> Knoten? {
        if da("(") { return gruppe() }
        if p < ende && z[p].isNumber { let n = ziffern(); return n.isEmpty ? nil : .zahl(n) }
        let s = buchstaben()
        if s.count == 1 && Self.variableErlaubt(s.first!) { return .buchstabe(s) }
        if (2...3).contains(s.count) { return .wort(s) }
        return nil
    }

    private mutating func exponent() -> Knoten? {
        var minus = false
        if p < ende && (z[p] == "-" || z[p] == "−") { minus = true; p += 1 }
        let k: Knoten
        if da("(") {
            guard let g = gruppe() else { return nil }
            k = g
        } else if p < ende && z[p].isNumber {
            k = .zahl(ziffern())
        } else {
            let s = buchstaben()
            if s == "pi" { k = .buchstabe("π") }
            else if (1...2).contains(s.count) && s.allSatisfy(Self.variableErlaubt) {
                k = s.count == 1 ? .buchstabe(s) : .reihe(s.map { .buchstabe(String($0)) })
            } else { return nil }
        }
        return minus ? .reihe([.zeichen("−", .ohne), k]) : k
    }

    /// Der Inhalt einer Klammer, ohne die Klammer selbst.
    private mutating func gruppe() -> Knoten? {
        let start = self
        guard nimm("(") else { return nil }
        leerraum()
        guard let erstes = ausdruck() else { self = start; return nil }
        var teile = [erstes]
        while true {
            leerraum()
            if nimm(")") { return teile.count == 1 ? teile[0] : .reihe(teile) }
            guard p < ende, ",;|".contains(z[p]) else { break }
            let trenner = String(z[p])
            p += 1; leerraum()
            guard let n = ausdruck() else { break }
            teile += [.zeichen(trenner, .satz), n]
        }
        self = start
        return nil
    }

    private mutating func atom(nachZahl: Bool) -> Knoten? {
        guard p < ende else { return nil }
        let c = z[p]
        if c.isNumber && c.isASCII {
            if p > 0 && lauf < p && z[p - 1].isLetter { return nil }
            return .zahl(ziffern())
        }
        if c == "(" { return gruppe().map { .klammer($0) } }
        if c == "√" {
            let start = self
            p += 1
            guard let a = atom(nachZahl: false) else { self = start; return nil }
            stark = true
            if case .klammer(let i) = a { return .wurzel(i) }
            return .wurzel(a)
        }
        guard c.isLetter else { return nil }
        let start = self
        let s = buchstaben()
        if s == "sqrt" {
            if let g = gruppe() { stark = true; return .wurzel(g) }
        } else if s == "pi" {
            stark = true; variable = true
            return .buchstabe("π")
        } else if Self.funktionen.contains(s) && (da("(") || da("_") || da("^") || frei) {
            variable = true
            return .wort(s)
        } else if s.count == 1 && Self.variableErlaubt(c) {
            variable = true
            return .buchstabe(s)
        } else if s.allSatisfy(Self.variableErlaubt) && (start.p < lauf || (s.count <= 3 && !da("_") && ((nachZahl && !Self.einheiten.contains(s)) || (s.count == 2 && da("^"))))) {
            lauf = max(lauf, p)
            p = start.p + 1
            variable = true
            return .buchstabe(String(c))
        }
        if frei { return .wort(s) }
        self = start
        return nil
    }
}
