// Die Datei: öffnen, Aussehen zeichnen, sichern, exportieren. Gelesen und geschrieben wird über
// blatt-kern (Vertrag: ../PROTOKOLL.md), ein Aufruf pro Auftrag.
import AppKit
import PDFKit

/// Eine Meldung, die so gezeigt werden kann.
nonisolated struct Fehler: Error {
    var code = "other"
    var text: String
}

enum Kern {
    struct Antwort: Decodable {
        struct Notiz: Decodable { let nm: String; let page: Int; let rect: [CGFloat]; let source: String }
        struct Fremde: Decodable { let page: Int; let kind: String; let rect: [CGFloat]; let quads: [[CGFloat]]; let color: [CGFloat]?; let text: String }
        let ok: Bool
        var code: String?
        var error: String?
        var annots: [Notiz]?
        var fields: [Formfeld]?
        var marks: [Fremde]?
    }

    @discardableResult
    static func rufe(_ argumente: [String], passwort: String? = nil) throws -> Antwort {
        try lies(starte(argumente, passwort: passwort))
    }

    /// Fängt sofort an. Der Rückgabewert wartet auf die Antwort.
    static func beginne(_ argumente: [String], passwort: String?) -> () throws -> Antwort {
        nonisolated(unsafe) var ergebnis: Result<(Data, Int32), Error>!
        let da = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInteractive).async {
            ergebnis = Result { try starte(argumente, passwort: passwort) }
            da.signal()
        }
        return { da.wait(); return try lies(ergebnis.get()) }
    }

    private static func lies(_ aus: (Data, Int32)) throws -> Antwort {
        let (daten, code) = aus
        guard let a = try? JSONDecoder().decode(Antwort.self, from: daten) else {
            throw Fehler(text: T("Der Teil von Blatt, der PDFs schreibt, ist abgebrochen.", "The part of Blatt that writes PDFs quit unexpectedly."))
        }
        guard a.ok, code == 0 else { throw Fehler(code: a.code ?? "other", text: meldung(a.code, a.error)) }
        return a
    }

    /// Der Kern spricht nur Deutsch: auf Englisch steht statt seines Wortlauts ein Satz nach dem Code.
    nonisolated private static func meldung(_ code: String?, _ deutsch: String?) -> String {
        let englisch = switch code {
        case "io": "The file couldn’t be read or written."
        case "not_found": "The file couldn’t be found."
        case "verify": "The written file didn’t pass the safety check."
        case "password", "password_wrong": "The password is missing or incorrect."
        case "no_incremental": "This file can only be saved as a copy."
        default: "The PDF couldn’t be processed."
        }
        return T(deutsch ?? "Unbekannter Fehler.", englisch)
    }

    /// Die entschlüsselte Datei, nur über die Leitung, nie auf die Platte.
    nonisolated static func klartext(_ pfad: URL, passwort: String) throws -> Data {
        let (daten, code) = try starte(["plain", pfad.path], passwort: passwort)
        guard code == 0 else {
            let a = try? JSONDecoder().decode(Antwort.self, from: daten)
            throw Fehler(code: a?.code ?? "other", text: meldung(a?.code, a?.error))
        }
        return daten
    }

    /// Wartet, bis der Kern fertig ist. Geht auch neben dem Hauptthread.
    nonisolated static func starte(_ argumente: [String], passwort: String? = nil, eingabe: Data? = nil) throws -> (Data, Int32) {
        let p = Process()
        p.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("blatt-kern")
        p.arguments = (passwort == nil ? [] : ["--pw"]) + argumente
        let aus = Pipe()
        p.standardOutput = aus
        // Über die Leitung, nicht als Argument: Argumente sieht jedes Programm auf dem Mac.
        let ein = passwort == nil && eingabe == nil ? nil : Pipe()
        if let ein { p.standardInput = ein } else { p.standardInput = FileHandle.nullDevice }
        p.standardError = FileHandle.nullDevice
        // Nicht waitUntilExit: das ließe währenddessen weitere Eingaben herein.
        let fertig = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in fertig.signal() }
        do { try p.run() } catch { throw Fehler(text: T("Der Teil von Blatt, der PDFs schreibt, lässt sich nicht starten.", "The part of Blatt that writes PDFs couldn’t be started.")) }
        if let griff = ein?.fileHandleForWriting {
            _ = fcntl(griff.fileDescriptor, F_SETNOSIGPIPE, 1)      // ein abgestürzter Kern darf Blatt nicht mitreißen
            try? griff.write(contentsOf: Data((passwort.map { $0 + "\n" } ?? "").utf8) + (eingabe ?? Data()))
            try? griff.close()
        }
        let daten = aus.fileHandleForReading.readDataToEndOfFile()
        fertig.wait()
        return (daten, p.terminationStatus)
    }
}

