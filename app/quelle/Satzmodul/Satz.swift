// Umbruch und Zeichnen, eine Kette für Anzeige, Eingabe und Export (TextKit 1 auf CoreText).
// Formeln bleiben als Quelltext im Speicher: ihre Zeichen werden unsichtbar, an ihre Stelle tritt
// ein Platzhalter in der Breite der gesetzten Formel. Deshalb bricht alles gleich um.
import AppKit

nonisolated enum Satz {
    static func schrift(_ i: Satzinhalt) -> NSFont {
        let g = CGFloat(i.groesse)
        var f = NSFont(name: i.schrift, size: g) ?? NSFont.systemFont(ofSize: g)
        if i.fett { f = NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) }
        if i.kursiv { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
        return f
    }

    static func farbe(_ i: Satzinhalt) -> NSColor {
        NSColor(srgbRed: i.farbe[0], green: i.farbe[1], blue: i.farbe[2], alpha: 1)
    }

    static func attribute(_ i: Satzinhalt) -> [NSAttributedString.Key: Any] {
        let f = schrift(i)
        var a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: farbe(i)]
        if i.kursiv && !f.fontDescriptor.symbolicTraits.contains(.italic) { a[.obliqueness] = 0.2 }     // Schrift ohne Kursive
        return a
    }

    /// `auswahl`: die Schreibmarke, falls gerade getippt wird. Die Formel darunter bleibt Quelltext.
    static func kette(_ i: Satzinhalt, breite: CGFloat, auswahl: NSRange? = nil) -> (NSTextStorage, SatzLayout, NSTextContainer) {
        let speicher = NSTextStorage(string: i.quelle, attributes: attribute(i))
        let lm = SatzLayout(i)
        lm.auswahl = auswahl
        let c = NSTextContainer(size: CGSize(width: breite, height: 1_000_000))
        c.lineFragmentPadding = 0
        lm.addTextContainer(c)
        speicher.addLayoutManager(lm)
        lm.setzeNeu()
        return (speicher, lm, c)
    }

    /// Breite und Höhe, die der Inhalt braucht. Eine leere Zeile zählt mit.
    static func mass(_ i: Satzinhalt, breite: CGFloat, auswahl: NSRange? = nil) -> CGSize {
        let (speicher, lm, c) = kette(i, breite: breite, auswahl: auswahl)
        lm.ensureLayout(for: c)
        var r = lm.usedRect(for: c)
        if i.quelle.isEmpty { r.size.height = lm.defaultLineHeight(for: schrift(i)) }
        else if i.quelle.hasSuffix("\n") { r = r.union(lm.extraLineFragmentUsedRect) }
        let rechts = max(r.maxX, lm.rechterRand)
        return withExtendedLifetime(speicher) { CGSize(width: ceil(rechts), height: ceil(r.maxY)) }
    }

    /// Die breiteste gesetzte Formel: schmaler darf das Feld nicht sein.
    static func mindestbreite(_ i: Satzinhalt, auswahl: NSRange? = nil) -> CGFloat {
        let (speicher, lm, _) = kette(i, breite: 100_000, auswahl: auswahl)
        return withExtendedLifetime(speicher) { ceil(lm.gesetzt.map(\.kasten.b).max() ?? 0) }
    }

    static func formeln(_ i: Satzinhalt) -> [NSRange] { Formelsuche.finde(i.quelle, i.mathe).map(\.range) }

    static func zeilen(_ i: Satzinhalt, breite: CGFloat) -> Int {
        let (speicher, lm, c) = kette(i, breite: breite)
        lm.ensureLayout(for: c)
        var n = 0, g = 0
        while g < lm.numberOfGlyphs {
            var r = NSRange()
            lm.lineFragmentRect(forGlyphAt: g, effectiveRange: &r)
            g = NSMaxRange(r); n += 1
        }
        return withExtendedLifetime(speicher) { n }
    }

    /// Zeichnet in den laufenden Kontext, y nach unten, Ursprung links oben.
    static func zeichne(_ i: Satzinhalt, breite: CGFloat) {
        let (speicher, lm, c) = kette(i, breite: breite)
        lm.ensureLayout(for: c)
        lm.drawGlyphs(forGlyphRange: lm.glyphRange(for: c), at: .zero)
        withExtendedLifetime(speicher) {}
    }

    /// Dasselbe in einen beliebigen CGContext mit y nach unten, etwa eine PDF-Seite.
    static func zeichne(_ i: Satzinhalt, breite: CGFloat, in k: CGContext) {
        let vorher = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: k, flipped: true)
        zeichne(i, breite: breite)
        NSGraphicsContext.current = vorher
    }
}

