// Die Seiten des PDFs, nur gelesen. Hier liegt die EINE Abbildung zwischen PDF-Punkten und Zeichenfläche.
// Gezeichnet wird mit PDFKit: Es zeigt auch fremde Anmerkungen und Formularfelder. Blatts eigene
// Felder werden nur hier im Speicher entfernt, sie liegen als lebende Felder darüber.
import AppKit
import PDFKit

/// Eine Seite, wie sie jetzt liegt: `id` ist ihr Index beim Öffnen, `dreh` das /Rotate.
struct Blatt: Equatable, Codable { let id: Int; var dreh: Int }

final class Seiten {
    static let rand: CGFloat = 24, abstand: CGFloat = 20
    static let oben: CGFloat = 60       // die Titel liegen darüber
    static let unten: CGFloat = 96      // Platz für die Glasleiste unter der letzten Seite
    /// Zwei Seiten nebeneinander, die erste steht allein rechts wie in einem Buch.
    var doppelt = false { didSet { if oldValue != doppelt { lege() } } }

    var zahl: Int { seiten.count }
    /// Wie viele Seiten die Datei beim Öffnen hatte.
    var gesamt: Int { alle.count }
    private var alle: [PDFPage]        // nach `id`, auch gelöschte bleiben für das Widerrufen
    private var dok: PDFDocument
    private var seiten: [PDFPage]
    /// Der erkannte Text von Scans, nach `id`: Seiten nur mit unsichtbarem Text. Gezeichnet werden sie nie.
    private var schrift: [Int: PDFPage] = [:]
    private var ids: [Int]
    /// Mit Scans in der Datei läuft die Auswahl über diese Abschrift. Entsteht beim ersten Gebrauch.
    private var abschrift: PDFDocument?
    /// Zeichnet über das Seitenbild (geänderte Formularfelder).
    var ueber: (Int) -> Void = { _ in }
    private(set) var drehung: [Int]
    /// Linke obere Ecke jeder Seite auf der Zeichenfläche.
    private var ursprung: [CGPoint] = []
    private(set) var flaechenGroesse = CGSize.zero
    /// Beim Rollen in jedem Bild für viele Seiten gefragt, PDFKit rechnet sie sonst jedes Mal neu aus.
    private var masse: [CGSize] = []
    private var bilder: [Int: Vorschaubild] = [:]
    /// Hält PDFKits Seiten fest, solange im Hintergrund gezeichnet oder am Dokument geändert wird.
    private let sperre = NSRecursiveLock()

    /// Eine Seite zum Zeichnen neben dem Hauptthread.
    nonisolated struct Vorlage: @unchecked Sendable {
        fileprivate let seite: PDFPage, sperre: NSRecursiveLock, groesse: CGSize
        /// In einen Kontext mit y nach unten, dessen Ursprung an der linken oberen Seitenecke liegt.
        func zeichne(in k: CGContext) {
            k.saveGState()
            k.clip(to: CGRect(origin: .zero, size: groesse))
            // PDFKit erwartet y nach oben und dreht selbst.
            k.translateBy(x: 0, y: groesse.height)
            k.scaleBy(x: 1, y: -1)
            sperre.withLock { seite.draw(with: .cropBox, to: k) }
            k.restoreGState()
        }
    }
    func vorlage(_ i: Int) -> Vorlage { Vorlage(seite: seiten[i], sperre: sperre, groesse: anzeige(i)) }

    init?(_ d: PDFDocument) {
        let alle = (0..<d.pageCount).compactMap { d.page(at: $0) }
        guard !alle.isEmpty, alle.count == d.pageCount else { return nil }
        dok = d
        self.alle = alle
        seiten = alle
        ids = Array(alle.indices)
        drehung = seiten.map { ($0.rotation % 360 + 360) % 360 }
        lege()
    }

    var blaetter: [Blatt] { drehung.enumerated().map { Blatt(id: $0, dreh: $1) } }