/// Der Inhalt von /BlattSource.
private struct Quelle: Codable {
    var v = 1
    var kasten: Kasten
}

private struct Auftrag: Encodable {
    struct Neu: Encodable {
        let nm: String; let page: Int; let rect: [CGFloat]; var ap: String?; let source: String
        var kind: String?; var quads: [[CGFloat]]?; var color: [CGFloat]?; var text: String?
    }
    struct Wert: Encodable { let name: String; let value: String; var widget: Int? }
    struct Umbau: Encodable { let order: [Int]; let rotate: [String: Int] }
    let put: [Neu]
    let remove: [String]
    var fields: [Wert]?
    var pages: Umbau?
}

/// Eine frisch geöffnete Datei.
struct Dokument {
    /// Rand um den Rahmen, so weit zeichnet ein Feld höchstens darüber hinaus (wie auf dem Bildschirm).
    static let luft = KastenAnsicht.luft

    let url: URL
    let seiten: Seiten
    var kaesten: [Kasten] = []
    var namen: [UUID: String] = [:]
    var formular: [Formfeld] = []
    /// Die Datei, wie sie gelesen wurde: Quelle für Kopie und Export, auch wenn das Original
    /// inzwischen verschoben, gelöscht oder überschrieben wurde.
    var daten = Data()
    /// Geöffnet als Bild: das Original. `url` ist dann die private Arbeits-PDF.
    var bild: URL?
    var fremde: [Kern.Antwort.Fremde] = []
    var passwort: String?

    static func dieselbe(_ a: URL, _ b: URL) -> Bool {
        let a = a.resolvingSymlinksInPath(), b = b.resolvingSymlinksInPath()
        func kennung(_ u: URL) -> NSObject? {
            (try? URL(fileURLWithPath: u.path).resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier as? NSObject
        }
        if let x = kennung(a), let y = kennung(b) { return x.isEqual(y) }
        return a.standardizedFileURL.path == b.standardizedFileURL.path
    }

    /// PDF oder Bild.
    static func ladeDatei(_ url: URL, passwort: String? = nil) throws -> Dokument {
        guard Bild.ist(url) else { return try lade(url, passwort: passwort) }
        var d = try lade(Bild.alsPDF(url))
        d.bild = url.resolvingSymlinksInPath()
        return d
    }

    /// Die Datei für PDFKit. PDFKit zerlegt Umlaute im Passwort und weist damit normgerechte Dateien ab,
    /// nur dann entschlüsselt der Kern.
    static func entsperrt(_ daten: Data, pfad: URL, passwort: String?) throws -> PDFDocument {
        let unlesbar = Fehler(text: T("Die Datei ist kein lesbares PDF.", "The file isn’t a readable PDF."))
        guard let pdf = PDFDocument(data: daten) else { throw unlesbar }
        guard pdf.isLocked else { return pdf }
        guard let passwort else { throw Fehler(code: "password", text: T("Diese PDF braucht ein Passwort.", "This PDF requires a password.")) }
        if pdf.unlock(withPassword: passwort) { return pdf }
        guard let klar = PDFDocument(data: try Kern.klartext(pfad, passwort: passwort)) else { throw unlesbar }
        return klar
    }

    static func lade(_ adresse: URL, passwort: String? = nil) throws -> Dokument {
        let url = adresse.resolvingSymlinksInPath()     // sonst ersetzt das Sichern den Verweis statt der Datei
        guard let daten = try? Data(contentsOf: url) else { throw Fehler(code: "io", text: T("Die Datei lässt sich nicht lesen.", "The file can’t be read.")) }
        let kern = Kern.beginne(["open", url.path], passwort: passwort)     // neben PDFKit her statt danach
        let pdf = try entsperrt(daten, pfad: url, passwort: passwort)
        guard let seiten = Seiten(pdf) else { throw Fehler(text: T("Die PDF hat keine lesbaren Seiten.", "The PDF has no readable pages.")) }
        var d = Dokument(url: url, seiten: seiten, daten: daten)
        d.passwort = passwort
        let antwort = try kern()
        d.fremde = (antwort.marks ?? []).filter { $0.page >= 0 && $0.page < seiten.zahl && $0.rect.count == 4 }
        d.formular = Formfeld.ordne((antwort.fields ?? []).filter { $0.page >= 0 && $0.page < seiten.zahl && $0.rect.count == 4 })
        for n in antwort.annots ?? [] {
            // Was Blatt nicht versteht (andere Fassung), bleibt als Teil des Seitenbilds sichtbar.
            guard n.page >= 0, n.page < seiten.zahl, n.rect.count == 4, !d.namen.values.contains(n.nm),
                  let q = try? JSONDecoder().decode(Quelle.self, from: Data(n.source.utf8)), q.v == 1 else { continue }
            var k = q.kasten
            k.seite = n.page
            k.id = UUID(uuidString: String(n.nm.dropFirst("blatt-".count))) ?? UUID()
            if d.namen[k.id] != nil { k.id = UUID() }
            // Hat ein anderes Programm das Feld verschoben, gilt seine Stelle in der Datei.
            let r = CGRect(x: min(n.rect[0], n.rect[2]), y: min(n.rect[1], n.rect[3]), width: abs(n.rect[2] - n.rect[0]), height: abs(n.rect[3] - n.rect[1]))
            let dx = r.midX - k.rahmen.midX, dy = r.midY - k.rahmen.midY
            if k.marke == nil, abs(dx) > 0.5 || abs(dy) > 0.5 {
                k.rahmen = k.rahmen.offsetBy(dx: dx, dy: dy)
                if case .strich(let p) = k.art { k.art = .strich(p.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }) }
            }
            d.kaesten.append(k)
            d.namen[k.id] = n.nm
            seiten.verberge(n.nm, seite: n.page)
        }
        return d
    }