nonisolated final class SatzLayout: NSLayoutManager, NSLayoutManagerDelegate {
    var inhalt: Satzinhalt
    var auswahl: NSRange?               // nur beim Schreiben
    private(set) var gesetzt: [(range: NSRange, kasten: Satzkasten)] = []

    init(_ inhalt: Satzinhalt) {
        self.inhalt = inhalt
        super.init()
        delegate = self
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Welche Formeln gesetzt werden

    private func rechne() {
        guard let text = textStorage?.string else { gesetzt = []; return }
        var i = inhalt
        i.quelle = text
        let satz = Formelsatz(farbe: Satz.farbe(i).cgColor, fett: i.fett)
        let g = Formelsatz.groesse(neben: Satz.schrift(i))
        gesetzt = Formelsuche.finde(text, i.mathe)
            .filter { !amCursor($0.range, text as NSString) }
            .map { (range: $0.range, kasten: satz.setze($0.knoten, g)) }
    }

    /// Steht die Schreibmarke in dieser Formel, oder wird an ihr gerade weitergeschrieben?
    private func amCursor(_ r: NSRange, _ text: NSString) -> Bool {
        guard let a = auswahl else { return false }
        if a.length > 0 {
            return a.location < NSMaxRange(r) && NSMaxRange(a) > r.location && !(a.location <= r.location && NSMaxRange(a) >= NSMaxRange(r))
        }
        let c = a.location
        if c < r.location { return false }
        if c <= NSMaxRange(r) { return true }
        guard c <= text.length else { return false }
        let weiter = text.substring(with: NSRange(location: NSMaxRange(r), length: c - NSMaxRange(r)))
        if weiter.contains("\n") { return false }
        if weiter.filter({ $0 == "(" }).count > weiter.filter({ $0 == ")" }).count { return true }
        let rest = weiter.filter { $0 != " " }
        return !rest.isEmpty && rest.allSatisfy { "+-−·*/=<>~!≈≤≥≠→^_(".contains($0) }
    }

    /// Nach einer Änderung von Stil, Text oder Schreibmarke. Meldet, ob sich etwas verschoben hat.
    @discardableResult
    func setzeNeu(nurBeiWechsel: Bool = false) -> Bool {
        let alt = gesetzt.map(\.range)
        rechne()
        if nurBeiWechsel && alt == gesetzt.map(\.range) { return false }
        let alles = NSRange(location: 0, length: textStorage?.length ?? 0)
        invalidateGlyphs(forCharacterRange: alles, changeInLength: 0, actualCharacterRange: nil)
        invalidateLayout(forCharacterRange: alles, actualCharacterRange: nil)
        return true
    }

    override func processEditing(for ts: NSTextStorage, edited: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int, invalidatedRange: NSRange) {
        if auswahl != nil && edited.contains(.editedCharacters) { auswahl = NSRange(location: NSMaxRange(range), length: 0) }
        rechne()
        super.processEditing(for: ts, edited: edited, range: range, changeInLength: delta, invalidatedRange: NSRange(location: 0, length: ts.length))
    }

    private func formel(_ zeichen: Int) -> (range: NSRange, kasten: Satzkasten)? {
        gesetzt.first { NSLocationInRange(zeichen, $0.range) }
    }

    // MARK: Umbruch

    func layoutManager(_ lm: NSLayoutManager, shouldGenerateGlyphs glyphen: UnsafePointer<CGGlyph>, properties: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange bereich: NSRange) -> Int {
        guard !gesetzt.isEmpty else { return 0 }
        var neu = Array(UnsafeBufferPointer(start: properties, count: bereich.length))
        var geaendert = false
        for i in 0..<bereich.length {
            guard let f = formel(characterIndexes[i]) else { continue }
            neu[i] = characterIndexes[i] == f.range.location ? .controlCharacter : .null
            geaendert = true
        }
        guard geaendert else { return 0 }
        neu.withUnsafeBufferPointer { setGlyphs(glyphen, properties: $0.baseAddress!, characterIndexes: characterIndexes, font: font, forGlyphRange: bereich) }
        return bereich.length
    }

    func layoutManager(_ lm: NSLayoutManager, shouldUse aktion: NSLayoutManager.ControlCharacterAction, forControlCharacterAt i: Int) -> NSLayoutManager.ControlCharacterAction {
        formel(i)?.range.location == i ? .whitespace : aktion
    }

    func layoutManager(_ lm: NSLayoutManager, boundingBoxForControlGlyphAt g: Int, for c: NSTextContainer, proposedLineFragment r: NSRect, glyphPosition p: NSPoint, characterIndex i: Int) -> NSRect {
        NSRect(x: p.x, y: p.y, width: formel(i)?.kasten.b ?? 0, height: r.height)
    }

    func layoutManager(_ lm: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt i: Int) -> Bool {
        !gesetzt.contains { i > $0.range.location && i < NSMaxRange($0.range) }
    }

    /// Eine Zeile wird so hoch, wie ihre höchste Formel es braucht.
    func layoutManager(_ lm: NSLayoutManager, shouldSetLineFragmentRect rahmen: UnsafeMutablePointer<NSRect>, lineFragmentUsedRect benutzt: UnsafeMutablePointer<NSRect>,
                       baselineOffset linie: UnsafeMutablePointer<CGFloat>, in c: NSTextContainer, forGlyphRange bereich: NSRange) -> Bool {
        let zeichen = characterRange(forGlyphRange: bereich, actualGlyphRange: nil)
        let hier = gesetzt.filter { NSLocationInRange($0.range.location, zeichen) }
        guard !hier.isEmpty else { return false }
        let oben = ceil(hier.map(\.kasten.o).max()! + 1), unten = ceil(hier.map(\.kasten.u).max()! + 1)
        let mehrOben = max(0, oben - linie.pointee)
        let mehrUnten = max(0, unten - (rahmen.pointee.height - linie.pointee))
        linie.pointee += mehrOben
        rahmen.pointee.size.height += mehrOben + mehrUnten
        benutzt.pointee.size.height += mehrOben + mehrUnten
        return true
    }

    /// Wo ein Stück auf seiner Grundlinie beginnt.
    private func stelle(_ glyphe: Int) -> CGPoint {
        let zeile = lineFragmentRect(forGlyphAt: glyphe, effectiveRange: nil), p = location(forGlyphAt: glyphe)
        return CGPoint(x: zeile.minX + p.x, y: zeile.minY + p.y)
    }

    var rechterRand: CGFloat {
        gesetzt.map { stelle(glyphIndexForCharacter(at: $0.range.location)).x + $0.kasten.b }.max() ?? 0
    }

    // MARK: Zeichnen

    override func drawGlyphs(forGlyphRange bereich: NSRange, at ursprung: NSPoint) {
        super.drawGlyphs(forGlyphRange: bereich, at: ursprung)
        guard let k = NSGraphicsContext.current?.cgContext else { return }
        for f in gesetzt {
            let g = glyphIndexForCharacter(at: f.range.location)
            guard NSLocationInRange(g, bereich) else { continue }
            let p = stelle(g)
            f.kasten.zeichne(k, CGPoint(x: ursprung.x + p.x, y: ursprung.y + p.y))
        }
        if inhalt.unterstrichen { unterstreiche(bereich, ursprung, k) }
    }

    /// Unter jeder Zeile, bei Brüchen unter deren Nenner.
    private func unterstreiche(_ bereich: NSRange, _ ursprung: NSPoint, _ k: CGContext) {
        let g = CGFloat(inhalt.groesse)
        k.saveGState()
        k.setFillColor(Satz.farbe(inhalt).cgColor)
        enumerateLineFragments(forGlyphRange: bereich) { [self] zeile, benutzt, _, glyphen, _ in
            let zeichen = characterRange(forGlyphRange: glyphen, actualGlyphRange: nil)
            let tiefe = gesetzt.filter { NSLocationInRange($0.range.location, zeichen) }.map(\.kasten.u).max() ?? 0
            var rechts = benutzt.maxX
            for f in gesetzt where NSLocationInRange(f.range.location, zeichen) { rechts = max(rechts, stelle(glyphIndexForCharacter(at: f.range.location)).x + f.kasten.b) }
            guard rechts > benutzt.minX else { return }
            let linie = zeile.minY + location(forGlyphAt: glyphen.location).y
            k.fill(CGRect(x: ursprung.x + benutzt.minX, y: ursprung.y + linie + max(tiefe, g * 0.08) + g * 0.05, width: rechts - benutzt.minX, height: max(0.6, g * 0.06)))
        }
        k.restoreGState()
    }
}
