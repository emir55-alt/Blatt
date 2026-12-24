// Die Felder, die Auswahl und das Widerrufen. Gesichert wird in Dokument.swift.
import SwiftUI
import AppKit
import PDFKit

@Observable final class Modell {
    var kaesten: [Kasten] = [] { didSet { if oldValue != kaesten { nachher() } } }
    var wahl: UUID? { didSet { if oldValue != wahl { nachher() } } }
    var werkzeug = Werkzeug.auswahl { didSet { if oldValue != werkzeug { nachher() } } }
    var vorgabe = Stil()            // Schrift, Größe und Farbe fürs nächste Feld
    var tippt = false
    /// Markierter Text der Datei, die Maus ist losgelassen: Die Leiste bietet die Farben an.
    var textGewaehlt = false
    var markenfarbe = Markenfarbe.gelb      // zuletzt benutzt, gilt für die nächste Marke
    @ObservationIgnored var schreibmarke: NSRange?   // beim Tippen: die Formel darunter zeigt den Quelltext
    var zoom: CGFloat = 1
    var seite = 0
    var meldung: String?
    var drehstand = 0               // zählt hoch, wenn die Vorschaubilder neu zu laden sind
    var sucheOffen = false
    var suchtext = ""
    var suchRuf = 0                 // ⌘F holt die Schreibmarke ins Suchfeld
    var trefferZahl = 0
    var trefferNr = 0
    /// Text, Code, Verweise und Gliederung der Datei. nil, solange es gelesen wird oder wenn es nicht geht.
    var verzeichnis: Verzeichnis?
    var liest = false
    /// So viele gescannte Seiten sind noch nicht erkannt.
    var scans = 0

    /// Die Formularfelder der Datei, ein Eintrag je Widget, und ihre Werte nach Namen.
    let formular: [Formfeld]
    var werte: [String: String] = [:] { didSet { if oldValue != werte { nachher() } } }
    private(set) var werteDatei: [String: String] = [:] { didSet { if oldValue != werteDatei { nachher() } } }
    @ObservationIgnored var beruehrt: Set<String> = []       // je geändert
    @ObservationIgnored var widgets: [Int: PDFAnnotation] = [:]
    @ObservationIgnored var ersetzt: Set<Int> = []           // Widgets, die Blatt selbst zeichnet
    @ObservationIgnored var tipptFeld: Int?
    @ObservationIgnored var neueSeiten: () -> Void = {}

    /// Die Seiten, wie sie jetzt liegen, und wie sie in der Datei liegen.
    private(set) var blaetter: [Blatt] = []
    private(set) var dateiBlaetter: [Blatt] = []
    /// Die in der Seitenleiste angeklickte Seite: Nur dann löscht Entf eine Seite.
    var seitenWahl: Int?

    var url: URL { didSet { if oldValue != url { umgezogen() } } }      // wechselt bei „Als Kopie sichern“
    @ObservationIgnored var umgezogen: () -> Void = {}
    var name: String { url.deletingPathExtension().lastPathComponent }
    /// Geöffnet als Bild, noch nicht als PDF gesichert.
    var bild: URL?
    var dateiname: String { bild?.lastPathComponent ?? "\(name).pdf" }
    let seiten: Seiten
    /// Der Stand in der Datei.
    private(set) var original: [Kasten] = []
    @ObservationIgnored private(set) var datei: Data           // die Datei, wie zuletzt gelesen oder gesichert
    @ObservationIgnored private(set) var bekannt: Set<String>  // jeder /NM, der je darin stand
    @ObservationIgnored private var namen: [UUID: String]      // /NM in der Datei
    /// Marken anderer Programme: nur zum Lesen. `page` ist die Seite in der Datei, also `Blatt.id`.
    let fremde: [Kern.Antwort.Fremde]
    @ObservationIgnored let passwort: String?
    /// Die Marke, deren Notiz gerade geschrieben wird.
    var notiz: UUID? { didSet { if oldValue != notiz { nachher() } } }
    @ObservationIgnored let undo = UndoManager()
    @ObservationIgnored var nachher: () -> Void = {}