    /// Neue Reihenfolge und Drehung, nur im Speicher. Auch das PDFDocument wird umgestellt,
    /// damit Textauswahl und Suche der Reihenfolge folgen. Es wird nie geschrieben.
    func ordne(_ b: [Blatt]) {
        sperre.lock(); defer { sperre.unlock() }
        // Vorschaubilder ziehen mit ihrer Seite um, gedrehte werden neu gezeichnet.
        var mit: [Int: Vorschaubild] = [:]
        for (neu, blatt) in b.enumerated() {
            if let alt = seiten.firstIndex(where: { $0 === alle[blatt.id] }), drehung[alt] == blatt.dreh { mit[neu] = bilder[alt] }
        }
        seiten = b.map { alle[$0.id] }
        ids = b.map(\.id); abschrift = nil
        drehung = b.map(\.dreh)
        while dok.pageCount > 0 { dok.removePage(at: dok.pageCount - 1) }
        for (i, s) in seiten.enumerated() {
            dok.insert(s, at: i)
            s.rotation = drehung[i]
        }
        bilder = mit
        lege()
    }

    /// Nimmt ein eigenes Feld aus dem Seitenbild (nur im Speicher, die Datei bleibt).
    /// Bei doppelten Namen hängt der Kern „~Seite~Nummer“ an, hier gilt der Teil davor.
    func verberge(_ nm: String, seite i: Int) {
        let name = String(nm.prefix { $0 != "~" })
        let eigen = PDFAnnotationKey(rawValue: "/BlattSource")
        // Nach dem Sichern kann der angehängte Name selbst in der Datei stehen, deshalb zuerst der ganze.
        func finde(_ n: String) -> PDFAnnotation? {
            seiten[i].annotations.first { $0.value(forAnnotationKey: eigen) != nil && ($0.value(forAnnotationKey: .name) as? String ?? "") == n }
        }
        if let a = finde(nm) ?? finde(name) { sperre.withLock { seiten[i].removeAnnotation(a) } }
    }

    /// Größe einer Seite, wie sie zu sehen ist.
    func anzeige(_ i: Int) -> CGSize { masse[i] }

    func flaeche(_ i: Int) -> CGRect { CGRect(origin: ursprung[i], size: anzeige(i)) }

    private func lege() {
        masse = seiten.indices.map { i in
            let c = seiten[i].bounds(for: .cropBox).size
            return drehung[i] % 180 == 0 ? c : CGSize(width: c.height, height: c.width)
        }
        let blatt = (0..<zahl).map { anzeige($0).width }.max()!
        if doppelt {
            var y = Self.oben
            ursprung = Array(repeating: .zero, count: zahl)
            for links in stride(from: -1, to: zahl, by: 2) {
                let paar = [links, links + 1].filter(gibt), hoch = paar.map { anzeige($0).height }.max()!
                for i in paar {
                    let g = anzeige(i)
                    ursprung[i] = CGPoint(x: i == links ? Self.rand + blatt - g.width : Self.rand + blatt + 2, y: y + (hoch - g.height) / 2)
                }
                y += hoch.rounded(.up) + Self.abstand
            }
            flaechenGroesse = CGSize(width: 2 * blatt + 2 + 2 * Self.rand, height: y - Self.abstand + Self.unten)
            return
        }
        let breit = blatt + 2 * Self.rand
        var y = Self.oben
        ursprung = (0..<zahl).map { i in
            let g = anzeige(i), p = CGPoint(x: ((breit - g.width) / 2).rounded(), y: y)
            y += g.height.rounded(.up) + Self.abstand
            return p
        }
        flaechenGroesse = CGSize(width: breit, height: y - Self.abstand + Self.unten)
    }