    // MARK: Schreiben

    /// Das Aussehen als einseitiges PDF, aufrecht wie zu sehen, mit demselben Code wie auf dem Bildschirm.
    private static func aussehen(_ k: Kasten, _ seiten: Seiten, nach url: URL) throws {
        let t = seiten.abbildung(k.seite), r = k.rahmen.applying(t)
        var blatt = CGRect(x: 0, y: 0, width: r.width + 2 * luft, height: r.height + 2 * luft)
        guard let c = CGContext(url as CFURL, mediaBox: &blatt, nil) else { throw Fehler(code: "io", text: T("Ein Feld ließ sich nicht zeichnen.", "A field couldn’t be drawn.")) }
        c.beginPDFPage(nil)
        c.translateBy(x: 0, y: blatt.height)
        c.scaleBy(x: 1, y: -1)
        c.translateBy(x: luft, y: luft)
        let vorher = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        Feldbild.zeichne(k, groesse: r.size, punkte: KastenAnsicht.punkte(k, sicht: r, abbildung: t))
        NSGraphicsContext.current = vorher
        c.endPDFPage()
        c.closePDF()
    }

    /// `alles`: die Datei wurde von außen geändert und der Nutzer will trotzdem in sie sichern.
    enum Ziel { case selbst(alles: Bool), kopie(URL), export(URL) }

