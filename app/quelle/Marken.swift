// Was auf dem PDF-Text selbst markiert ist: die Textauswahl zum Kopieren und die Fundstellen der Suche.
import AppKit
import PDFKit

/// Farbige Rechtecke über einer Seite, unter den Feldern. Als Formen, ohne eigenes Bild im Speicher.
final class MarkenAnsicht: NSView {
    var stellen: [(CGRect, NSColor)] = [] {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
            for (farbe, teile) in Dictionary(grouping: stellen, by: \.1) {
                let form = CAShapeLayer(), pfad = CGMutablePath()
                pfad.addRects(teile.map(\.0))
                form.path = pfad
                form.fillColor = farbe.cgColor
                layer?.addSublayer(form)
            }
            CATransaction.commit()
        }
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
}

extension Blattflaeche {
    func waehleText(von seite: Int, bis p: CGPoint) {
        let ziel = m.seiten.naechste(p)
        textwahl = m.seiten.auswahl(von: seite, anZeile(start, seite), bis: ziel, anZeile(imBlatt(p, ziel), ziel))
        if textwahl?.string?.isEmpty != false { textwahl = nil }
        textStellen = textwahl.map(m.seiten.zeilen) ?? []
        markiere()
    }

    private func anZeile(_ p: CGPoint, _ i: Int) -> CGPoint {
        guard let v = m.verzeichnis else { return p }
        let id = m.blaetter[i].id, t = v.pages[id].matrix.concatenating(m.seiten.abbildung(i))
        return v.anZeile(p.applying(t.inverted()), auf: id).applying(t)
    }

    func loescheTextwahl() {
        guard textwahl != nil else { return }
        textwahl = nil
        m.textGewaehlt = false
        textStellen = []
        markiere()
    }

    /// Der markierte Text, Code mit seinen Einzügen.
    var textwahlText: String? {
        guard let textwahl else { return nil }
        let stuecke = textStellen.map { z in
            let id = m.blaetter[z.seite].id
            return Verzeichnis.Stueck(id: id, rahmen: m.verzeichnis.map { z.rahmen.applying($0.pages[id].matrix.concatenating(m.seiten.abbildung(z.seite)).inverted()) } ?? .zero, text: z.text)
        }
        return m.verzeichnis?.kopie(stuecke) ?? textwahl.string
    }

    /// Stellt die Markierungen beider Arten neu auf, für das Sichtbare und zwei Seiten darum.
    func markiere() {
        let da = m.seiten.sichtbar(visibleRect)
        markiert = max(0, da.lowerBound - 2)...min(m.seiten.zahl - 1, da.upperBound + 2)
        var je: [Int: [(CGRect, NSColor)]] = [:]
        for i in markiert {
            let o = m.seiten.flaeche(i).origin
            for t in trefferAuf[m.blaetter[i].id] ?? [] {
                for r in trefferRechtecke(t, auf: i) {
                    je[i, default: []].append((r.offsetBy(dx: -o.x, dy: -o.y), AuswahlAnsicht.sand.withAlphaComponent(t == trefferNr ? 0.65 : 0.3)))
                }
            }
        }
        for z in textStellen where markiert.contains(z.seite) {
            let o = m.seiten.flaeche(z.seite).origin
            je[z.seite, default: []].append((z.rahmen.offsetBy(dx: -o.x, dy: -o.y), NSColor(srgbRed: 0.1, green: 0.45, blue: 0.95, alpha: 0.28)))
        }
        for (seite, v) in marken where je[seite] == nil { v.removeFromSuperview(); marken[seite] = nil }
        for (seite, stellen) in je {
            let v = marken[seite] ?? {
                let v = MarkenAnsicht(frame: m.seiten.flaeche(seite))
                marken[seite] = v
                addSubview(v, positioned: .above, relativeTo: papier)
                return v
            }()
            v.stellen = stellen
        }
    }

