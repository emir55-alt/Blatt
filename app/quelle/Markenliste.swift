// Alle Marken der Datei als großer Text neben dem Papier, nach Abschnitten, und als Seite für Heft.
import UniformTypeIdentifiers
import SwiftUI

struct Fundstelle: Identifiable, Equatable {
    let id: String, marke: UUID?        // fremde Marken haben keine und bleiben, wie sie sind
    let sorte: Marke.Sorte, farbe: Markenfarbe
    let auszug: String, notiz: String
    let seite: Int, oben: CGRect        // auf der Zeichenfläche
    let abschnitt: String?
}

enum Markenliste {
    static func baue(_ m: Modell) -> [Fundstelle] {
        // Überschriften mit ihrer Höhe, damit die Marke unter der richtigen steht.
        var koepfe: [(seite: Int, y: CGFloat, titel: String)] = []
        if let v = m.verzeichnis {
            for k in v.outline where k.level < 2 {
                guard let p = k.page, let i = m.jetzt(p) else { continue }
                let y = k.y.map { CGPoint(x: 0, y: $0).applying(v.pages[p].matrix.concatenating(m.seiten.abbildung(i))).y }
                koepfe.append((i, y ?? m.seiten.flaeche(i).minY, k.title))
            }
        }
        func abschnitt(_ i: Int, _ r: CGRect) -> String? { koepfe.last { ($0.seite, $0.y) <= (i, r.midY) }?.titel }

        var aus: [Fundstelle] = m.kaesten.compactMap { k in
            guard let q = k.marke else { return nil }
            let r = m.sicht(k)
            return Fundstelle(id: k.id.uuidString, marke: k.id, sorte: q.sorte, farbe: q.farbe, auszug: q.auszug, notiz: k.text, seite: k.seite, oben: r, abschnitt: abschnitt(k.seite, r))
        }
        for (n, f) in m.fremde.enumerated() {
            guard let i = m.jetzt(f.page), f.rect.count == 4 else { continue }
            let t = m.seiten.abbildung(i)
            let r = CGRect(ecken: f.rect).applying(t)
            guard let sorte = f.kind == "note" ? .highlight : Marke.Sorte(rawValue: f.kind) else { continue }
            let auszug = Marke.auszug(f.quads.compactMap { q in
                guard q.count == 8 else { return nil }
                let x = stride(from: 0, to: 8, by: 2).map { q[$0] }, y = stride(from: 1, to: 8, by: 2).map { q[$0] }
                // Etwas schmaler, sonst kommt die Nachbarzeile mit.
                let zeile = CGRect(ecken: [x.min()!, y.min()!, x.max()!, y.max()!])
                return m.seiten.text(i, zeile.insetBy(dx: 0, dy: zeile.height * 0.25)).trimmingCharacters(in: .whitespacesAndNewlines)
            })
            aus.append(Fundstelle(id: "f\(n)", marke: nil, sorte: sorte, farbe: .naechste(f.color ?? [1, 0.9, 0.3]), auszug: auszug, notiz: f.text, seite: i, oben: r, abschnitt: abschnitt(i, r)))
        }
        return aus.sorted { ($0.seite, $0.oben.minY, $0.oben.minX) < ($1.seite, $1.oben.minY, $1.oben.minX) }
    }

    // MARK: Heft