    init(_ d: Dokument) {
        url = d.url; bild = d.bild; seiten = d.seiten; namen = d.namen
        datei = d.daten; bekannt = Set(d.namen.values)
        undo.groupsByEvent = false
        fremde = d.fremde; passwort = d.passwort
        formular = d.formular
        blaetter = d.seiten.blaetter
        dateiBlaetter = blaetter
        werte = Dictionary(d.formular.map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a })
        werteDatei = werte
        kaesten = d.kaesten
        original = d.kaesten
        sucheWidgets()
        seiten.ueber = { [weak self] in self?.zeichneFormular($0) }
    }

    func nm(_ id: UUID) -> String { namen[id] ?? "blatt-\(id.uuidString.lowercased())" }

    /// Der Kern hat diesen Stand geschrieben.
    func gesichert(_ stand: [Kasten], seiten: [Blatt], werte neu: [String: String], nach ziel: URL) {
        for k in stand { namen[k.id] = nm(k.id); bekannt.insert(nm(k.id)) }
        url = ziel
        if let neu = try? Data(contentsOf: ziel) { datei = neu }
        original = stand
        werteDatei = neu
        // Was nicht mehr in der Datei steht, lässt sich nicht zurückholen.
        if seiten.count < dateiBlaetter.count { undo.removeAllActions() }
        dateiBlaetter = seiten
        nachher()
    }

    /// Die Felder, wie sie in die Datei gehören, auch mitten im Schreiben: ohne leeres Feld,
    /// Formeln im gesetzten Maß. Der Schreibmodus bleibt.
    func stand() -> [Kasten] {
        var s = kaesten
        guard tippt, let i = index(wahl) else { return s }
        if s[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { s.remove(at: i) }
        else if !Satz.formeln(s[i].inhalt).isEmpty { passeAn(&s[i], gesetzt: true) }
        return s
    }

    var gewaehlt: Kasten? { kaesten.first { $0.id == wahl } }
    var seitenGeaendert: Bool { blaetter != dateiBlaetter }
    var geaendert: Bool { seitenGeaendert || kaesten != originalJetzt || werte != werteDatei }
    func geaendert(seite i: Int) -> Bool {
        guard blaetter.indices.contains(i) else { return false }
        return kaesten.filter { $0.seite == i } != originalJetzt.filter { $0.seite == i }
            || formular.indices.contains { ort($0) == i && werte[formular[$0].name] != werteDatei[formular[$0].name] }
            || !dateiBlaetter.contains(blaetter[i])      // gedreht
    }
    /// Der Stand in der Datei, auf die jetzigen Seitennummern umgeschrieben. Felder gelöschter Seiten fehlen.
    var originalJetzt: [Kasten] {
        guard seitenGeaendert else { return original }
        return original.compactMap { k in
            guard dateiBlaetter.indices.contains(k.seite), let i = blaetter.firstIndex(where: { $0.id == dateiBlaetter[k.seite].id }) else { return nil }
            var n = k
            n.seite = i
            return n
        }
    }
    /// Die Seite, auf der ein Widget jetzt liegt. nil: gelöscht.
    func ort(_ n: Int) -> Int? { blaetter.firstIndex { $0.id == formular[n].page } }
    /// Wo eine Seite (`Blatt.id`) jetzt liegt. nil: gelöscht.
    func jetzt(_ id: Int) -> Int? {
        if blaetter.indices.contains(id), blaetter[id].id == id { return id }
        return blaetter.firstIndex { $0.id == id }
    }
    /// Die Seitenzahl, wie sie im Buch steht („xii“, „39“).
    func druckseite(_ i: Int) -> String? { verzeichnis?.pages[blaetter[i].id].label }
    func index(_ id: UUID?) -> Int? { kaesten.firstIndex { $0.id == id } }

    // MARK: Seiten

    func dreheSeite(_ i: Int, um grad: Int) {
        guard blaetter.indices.contains(i) else { return }
        var neu = blaetter
        neu[i].dreh = (neu[i].dreh + grad + 360) % 360
        ordneSeiten(T("Seite drehen", "Rotate Page"), neu)
    }

    /// Die letzte Seite bleibt.
    func loescheSeite(_ i: Int) {
        guard blaetter.count > 1, blaetter.indices.contains(i) else { return }
        var neu = blaetter
        neu.remove(at: i)
        ordneSeiten(T("Seite löschen", "Delete Page"), neu)
    }

    /// `vor`: die Seite, vor der die gezogene landet, in der jetzigen Zählung.
    func verschiebeSeite(_ i: Int, vor: Int) {
        guard blaetter.indices.contains(i), vor != i, vor != i + 1 else { return }
        var neu = blaetter
        let b = neu.remove(at: i)
        neu.insert(b, at: min(max(vor > i ? vor - 1 : vor, 0), neu.count))
        ordneSeiten(T("Seite verschieben", "Move Page"), neu)
    }

    /// Felder ziehen mit ihrer Seite um und drehen sich mit ihr. Ein Schritt zum Widerrufen.
    private func ordneSeiten(_ titel: String, _ neu: [Blatt]) {
        let felder = kaesten.compactMap { k -> Kasten? in
            let alt = blaetter[k.seite]
            guard let i = neu.firstIndex(where: { $0.id == alt.id }) else { return nil }
            var n = k
            n.seite = i
            if k.marke != nil { return n }      // ihre Zeilen liegen im PDF fest
            let g = ((k.dreh ?? 0) + neu[i].dreh - alt.dreh + 360) % 360
            n.dreh = g == 0 ? nil : g
            return n
        }
        let vorher = (blaetter, kaesten)
        stelle(neu, felder)
        undo.beginUndoGrouping()
        registriereSeiten(titel, vorher.0, vorher.1)
        undo.endUndoGrouping()
    }

    /// Der Stand vor einem Absturz, als ein Schritt zum Widerrufen.
    func stelleHer(_ b: [Blatt], _ k: [Kasten], _ w: [String: String]) {
        guard !b.isEmpty, Set(b.map(\.id)).count == b.count, b.allSatisfy({ blaetter.indices.contains($0.id) }), k.allSatisfy({ b.indices.contains($0.seite) }) else { return }
        let vorher = (blaetter, kaesten)
        guard b != vorher.0 || k != vorher.1 || !w.isEmpty else { return }
        undo.beginUndoGrouping()
        stelle(b, k)
        registriereSeiten(T("Wiederherstellen", "Restore"), vorher.0, vorher.1)
        for (name, wert) in w where werte[name] != nil { setzeWert(name, wert) }
        undo.setActionName(T("Wiederherstellen", "Restore"))
        undo.endUndoGrouping()
    }

    private func registriereSeiten(_ titel: String, _ b: [Blatt], _ k: [Kasten]) {
        undo.registerUndo(withTarget: self) { m in
            MainActor.assumeIsolated {
                let jetzt = (m.blaetter, m.kaesten)
                m.stelle(b, k)
                m.registriereSeiten(titel, jetzt.0, jetzt.1)
            }
        }
        undo.setActionName(titel)
    }

    /// Seiten und Felder gemeinsam: Dazwischen passt nichts zusammen, also zeichnet erst am Ende jemand.
    private func stelle(_ b: [Blatt], _ k: [Kasten]) {
        let zeichne = nachher
        nachher = {}
        wahl = nil
        seiten.ordne(b)
        blaetter = b
        kaesten = k
        seite = min(seite, b.count - 1)
        if let w = seitenWahl { seitenWahl = min(w, b.count - 1) }
        nachher = zeichne
        neueSeiten()
    }

    // MARK: Lage

    /// Ein gedrehtes Feld rechnet aufrecht: Dies dreht um die Mitte seines Rahmens auf die Fläche.
    func lage(_ k: Kasten) -> CGAffineTransform {
        guard let g = k.dreh else { return .identity }
        let r = sicht(k)
        return CGAffineTransform(translationX: -r.midX, y: -r.midY).concatenating(.viertel(g))
            .concatenating(CGAffineTransform(translationX: r.midX, y: r.midY))
    }
    /// Der Rahmen, wie er vor der Drehung läge.
    func aufrecht(_ k: Kasten) -> CGRect { sicht(k).applying(lage(k).inverted()) }

    // MARK: Maße

    /// Der Rahmen, wie er auf der Zeichenfläche liegt.
    func sicht(_ k: Kasten) -> CGRect { k.rahmen.applying(seiten.abbildung(k.seite)) }
    func setze(_ k: inout Kasten, sicht r: CGRect) { k.rahmen = r.applying(seiten.abbildung(k.seite).inverted()) }

    /// Passt den Rahmen an den Inhalt an. Die linke obere Ecke bleibt, wo sie ist.
    func passeAn(_ k: inout Kasten, gesetzt: Bool = false) {
        let t = lage(k)
        var r = sicht(k).applying(t.inverted())
        let blatt = seiten.flaeche(k.seite).applying(t.inverted())
        switch k.art {
        case .text:
            let i = k.inhalt, marke = tippt && k.id == wahl && !gesetzt ? schreibmarke : nil
            let formel = Satz.mindestbreite(i, auswahl: marke)       // eine Formel bricht nie um
            if !k.festeBreite {
                let platz = max(40, blatt.maxX - r.minX - 8, formel + 1)
                let m = Satz.mass(i, breite: platz, auswahl: marke)
                r.size.width = min(platz, max(k.text.isEmpty ? 60 : 8, m.width + 1))
            }
            if formel > 0 {
                r.size.width = max(r.width, min(formel + 1, blatt.width))
                if r.maxX > blatt.maxX { r.origin.x = max(blatt.minX, blatt.maxX - r.width) }
            }
            r.size.height = Satz.mass(i, breite: r.width, auswahl: marke).height
            hebe(&r, auf: blatt)
        case .haken:
            r.size = CGSize(width: k.stil.groesse * 1.2, height: k.stil.groesse * 1.2)
        case .strich, .unterschrift, .marke:
            return
        }
        setze(&k, sicht: r.applying(t))
    }

    /// Unten ragt nichts über das Blatt, sonst fehlt es in der Datei. Höher als das Blatt: oben anlegen.
    func hebe(_ r: inout CGRect, auf blatt: CGRect) {
        if r.maxY > blatt.maxY { r.origin.y = max(blatt.minY, blatt.maxY - r.height) }
    }

    /// Ein neues Feld, dessen linke obere Ecke am Punkt `p` der Zeichenfläche liegt.
    func neu(_ art: Kasten.Art, seite: Int, bei p: CGPoint, stil: Stil) -> Kasten {
        var k = Kasten(seite: seite, art: art, stil: stil)
        setze(&k, sicht: CGRect(origin: p, size: CGSize(width: 1, height: 1)))
        passeAn(&k)
        return k
    }

    // MARK: Widerrufen

    /// Merkt sich den Stand vor einer Änderung als einen Schritt.
    func merke(_ vorher: [Kasten], _ titel: String) {
        guard vorher != kaesten else { return }
        undo.beginUndoGrouping()
        registriere(vorher, titel)
        undo.endUndoGrouping()
    }

    private func registriere(_ stand: [Kasten], _ titel: String) {
        undo.registerUndo(withTarget: self) { m in
            MainActor.assumeIsolated {
                let jetzt = m.kaesten
                m.kaesten = stand
                if m.index(m.wahl) == nil { m.wahl = nil }
                m.registriere(jetzt, titel)
            }
        }
        undo.setActionName(titel)
    }

    // MARK: Befehle

    func aendere(_ titel: String, _ tun: () -> Void) {
        let vorher = kaesten
        tun()
        if !tippt { merke(vorher, titel) }
    }

    /// Schrift, Größe oder Farbe aus der rechten Leiste. Gilt für das gewählte und das nächste Feld.
    func setzeStil(_ titel: String, _ aendern: (inout Stil) -> Void) {
        if gewaehlt?.marke != nil { return }
        if let i = index(wahl), !kaesten[i].istStrich, !kaesten[i].istUnterschrift {
            aendere(titel) {
                var k = kaesten[i]
                aendern(&k.stil)
                passeAn(&k)
                kaesten[i] = k
            }
            // Ein Häkchen hat die Größe seines Kästchens, die gilt nicht fürs nächste Textfeld.
            if kaesten[i].art == .haken { aendern(&vorgabe) } else { merkeVorgabe(kaesten[i].stil) }
        } else if let i = index(wahl) {
            aendere(titel) { aendern(&kaesten[i].stil) }
        } else {
            aendern(&vorgabe)
        }
    }

    /// Schrift, Größe und Farbe gelten fürs nächste Feld weiter, Fett, Kursiv und Unterstrichen nicht.
    func merkeVorgabe(_ s: Stil) {
        var v = s
        v.fett = false; v.kursiv = false; v.unterstrichen = false
        vorgabe = v
    }

    func schalte(_ titel: String, _ was: WritableKeyPath<Stil, Bool>) {
        guard let k = gewaehlt, k.art == .text else { return }
        let an = !k.stil[keyPath: was]
        setzeStil(titel) { $0[keyPath: was] = an }
    }

    /// Setzt das Feld gerade Mathematik?
    var zeigtFormel: Bool { gewaehlt.map { $0.art == .text && !Satz.formeln($0.inhalt).isEmpty } ?? false }

    /// „Als Formel“ und „Als Text“ überstimmen die Erkennung für dieses Feld.
    func schalteMathe() {
        guard let i = index(wahl), kaesten[i].art == .text else { return }
        let alsText = zeigtFormel
        aendere(alsText ? T("Als Text", "As Text") : T("Als Formel", "As Formula")) {
            var k = kaesten[i]
            if alsText {
                k.mathe = .text
            } else {
                k.mathe = .auto
                if Satz.formeln(k.inhalt).isEmpty { k.mathe = .formel }
            }
            passeAn(&k)
            kaesten[i] = k
        }
    }

    func dupliziere() {
        guard let i = index(wahl), kaesten[i].marke == nil else { return }
        aendere(T("Duplizieren", "Duplicate")) {
            var k = abgelegt(versetzt(kaesten[i], dx: 10, dy: 10))
            k.id = UUID()
            kaesten.append(k)
            wahl = k.id
        }
    }

    // MARK: Zwischenablage

    private static let feldart = NSPasteboard.PasteboardType("local.blatt.feld")

    func kopiere(_ brett: NSPasteboard) {
        // Wie auf dem Schirm, relativ zur Seite: Die Zielseite kann anders gedreht sein.
        guard var k = gewaehlt else { return }
        if let m = k.marke {
            brett.clearContents()
            brett.setString(m.auszug, forType: .string)
            return
        }
        let t = seiten.abbildung(k.seite), o = seiten.flaeche(k.seite).origin
        if case .strich(let p) = k.art { k.art = .strich(p.map { let q = $0.applying(t); return CGPoint(x: q.x - o.x, y: q.y - o.y) }) }
        k.rahmen = sicht(k).offsetBy(dx: -o.x, dy: -o.y)
        guard let daten = try? JSONEncoder().encode(k) else { return }
        brett.clearContents()
        brett.setData(daten, forType: Self.feldart)
        if !k.text.isEmpty { brett.setString(k.text, forType: .string) }
    }

    func schneideAus(_ brett: NSPasteboard) {
        guard let i = index(wahl), kaesten[i].marke == nil else { return }
        kopiere(brett)
        aendere(T("Ausschneiden", "Cut")) { kaesten.remove(at: i); wahl = nil }
    }

    func kannEinfuegen(_ brett: NSPasteboard) -> Bool { brett.availableType(from: [Self.feldart, .string]) != nil }

    /// Ein kopiertes Feld oder bloßer Text. `bei`: linke obere Ecke auf der Zeichenfläche,
    /// ohne Angabe auf `seite` an derselben Stelle wie das Original (auf derselben Seite leicht versetzt).
    func fuegeEin(_ brett: NSPasteboard, seite: Int, bei p: CGPoint?) {
        let blatt = seiten.flaeche(seite)
        var k: Kasten
        if let daten = brett.data(forType: Self.feldart), let feld = try? JSONDecoder().decode(Kasten.self, from: daten) {
            let r = feld.rahmen
            let versatz: CGFloat = feld.seite == seite ? 10 : 0
            let ziel = p ?? CGPoint(x: blatt.minX + r.minX + versatz, y: blatt.minY + r.minY + versatz)
            k = feld
            k.id = UUID()
            k.seite = seite
            setze(&k, sicht: CGRect(origin: ziel, size: r.size))
            if case .strich(let punkte) = k.art {
                let zurueck = seiten.abbildung(seite).inverted()
                k.art = .strich(punkte.map { CGPoint(x: $0.x + ziel.x - r.minX, y: $0.y + ziel.y - r.minY).applying(zurueck) })
            }
            k = abgelegt(k)
        } else if let text = brett.string(forType: .string), !text.isEmpty {
            k = neu(.text, seite: seite, bei: p ?? CGPoint(x: blatt.minX + 72, y: blatt.minY + 72), stil: vorgabe)
            k.text = text
            passeAn(&k)
            k = abgelegt(k)
        } else {
            return
        }
        aendere(T("Einfügen", "Paste")) { kaesten.append(k); wahl = k.id }
    }

    func loesche() {
        guard let i = index(wahl) else { return }
        aendere(kaesten[i].marke == nil ? T("Löschen", "Delete") : T("Marke löschen", "Delete Mark")) { kaesten.remove(at: i); wahl = nil }
    }

    func verschiebe(dx: CGFloat, dy: CGFloat) {
        guard let i = index(wahl), kaesten[i].marke == nil else { return }
        aendere(T("Verschieben", "Move")) { kaesten[i] = verschoben(kaesten[i], dx: dx, dy: dy) }
    }

    /// Um dx und dy auf der Zeichenfläche verschoben, auch über Seitenränder hinaus. Die Seite bleibt.
    func versetzt(_ k: Kasten, dx: CGFloat, dy: CGFloat) -> Kasten {
        var neu = k
        setze(&neu, sicht: sicht(k).offsetBy(dx: dx, dy: dy))
        if case .strich(let punkte) = k.art {
            let ex = neu.rahmen.minX - k.rahmen.minX, ey = neu.rahmen.minY - k.rahmen.minY
            neu.art = .strich(punkte.map { CGPoint(x: $0.x + ex, y: $0.y + ey) })
        }
        return neu
    }

    /// Wie `versetzt`, aber nie über den Seitenrand (Pfeiltasten).
    func verschoben(_ k: Kasten, dx: CGFloat, dy: CGFloat) -> Kasten {
        let r = sicht(k), blatt = seiten.flaeche(k.seite)
        let x = min(max(r.minX + dx, min(blatt.minX, r.minX)), max(blatt.maxX - r.width, r.minX))
        let y = min(max(r.minY + dy, min(blatt.minY, r.minY)), max(blatt.maxY - r.height, r.minY))
        return versetzt(k, dx: x - r.minX, dy: y - r.minY)
    }

    /// Loslassen nach dem Ziehen: Das Feld gehört der Seite unter seiner Mitte (in der Lücke der
    /// nächsten) und liegt danach ganz auf ihr. Auf dem Blatt bleibt es aufrecht, auch bei Drehung.
    func abgelegt(_ k: Kasten) -> Kasten {
        let r = sicht(k)
        let seite = seiten.naechste(CGPoint(x: r.midX, y: r.midY))
        let blatt = seiten.flaeche(seite)
        var ziel = r
        if k.istUnterschrift {      // passt sie nicht auf die Seite, wird sie im Ganzen kleiner
            let f = min(1, blatt.width / r.width, blatt.height / r.height)
            ziel.size = CGSize(width: r.width * f, height: r.height * f)
        }
        ziel.origin.x = max(blatt.minX, min(r.minX, blatt.maxX - ziel.width))
        ziel.origin.y = max(blatt.minY, min(r.minY, blatt.maxY - ziel.height))
        var neu = k
        neu.seite = seite
        setze(&neu, sicht: ziel)
        if case .strich(let punkte) = k.art {
            let alt = seiten.abbildung(k.seite), zurueck = seiten.abbildung(seite).inverted()
            neu.art = .strich(punkte.map {
                let q = $0.applying(alt)
                return CGPoint(x: q.x + ziel.minX - r.minX, y: q.y + ziel.minY - r.minY).applying(zurueck)
            })
        }
        // Breiter als die Seite (von einer quer liegenden auf eine hohe): schmaler machen und neu umbrechen.
        if k.art == .text && k.dreh == nil && ziel.width > blatt.width {
            ziel.size.width = blatt.width
            neu.festeBreite = true
            setze(&neu, sicht: ziel)
            passeAn(&neu)
            ziel.size = sicht(neu).size
            ziel.origin.y = max(blatt.minY, min(ziel.minY, blatt.maxY - ziel.height))
            setze(&neu, sicht: ziel)
        }
        return neu
    }

    func melde(_ text: String) {
        meldung = text
        meldeTakt?.cancel()
        meldeTakt = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { self?.meldung = nil }
        }
    }
    @ObservationIgnored private var meldeTakt: Task<Void, Never>?
}

extension CGAffineTransform {
    /// 90, 180 oder 270 Grad im Uhrzeigersinn (y nach unten), ohne Rundungsfehler.
    static func viertel(_ grad: Int) -> CGAffineTransform {
        switch grad {
        case 90: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
        case 180: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
        case 270: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
        default: .identity
        }
    }
}
