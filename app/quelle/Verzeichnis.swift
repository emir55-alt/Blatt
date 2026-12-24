// Was der Kern über den Text weiß (blatt-kern index, Vertrag: ../PROTOKOLL.md): Suche, Code, Verweise, Gliederung.
// Einmal nach dem Öffnen im Hintergrund gelesen, danach geht alles im Speicher.
// Seiten sind hier ihr Index beim Öffnen (`Blatt.id`). Umsortieren, Drehen und Sichern ändern daran nichts.
import Foundation

nonisolated struct Verzeichnis: Decodable, @unchecked Sendable {     // NSString hier nur gelesen
    struct Block: Decodable, Sendable {
        struct Zeile: Decodable, Sendable {
            let y: CGFloat          // Grundlinie
            let text: String
            init(from d: Decoder) throws {
                var c = try d.unkeyedContainer()
                y = try c.decode(CGFloat.self) / 10
                text = try c.decode(String.self)
            }
        }
        let rect: [CGFloat], w: CGFloat, rows: [Zeile]
        var rahmen: CGRect { CGRect(ecken: rect) }
        var text: String { Verzeichnis.ohneEinzug(rows.map(\.text)) }
    }
    struct Verweis: Decodable, Sendable {
        let rect: [CGFloat]
        let page: Int?, y: CGFloat?, uri: String?
        var rahmen: CGRect { CGRect(ecken: rect) }
    }
    struct Seite: Decodable, Sendable {
        var text: String, x: [Int32], lines: [[Int32]]
        let code: [Block], m: [CGFloat], links: [Verweis], label: String
        /// Seitenpunkte des Kerns (y nach unten) nach PDF-Punkten.
        var matrix: CGAffineTransform { CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5]) }
    }
    struct Kapitel: Decodable, Sendable { let title: String, level: Int, page: Int?, y: CGFloat? }

    private(set) var pages: [Seite]
    let outline: [Kapitel]
    /// Der Text je Seite für die Suche: Ein Leerzeichen findet auch einen Zeilenwechsel.
    private var flach: [NSString] = []
    private enum CodingKeys: CodingKey { case pages, outline }

    private struct Huelle: Decodable { let index: Verzeichnis }

    /// nil: nicht lesbar. Dann bleiben Suche und Verweise leer.
    static func lies(_ url: URL, passwort: String? = nil) async -> Verzeichnis? {
        await lies(url.path, passwort: passwort)
    }

    /// Eine PDF, die es nur im Speicher gibt.
    static func lies(_ pdf: Data) async -> Verzeichnis? { await lies("-", eingabe: pdf) }

    private static func lies(_ pfad: String, passwort: String? = nil, eingabe: Data? = nil) async -> Verzeichnis? {
        await Task.detached(priority: .userInitiated) {
            guard let (daten, code) = try? Kern.starte(["index", pfad], passwort: passwort, eingabe: eingabe), code == 0,
                  var v = try? JSONDecoder().decode(Huelle.self, from: daten).index,
                  v.pages.allSatisfy({ $0.m.count == 6 && $0.x.count == $0.text.utf16.count && $0.lines.allSatisfy { $0.count == 5 }
                      && $0.links.allSatisfy { $0.rect.count == 4 } && $0.code.allSatisfy { $0.rect.count == 4 && $0.w > 0 } }) else { return nil }
            v.flach = v.pages.map { $0.text.replacingOccurrences(of: "\n", with: " ") as NSString }
            return v
        }.value
    }

    /// Ohne Text in der Datei: gescannt.
    var scans: [Int] { pages.indices.filter { Texterkennung.istScan(pages[$0].text) } }

    /// Der erkannte Text für diese Seiten. Ihr Platz auf der Seite ist derselbe, die Umrechnung bleibt.
    mutating func ergaenze(_ v: Verzeichnis, _ ids: [Int]) {
        for (n, id) in ids.enumerated() where v.pages.indices.contains(n) && v.pages[n].text.count > pages[id].text.count {
            pages[id].text = v.pages[n].text; pages[id].x = v.pages[n].x; pages[id].lines = v.pages[n].lines
            flach[id] = v.flach[n]
        }
    }

    // MARK: Suche

    struct Fund: Equatable, Sendable { let id: Int; let bereich: NSRange }

    /// Alle Stellen, Groß und Klein gleich.
    func finde(_ text: String) -> [Fund] {
        guard !text.isEmpty else { return [] }
        return pages.indices.flatMap { i in
            let s = flach[i]
            var funde: [Fund] = [], ab = 0
            while ab < s.length {
                let r = s.range(of: text, options: .caseInsensitive, range: NSRange(location: ab, length: s.length - ab))
                guard r.length > 0 else { break }
                funde.append(Fund(id: i, bereich: r))
                ab = NSMaxRange(r)
            }
            return funde
        }
    }

    /// Die Rechtecke eines Fundes in Seitenpunkten des Kerns, eines je Zeile.
    func rechtecke(_ f: Fund) -> [CGRect] {
        let s = pages[f.id], ende = NSMaxRange(f.bereich)
        // Die Zeile, in der der Fund beginnt.
        var u = 0, o = s.lines.count
        while u < o { let k = (u + o) / 2; if Int(s.lines[k][0]) <= f.bereich.location { u = k + 1 } else { o = k } }
        var aus: [CGRect] = []
        for n in max(0, u - 1)..<max(s.lines.count, 1) where n < s.lines.count {
            let z = s.lines[n], von = max(Int(z[0]), f.bereich.location)
            if Int(z[0]) >= ende { break }
            let naechste = n + 1 < s.lines.count ? Int(s.lines[n + 1][0]) : s.x.count
            let links = CGFloat(s.x[von]) / 10
            let rechts = ende < naechste ? CGFloat(s.x[ende]) / 10 : CGFloat(z[3]) / 10
            if rechts > links { aus.append(CGRect(x: links, y: CGFloat(z[2]) / 10, width: rechts - links, height: CGFloat(z[4] - z[2]) / 10)) }
        }
        return aus
    }

    /// Der Satz um einen Fund, für die Trefferliste: davor, der Fund, danach.
    func umgebung(_ f: Fund, weite: Int = 40) -> (String, String, String) {
        let s = flach[f.id]
        let von = s.rangeOfComposedCharacterSequence(at: max(0, f.bereich.location - weite)).location
        let bis = min(s.length, NSMaxRange(f.bereich) + weite)
        let nach = NSRange(location: NSMaxRange(f.bereich), length: bis - NSMaxRange(f.bereich))
        return (s.substring(with: NSRange(location: von, length: f.bereich.location - von)), s.substring(with: f.bereich),
                nach.length == 0 ? "" : s.substring(with: s.rangeOfComposedCharacterSequences(for: nach)))
    }

    // MARK: Code

    static func ohneEinzug(_ zeilen: [String]) -> String {
        let einzug = zeilen.filter { !$0.isEmpty }.map { $0.prefix { $0 == " " }.count }.min() ?? 0
        return zeilen.map { String($0.dropFirst(einzug)) }.joined(separator: "\n")
    }

    /// Ein Punkt neben dem Text rückt in die nächste Zeile. PDFKit nähme dort sonst Text von darunter oder darüber mit.
    func anZeile(_ p: CGPoint, auf id: Int) -> CGPoint {
        let zeilen = pages[id].lines.map { z in CGRect(ecken: z[1...4].map { CGFloat($0) / 10 }) }.filter { $0.width > 1 && $0.height > 1 }
        if zeilen.contains(where: { $0.contains(p) }) { return p }
        func fern(_ r: CGRect) -> CGFloat { max(r.minY - p.y, p.y - r.maxY, 0) }
        guard let reihe = zeilen.min(by: { (fern($0), abs($0.midY - p.y)) < (fern($1), abs($1.midY - p.y)) }) else { return p }
        // In derselben Höhe können mehrere Spalten stehen.
        let r = zeilen.filter { $0.minY <= reihe.midY && reihe.midY <= $0.maxY }
            .min { max($0.minX - p.x, p.x - $0.maxX, 0) < max($1.minX - p.x, p.x - $1.maxX, 0) } ?? reihe
        return CGPoint(x: min(max(p.x, r.minX + 0.5), r.maxX - 0.5), y: r.midY)
    }

    /// Eine markierte Zeile: Seite, Rechteck in Seitenpunkten des Kerns und der Text, wie PDFKit ihn liest.
    struct Stueck { let id: Int; let rahmen: CGRect; let text: String }

    /// Der markierte Text, Code darin mit seinen Einzügen und Leerzeilen. nil: Es ist kein mehrzeiliger Code dabei.
    func kopie(_ stuecke: [Stueck]) -> String? {
        var aus: [String] = [], mehrzeilig = false
        var offen: (id: Int, block: Int, von: Int, bis: Int, links: CGFloat, rechts: CGFloat)?
        func schliesse() {
            guard let o = offen else { return }
            offen = nil
            let b = pages[o.id].code[o.block]
            var zeilen = b.rows[o.von...o.bis].map(\.text)
            if zeilen.count > 1 { mehrzeilig = true }
            func spalte(_ x: CGFloat) -> Int { max(0, Int(((x - b.rahmen.minX) / b.w).rounded())) }
            zeilen[zeilen.count - 1] = String(zeilen.last!.prefix(spalte(o.rechts)))
            // Mitten in der ersten Zeile begonnen: Sie steht dann für sich, der Einzug der übrigen gilt allein.
            let davor = zeilen[0].prefix(spalte(o.links))
            if davor.contains(where: { $0 != " " }) {
                aus.append(String(zeilen.removeFirst().dropFirst(davor.count)))
            }
            if !zeilen.isEmpty { aus.append(Self.ohneEinzug(zeilen)) }
        }
        for s in stuecke {
            var treffer: (Int, Int)?
            for (n, b) in pages[s.id].code.enumerated() where b.rahmen.insetBy(dx: -b.w, dy: -2).intersects(s.rahmen) {
                if let z = b.rows.firstIndex(where: { !$0.text.isEmpty && $0.y > s.rahmen.minY && $0.y <= s.rahmen.maxY + 1 }) { treffer = (n, z); break }
            }
            guard let (n, z) = treffer else { schliesse(); aus.append(s.text); continue }
            if let o = offen, o.id == s.id, o.block == n {      // PDFKit liefert Zeilen auch doppelt und durcheinander
                if z >= o.bis { offen!.rechts = z == o.bis ? max(o.rechts, s.rahmen.maxX) : s.rahmen.maxX; offen!.bis = z }
                if z <= o.von { offen!.links = z == o.von ? min(o.links, s.rahmen.minX) : s.rahmen.minX; offen!.von = z }
            } else {
                schliesse()
                offen = (s.id, n, z, z, s.rahmen.minX, s.rahmen.maxX)
            }
        }
        schliesse()
        return mehrzeilig ? aus.joined(separator: "\n") : nil
    }
}

nonisolated extension CGRect {
    init(ecken e: [CGFloat]) { self.init(x: min(e[0], e[2]), y: min(e[1], e[3]), width: abs(e[2] - e[0]), height: abs(e[3] - e[1])) }
}