    /// Ein Blatt für Heft: Überschriften, Auszüge als Zitat, die eigene Notiz darunter.
    static func markdown(_ liste: [Fundstelle], titel: String, datei: URL, seite: (Int) -> String) -> String {
        func eineZeile(_ s: String) -> String { s.split(whereSeparator: \.isNewline).joined(separator: " ") }
        var t = "---\ntitel: \"\(titel.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\"\n---\n# \(titel)\n\n\(T("Aus", "From")) \(datei.lastPathComponent)\n"
        var vorher: String?
        for f in liste {
            if let a = f.abschnitt, a != vorher { t += "\n## \(eineZeile(a))\n"; vorher = a }
            t += "\n"
            if !f.auszug.isEmpty { t += "> \(geschuetzt(eineZeile(f.auszug))) (\(T("S.", "p.")) \(seite(f.seite)))\n" }
            if !f.notiz.isEmpty { t += (f.auszug.isEmpty ? "" : "\n") + f.notiz + (f.auszug.isEmpty ? " (\(T("S.", "p.")) \(seite(f.seite)))" : "") + "\n" }
        }
        return t
    }
    /// Code und Formeln aus dem PDF sollen Text bleiben und nicht als Markdown gelten.
    private static func geschuetzt(_ s: String) -> String {
        s.reduce(into: "") { t, z in if "\\*_`#[]<>~$|".contains(z) { t += "\\" }; t.append(z) }
    }

    static var wurzel: URL {
        if testbetrieb { return URL(fileURLWithPath: ProcessInfo.processInfo.environment["BLATT_HEFT"] ?? NSTemporaryDirectory()) }
        let w = UserDefaults(suiteName: "local.heft.app")?.string(forKey: "wurzel") ?? "~/Heft"
        return URL(fileURLWithPath: (w as NSString).expandingTildeInPath)
    }

    /// Ohne Heft-Ordner wird die Seite wie jede Datei gesichert.
    static var hatHeft: Bool { FileManager.default.fileExists(atPath: wurzel.path) }
    static var heftName: String { hatHeft ? T("Nach Heft", "Send to Heft") : T("Als Markdown sichern …", "Save as Markdown…") }

    /// Schreibt nie über etwas: Gibt es die Seite schon mit anderem Inhalt, kommt eine zweite daneben.
    static func nachHeft(_ s: Steuerung) {
        let m = s.m, fm = FileManager.default, w = wurzel
        let titel = T("Notizen zu ", "Notes on ") + s.quelle.deletingPathExtension().lastPathComponent
        let text = markdown(baue(m), titel: titel, datei: s.quelle) { m.druckseite($0) ?? "\($0 + 1)" }
        guard hatHeft else {
            s.waehleZiel(T("Als Markdown sichern", "Save as Markdown"), titel, art: UTType(filenameExtension: "md")!) { z in
                do { try Data(text.utf8).write(to: z, options: .atomic); m.melde(T("Als Markdown gesichert", "Saved as Markdown")) }
                catch { m.melde(T("Die Seite wurde nicht gesichert", "The page wasn’t saved")) }
            }
            return
        }
        // Liegt das PDF schon im Tresor, gehört die Seite daneben.
        let neben = s.quelle.deletingLastPathComponent().resolvingSymlinksInPath()
        let ordner = (neben.path + "/").hasPrefix(w.resolvingSymlinksInPath().path + "/") ? neben : w
        for n in 1...99 {
            let u = ordner.appendingPathComponent(titel + (n == 1 ? "" : " \(n)") + ".md")
            if let da = try? Data(contentsOf: u) {
                if da == Data(text.utf8) { m.melde(T("Steht schon in Heft: ", "Already in Heft: ") + u.deletingPathExtension().lastPathComponent); return }
                continue
            }
            do {
                try Data(text.utf8).write(to: u, options: .withoutOverwriting)
                m.melde(T("In Heft: ", "In Heft: ") + u.deletingPathExtension().lastPathComponent)
            } catch { if fm.fileExists(atPath: u.path) { continue }; m.melde(T("Heft lässt sich nicht beschreiben", "Heft can’t be written to")) }
            return
        }
    }
}

extension Markenfarbe {
    /// Für Marken anderer Programme: unsere Farbe mit dem ähnlichsten Farbton.
    static func naechste(_ c: [CGFloat]) -> Markenfarbe {
        guard c.count == 3 else { return .gelb }
        let f = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)
        guard f.saturationComponent > 0.08 else { return .gelb }
        return allCases.min { abstand($0, f) < abstand($1, f) }!
    }
    private static func abstand(_ m: Markenfarbe, _ f: NSColor) -> CGFloat {
        let d = abs(m.linie.hueComponent - f.hueComponent)
        return min(d, 1 - d)
    }
}