    /// Nach jedem Rollen und Zoomen.
    func gerollt() {
        zeichner.gleiche()
        guard !treffer.isEmpty || !textStellen.isEmpty else { return }
        let da = m.seiten.sichtbar(visibleRect)
        if !markiert.contains(da.lowerBound) || !markiert.contains(da.upperBound) { markiere() }
    }

    // MARK: Suche

    private func trefferRechtecke(_ nr: Int, auf seite: Int) -> [CGRect] {
        guard let v = m.verzeichnis else { return [] }
        let t = v.pages[treffer[nr].id].matrix.concatenating(m.seiten.abbildung(seite))
        return v.rechtecke(treffer[nr]).map { $0.applying(t) }
    }

    func oeffneSuche() {
        beendeTippen()
        m.sucheOffen = true
        m.suchRuf += 1
        if !m.suchtext.isEmpty && treffer.isEmpty { suche(m.suchtext) }
    }

    func schliesseSuche() {
        m.sucheOffen = false
        // Die Zahlen im Modell bleiben stehen: Die Leiste zeigt sie noch, während sie ausblendet. `oeffneSuche` zählt neu.
        treffer = []; trefferAuf = [:]; trefferNr = 0
        markiere()
        window?.makeFirstResponder(self)
    }

    /// Sucht ab der sichtbaren Seite.
    func suche(_ text: String) {
        m.suchtext = text
        sammle()
        trefferNr = treffer.firstIndex { (m.jetzt($0.id) ?? 0) >= m.seite } ?? 0
        zeigeTreffer()
    }

    /// Alle Fundstellen in der jetzigen Reihenfolge, ohne gelöschte Seiten.
    private func sammle() {
        let alle = Dictionary(grouping: m.verzeichnis?.finde(m.suchtext) ?? [], by: \.id)
        treffer = m.blaetter.flatMap { alle[$0.id] ?? [] }
        trefferAuf = Dictionary(grouping: treffer.indices, by: { treffer[$0].id })
    }

    /// Das Verzeichnis ist da oder die Seiten liegen anders: gleiche Suche noch einmal, ohne zu springen.
    func sucheNeu() {
        guard m.sucheOffen else { return }
        let nr = trefferNr
        sammle()
        trefferNr = treffer.indices.contains(nr) ? nr : 0
        m.trefferZahl = treffer.count; m.trefferNr = treffer.isEmpty ? 0 : trefferNr + 1
    }

    func weitersuchen(_ richtung: Int) {
        if !m.sucheOffen { oeffneSuche(); return }
        guard !treffer.isEmpty else { NSSound.beep(); return }
        trefferNr = (trefferNr + richtung + treffer.count) % treffer.count
        zeigeTreffer()
    }

    private func zeigeTreffer() {
        m.trefferZahl = treffer.count
        m.trefferNr = treffer.isEmpty ? 0 : trefferNr + 1
        if !treffer.isEmpty, let i = m.jetzt(treffer[trefferNr].id), let r = trefferRechtecke(trefferNr, auf: i).first {
            scrollToVisible(r.insetBy(dx: -60, dy: -90))
        }
        markiere()
    }

    // MARK: Verweise

    func verweis(bei p: CGPoint) -> Verzeichnis.Verweis? {
        guard let v = m.verzeichnis, let i = m.seiten.seite(bei: p) else { return nil }
        let s = v.pages[m.blaetter[i].id]
        let q = p.applying(s.matrix.concatenating(m.seiten.abbildung(i)).inverted())
        return s.links.last { $0.rahmen.contains(q) }
    }

    /// Das Seitenbild wurde neu geladen: alte Auswahlen gelten nicht mehr.
    func seitenNeu() {
        textwahl = nil
        m.textGewaehlt = false
        markenWeg()
        textStellen = []
        formBild = [:]
        marken.values.forEach { $0.removeFromSuperview() }
        marken = [:]
        baueSeiten()
        zeichneNeu(Array(0..<m.seiten.zahl))
        sucheNeu()
        markiere()
        aktualisiere()
    }
}