    /// PDF-Punkte der Seite nach Zeichenfläche (y nach unten), mit CropBox und Seitendrehung.
    /// Jede Umrechnung im Programm geht durch diese Funktion, zurück mit `.inverted()`.
    /// Den Zoom macht die Rollfläche.
    func abbildung(_ i: Int) -> CGAffineTransform {
        let c = seiten[i].bounds(for: .cropBox), o = ursprung[i]
        let w = c.width, h = c.height
        let t: CGAffineTransform = switch drehung[i] {
        case 90: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case 180: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
        case 270: CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: h, ty: w)
        default: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        }
        return CGAffineTransform(translationX: -c.minX, y: -c.minY)
            .concatenating(t)
            .concatenating(CGAffineTransform(translationX: o.x, y: o.y))
    }

    func gibt(_ i: Int) -> Bool { seiten.indices.contains(i) }

    /// Die Seiten, die ein Ausschnitt berührt. In einer Lücke die nächste.
    func sichtbar(_ r: CGRect) -> ClosedRange<Int> {
        let a = naechste(y: r.minY)
        var b = a
        while b + 1 < zahl, ursprung[b + 1].y < r.maxY { b += 1 }
        return a...b
    }

    func seite(bei p: CGPoint) -> Int? { (0..<zahl).first { flaeche($0).contains(p) } }

    /// Die Seite unter dem Punkt, sonst die mit dem kleinsten Abstand.
    func naechste(_ p: CGPoint) -> Int {
        func abstand(_ i: Int) -> CGFloat {
            let f = flaeche(i)
            return hypot(max(f.minX - p.x, 0, p.x - f.maxX), max(f.minY - p.y, 0, p.y - f.maxY))
        }
        return (0..<zahl).min { abstand($0) < abstand($1) }!
    }

    /// Die Seite, die einer Höhe auf der Zeichenfläche am nächsten ist.
    func naechste(y: CGFloat) -> Int { (0..<zahl).first { flaeche($0).maxY > y } ?? zahl - 1 }

    /// Die geänderten Formularfelder über einem Seitenbild aus dem Hintergrund.
    func zeichneDarueber(_ i: Int, in k: CGContext) {
        let vorher = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: k, flipped: true)
        ueber(i)
        NSGraphicsContext.current = vorher
    }

    // MARK: Formular

    func widget(_ i: Int, _ r: CGRect) -> PDFAnnotation? {
        guard i >= 0, i < zahl else { return nil }
        return seiten[i].annotations.first {
            $0.type == "Widget" && abs($0.bounds.minX - r.minX) < 1 && abs($0.bounds.minY - r.minY) < 1
                && abs($0.bounds.maxX - r.maxX) < 1 && abs($0.bounds.maxY - r.maxY) < 1
        }
    }

    func zeige(_ a: PDFAnnotation, seite i: Int, _ da: Bool) {
        sperre.lock(); defer { sperre.unlock() }
        if da, a.page == nil { seiten[i].addAnnotation(a) } else if !da, a.page != nil { seiten[i].removeAnnotation(a) }
    }

    func verwerfeBild(_ i: Int) { bilder[i]?.gilt = false }

    /// Dieselbe Datei nach dem Sichern.
    func lade(_ neu: PDFDocument, _ b: [Blatt]) -> Bool {
        let jetzt = (0..<neu.pageCount).compactMap { neu.page(at: $0) }
        guard jetzt.count == zahl, b.count == zahl else { return false }
        sperre.lock(); defer { sperre.unlock() }
        dok = neu; seiten = jetzt; abschrift = nil
        for i in 0..<zahl { alle[b[i].id] = jetzt[i]; seiten[i].rotation = drehung[i] }
        for i in bilder.keys { bilder[i]!.gilt = false }
        lege()
        return true
    }

    // MARK: Text

    /// Der PDF-Text zwischen zwei Punkten der Zeichenfläche.
    func auswahl(von a: Int, _ p: CGPoint, bis b: Int, _ q: CGPoint) -> PDFSelection? {
        guard let d = lesbar, let von = d.page(at: a), let bis = d.page(at: b) else { return nil }
        return d.selection(from: von, at: p.applying(abbildung(a).inverted()), to: bis, at: q.applying(abbildung(b).inverted()))
    }

    func text(_ i: Int, _ r: CGRect) -> String { lesbar?.page(at: i)?.selection(for: r)?.string ?? "" }

    func setze(schrift neu: [Int: PDFPage]) {
        schrift.merge(neu) { $1 }
        abschrift = nil
    }

    private var lesbar: PDFDocument? {
        if schrift.isEmpty { return dok }
        if let abschrift { return abschrift }
        sperre.lock(); defer { sperre.unlock() }
        let d = PDFDocument()
        for i in 0..<zahl {
            guard let s = (schrift[ids[i]] ?? seiten[i]).copy() as? PDFPage else { return nil }
            d.insert(s, at: i)
            s.rotation = drehung[i]
        }
        abschrift = d
        return d
    }

    /// Seite, Rechteck auf der Zeichenfläche und Text, Zeile für Zeile.
    func zeilen(_ a: PDFSelection) -> [(seite: Int, rahmen: CGRect, text: String)] {
        a.selectionsByLine().flatMap { zeile in
            zeile.pages.compactMap { s in
                guard let d = s.document, case let i = d.index(for: s), gibt(i) else { return nil }
                let r = zeile.bounds(for: s)
                return r.isEmpty ? nil : (i, r.applying(abbildung(i)), zeile.string ?? "")
            }
        }
    }

    // MARK: Vorschaubilder

    private struct Vorschaubild { let bild: NSImage; var gilt = true; var dran = 0 }
    private var zaehler = 0
    /// So viele Vorschaubilder bleiben im Speicher.
    static let vorschauen = 260

    /// Was für die Seitenleiste schon da ist, auch wenn es gerade veraltet.
    func vorschau(_ i: Int) -> NSImage? { bilder[i]?.bild }

    /// Zeichnet ein Vorschaubild im Hintergrund, falls es fehlt oder veraltet ist.
    func ladeVorschau(_ i: Int, breite: CGFloat) async {
        guard gibt(i) else { return }
        zaehler += 1
        if bilder[i]?.gilt == true { bilder[i]!.dran = zaehler; return }
        let v = vorlage(i), g = anzeige(i), seite = seiten[i], dreh = drehung[i]
        let k = await Task.detached(priority: .utility) {
            Zeichner.zeichne(v, teil: CGRect(origin: .zero, size: g), mass: breite * 2 / g.width, raum: nil)
        }.value
        // Inzwischen umsortiert oder gedreht: Der nächste Aufruf holt das richtige.
        guard let k, gibt(i), seiten[i] === seite, drehung[i] == dreh else { return }
        zeichneDarueber(i, in: k)
        guard let c = k.makeImage() else { return }
        bilder[i] = Vorschaubild(bild: NSImage(cgImage: c, size: vorschauMass(i, breite: breite)), dran: zaehler)
        if bilder.count > Self.vorschauen, let alt = bilder.min(by: { $0.value.dran < $1.value.dran }) { bilder[alt.key] = nil }
    }
    func vorschauMass(_ i: Int, breite: CGFloat) -> CGSize {
        let g = anzeige(i)
        return CGSize(width: breite, height: (g.height * breite / g.width).rounded())
    }

    /// Dieselbe Datei neu gelesen: Die alten Vorschaubilder stehen, bis die neuen da sind.
    func erbe(_ alt: Seiten) {
        bilder = alt.bilder.filter { gibt($0.key) }
        for i in bilder.keys { bilder[i]!.gilt = false }
    }

    /// Nur für den Test der Abbildung: dreht die Seite im Speicher. Die Datei wird nie geschrieben.
    func drehe(_ i: Int, um grad: Int) {
        sperre.lock(); defer { sperre.unlock() }
        drehung[i] = ((drehung[i] + grad) % 360 + 360) % 360
        seiten[i].rotation = drehung[i]
        bilder[i] = nil
        abschrift = nil
        lege()
    }
}