/// „Inhalt“ und „Notizen“ über der linken Spalte.
struct Spaltenwahl: View {
    let s: Steuerung, gliederung: Bool, marken: Bool
    var body: some View {
        HStack(spacing: 16) {
            if gliederung { knopf(T("Inhalt", "Contents"), false) }
            if marken { knopf(T("Notizen", "Notes"), true) }
        }
        .padding(.leading, 26).padding(.top, 58)
    }
    private func knopf(_ t: String, _ notizen: Bool) -> some View {
        let an = s.stand.zeigtMarken == notizen || !gliederung
        return Button { withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.panelIn) { s.stand.zeigtMarken = notizen } } label: {
            Text(t).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white.opacity(an ? 1 : 0.45))
                .scaleEffect(an ? 1.06 : 1, anchor: .leading).frame(height: 32).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.9)).accessibilityAddTraits(an ? .isSelected : [])
    }
}

struct MarkenSpalte: View {
    let s: Steuerung, liste: [Fundstelle]

    var body: some View {
        let wahl = s.m.wahl
        ScrollViewReader { rolle in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(liste.enumerated()), id: \.element.id) { i, f in
                        VStack(alignment: .leading, spacing: 0) {
                            if let a = f.abschnitt, i == 0 || liste[i - 1].abschnitt != a {
                                Text(a).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                                    .padding(.top, i == 0 ? 0 : 20).padding(.bottom, 4)
                            }
                            zeile(f, an: wahl != nil && f.marke == wahl)
                        }
                        .transition(.opacity)
                    }
                    wort(Markenliste.heftName) { Markenliste.nachHeft(s) }.padding(.leading, -12).padding(.top, 18)
                }
                .padding(.leading, 26).padding(.trailing, 18)
                .padding(.top, 112).padding(.bottom, 140)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0.1), .init(color: .black, location: 0.135), .init(color: .black, location: 0.86), .init(color: .clear, location: 0.98)], startPoint: .top, endPoint: .bottom))
            .onChange(of: wahl) { _, neu in
                guard let neu, liste.contains(where: { $0.marke == neu }) else { return }
                withAnimation(bewegungRuhig ? nil : NotchAnimations.lyricScroll) { rolle.scrollTo(neu.uuidString, anchor: UnitPoint(x: 0, y: 0.4)) }
            }
        }
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.panelIn, value: liste.map(\.id))
        .frame(width: Gliederung.breite)
    }

    private func zeile(_ f: Fundstelle, an: Bool) -> some View {
        Button { s.zeige(f) } label: {
            VStack(alignment: .leading, spacing: 5) {
                if !f.auszug.isEmpty { Text(auszug(f)).tracking(-0.3).lineSpacing(3).lineLimit(3) }
                if !f.notiz.isEmpty { Text(f.notiz).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.78)).lineLimit(4) }
                Text("\(T("Seite", "Page")) \(s.m.druckseite(f.seite) ?? "\(f.seite + 1)")").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.42))
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 9)
            .scaleEffect(an && !bewegungRuhig ? 1.05 : 1, anchor: .leading)
            .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open, value: an)
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.96))
        .accessibilityHint(T("Zeigt die Stelle", "Shows the passage"))
    }

    /// Der Auszug trägt seine Marke, wie auf dem Papier.
    private func auszug(_ f: Fundstelle) -> AttributedString {
        var a = AttributedString(f.auszug)
        a.font = .system(size: 17, weight: .bold)
        a.foregroundColor = .white
        switch f.sorte {
        case .highlight: a.backgroundColor = Color(nsColor: f.farbe.nacht)
        case .underline: a.underlineStyle = Text.LineStyle(pattern: .solid, color: Color(nsColor: f.farbe.linie))
        case .strike: a.strikethroughStyle = Text.LineStyle(pattern: .solid, color: Color(nsColor: f.farbe.linie))
        }
        return a
    }
}