    /// Stehen alle gesicherten Felder noch unverändert in der Datei auf der Platte?
    private static func felderDa(_ m: Modell) -> Bool {
        let felder = m.beruehrt.filter { name in m.werteDatei[name] != nil && m.formular.indices.contains { m.formular[$0].name == name && m.ort($0) != nil } }
        guard !m.original.isEmpty || !felder.isEmpty else { return true }
        guard let antwort = try? Kern.rufe(["open", m.url.path], passwort: m.passwort), let notizen = antwort.annots else { return false }
        let werte = Dictionary(Formfeld.ordne(antwort.fields ?? []).map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a })
        guard felder.allSatisfy({ werte[$0] == m.werteDatei[$0] }) else { return false }
        let da = Dictionary(notizen.map { ($0.nm, $0.source) }, uniquingKeysWith: { a, _ in a })
        return m.original.allSatisfy { k in
            guard let text = da[m.nm(k.id)], var q = try? JSONDecoder().decode(Quelle.self, from: Data(text.utf8)) else { return false }
            q.kasten.id = k.id; q.kasten.seite = k.seite; q.kasten.rahmen = k.rahmen
            if case .strich = k.art { q.kasten.art = k.art }
            return q.kasten == k
        }
    }

    /// Hat ein anderes Programm die Datei so ersetzt, dass gesicherte Felder darin fehlen?
    static func felderVerloren(_ m: Modell) -> Bool {
        guard let jetzt = try? Data(contentsOf: m.url), jetzt != m.datei else { return false }
        return !felderDa(m)
    }

    /// Schickt nur Neues und Geändertes. Der Stand gilt erst als gesichert, wenn der Kern ok gemeldet hat.
    /// Kopie und Export gehen immer von der gelesenen Datei aus, also von dem, was zu sehen ist.
    static func schreibe(_ m: Modell, _ ziel: Ziel) throws {
        let stand = m.stand()
        let werte = m.werte
        var felder = Set(werte.keys.filter { werte[$0] != m.werteDatei[$0] })
        var alles = false
        let blaetter = m.blaetter, war = m.originalJetzt
        let umgebaut = m.seitenGeaendert
        if case .selbst(let trotzdem) = ziel {
            alles = trotzdem
            guard let jetzt = try? Data(contentsOf: m.url) else {
                throw Fehler(code: "weg", text: T("Die Datei wurde verschoben, umbenannt oder gelöscht.", "The file was moved, renamed, or deleted."))
            }
            if !alles {
                if jetzt != m.datei {
                    if !umgebaut && stand == war && felder.isEmpty && felderDa(m) { return }
                    // Seitennummern von hier auf eine fremde Fassung anzuwenden, könnte die falschen Seiten löschen.
                    throw Fehler(code: umgebaut ? "fremde_seiten" : "fremd", text: "")
                }
                if !umgebaut && stand == war && felder.isEmpty { return }
            }
        }

        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("blatt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: ordner) }

        let alt = Dictionary(war.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let put = try stand.filter { alles || alt[$0.id] != $0 }.enumerated().map { i, k in
            let quelle = String(decoding: try JSONEncoder().encode(Quelle(kasten: k)), as: UTF8.self)
            if let marke = k.marke {        // ihr Aussehen baut der Kern
                let r = k.rahmen
                return Auftrag.Neu(nm: m.nm(k.id), page: k.seite, rect: [r.minX, r.minY, r.maxX, r.maxY], source: quelle,
                                   kind: marke.sorte.rawValue, quads: marke.zeilen, color: marke.rgb, text: k.text)
            }
            let ap = ordner.appendingPathComponent("\(i).pdf")
            try aussehen(k, m.seiten, nach: ap)
            let r = k.rahmen.insetBy(dx: -luft, dy: -luft)
            return Auftrag.Neu(nm: m.nm(k.id), page: k.seite, rect: [r.minX, r.minY, r.maxX, r.maxY], ap: ap.path, source: quelle)
        }
        let da = Set(stand.map { m.nm($0.id) })
        // In eine von außen geänderte Datei: auch alles entfernen, was Blatt je darin kannte und jetzt nicht mehr hat.
        let weg = alles ? m.bekannt.subtracting(da).sorted() : m.original.map { m.nm($0.id) }.filter { !da.contains($0) }
        if alles {
            // Nur Namen, die es in der neuen Fassung noch gibt.
            let dort = Set((try Kern.rufe(["open", m.url.path], passwort: m.passwort).fields ?? []).map(\.name))
            felder = felder.union(m.beruehrt).intersection(dort)
        }
        let neueWerte = felder.sorted().compactMap { name in
            m.zulaessig(name, werte[name] ?? "").map { wert -> Auftrag.Wert in
                // In der Reihenfolge, in der der Kern sie nach dem Umbau findet.
                let gleiche = m.formular.indices.filter { m.formular[$0].name == name && m.formular[$0].nr != nil && m.ort($0) != nil }
                    .sorted { (m.ort($0)!, $0) < (m.ort($1)!, $1) }.map { m.formular[$0] }
                guard !gleiche.isEmpty else { return Auftrag.Wert(name: name, value: wert) }
                let i = gleiche.firstIndex { $0.on == wert }
                return Auftrag.Wert(name: name, value: i.flatMap { gleiche[$0].echt } ?? "Off", widget: i ?? 0)
            }
        }
        let auftrag = ordner.appendingPathComponent("auftrag.json")
        let umbau = !umgebaut ? nil : Auftrag.Umbau(order: blaetter.compactMap { b in m.dateiBlaetter.firstIndex { $0.id == b.id } },
                                                    rotate: Dictionary(uniqueKeysWithValues: blaetter.enumerated().map { ("\($0.offset)", $0.element.dreh) }))
        try JSONEncoder().encode(Auftrag(put: put, remove: weg, fields: neueWerte.isEmpty ? nil : neueWerte, pages: umbau)).write(to: auftrag)

        func quelle() throws -> String {
            let q = ordner.appendingPathComponent("quelle.pdf")
            try m.datei.write(to: q)
            return q.path
        }
        switch ziel {
        case .selbst:
            try Kern.rufe(["save", m.url.path, auftrag.path], passwort: m.passwort)
            m.gesichert(stand, seiten: blaetter, werte: werte, nach: m.url)
        case .kopie(let z):
            try Kern.rufe(["save", quelle(), auftrag.path, "--out", z.path], passwort: m.passwort)
            m.gesichert(stand, seiten: blaetter, werte: werte, nach: z)
        case .export(let z):
            try Kern.rufe(["export", quelle(), auftrag.path, z.path], passwort: m.passwort)
            return
        }
        if !neueWerte.isEmpty { m.ladeSeitenNeu() }
    }
}
