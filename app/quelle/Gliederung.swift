// Der Inhalt als großer Text, wie ein Liedtext: Wo man liest, ist es hell, der Rest zieht mit.
import SwiftUI

/// Ein Eintrag der Gliederung. Dateien ohne Gliederung bekommen die erste Zeile jeder Seite.
struct Eintrag: Identifiable, Equatable { let id: Int, titel: String, unter: Bool, seite: Int, y: CGFloat?, kopf: Int }

enum Inhaltsliste {
    static func baue(_ m: Modell) -> [Eintrag] {
        guard let v = m.verzeichnis else { return [] }
        var aus: [Eintrag] = [], kopf = 0
        for k in v.outline where k.level < 2 {
            guard let p = k.page, let i = m.jetzt(p) else { continue }
            if k.level == 0 { kopf = aus.count }
            aus.append(Eintrag(id: aus.count, titel: k.title, unter: k.level > 0, seite: i, y: k.y, kopf: kopf))
        }
        if !aus.isEmpty { return aus }
        // Kopf- und Fußzeilen stehen auf vielen Blättern und sagen nichts: Es zählt die erste Zeile, die es nur einmal gibt.
        // „Seite 1 von 8“ und „Seite 2 von 8“ gelten als dieselbe Zeile.
        func muster(_ z: String) -> String { String(z.map { $0.isNumber ? "#" : $0 }).replacingOccurrences(of: "#+", with: "#", options: .regularExpression) }
        let zeilen = m.blaetter.map { b in
            v.pages[b.id].text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.filter(\.isLetter).count > 5 && !$0.hasSuffix(":") }
        }
        let oft = Dictionary(zeilen.flatMap { Set($0.map(muster)) }.map { ($0, 1) }, uniquingKeysWith: +)
        return zeilen.enumerated().compactMap { i, z in
            z.first { oft[muster($0)] == 1 }.map { Eintrag(id: i, titel: kurz($0), unter: false, seite: i, y: nil, kopf: i) }
        }
    }

    /// Höchstens 60 Zeichen, nie mitten im Wort.
    private static func kurz(_ z: String) -> String {
        guard z.count > 60 else { return z }
        let vorn = z.prefix(60)
        return vorn[..<(vorn.lastIndex(of: " ") ?? vorn.endIndex)].trimmingCharacters(in: .punctuationCharacters) + "\u{00A0}…"
    }

    static func jetzt(_ l: [Eintrag], seite: Int) -> Int? { l.last { $0.seite <= seite }?.id ?? l.first?.id }
    static func kapitel(_ m: Modell, bei i: Int) -> String? {
        m.verzeichnis?.outline.last { $0.level == 0 && ($0.page.flatMap(m.jetzt) ?? .max) <= i }?.title
    }
}

struct Gliederung: View {
    static let breite: CGFloat = 262
    let s: Steuerung, liste: [Eintrag], unterWahl: Bool

    var body: some View {
        let hier = Inhaltsliste.jetzt(liste, seite: s.m.seite), kopf = hier.flatMap { h in liste.first { $0.id == h }?.kopf }
        // Unterkapitel nur dort, wo man gerade ist.
        let zeigt = liste.filter { !$0.unter || $0.kopf == kopf }
        ScrollViewReader { rolle in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(zeigt) { e in
                        zeile(e, hell: e.id == hier || e.id == kopf, genau: e.id == hier)
                            .id(e.id)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -10)), removal: .opacity))
                    }
                }
                .padding(.leading, 26).padding(.trailing, 14)
                .padding(.vertical, 330)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .mask(LinearGradient(stops: [.init(color: .clear, location: unterWahl ? 0.11 : 0.07), .init(color: .black, location: unterWahl ? 0.22 : 0.2), .init(color: .black, location: 0.8), .init(color: .clear, location: 0.98)], startPoint: .top, endPoint: .bottom))
            .onChange(of: hier, initial: true) { alt, neu in
                guard let neu else { return }
                if alt == neu { DispatchQueue.main.async { rolle.scrollTo(neu, anchor: UnitPoint(x: 0, y: 0.42)) } }
                else { withAnimation(bewegungRuhig ? nil : NotchAnimations.lyricScroll) { rolle.scrollTo(neu, anchor: UnitPoint(x: 0, y: 0.42)) } }
            }
        }
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.lyricScroll, value: hier)
        .frame(width: Self.breite)
    }

    private func zeile(_ e: Eintrag, hell: Bool, genau: Bool) -> some View {
        Button {
            if let y = e.y, let id = Optional(s.m.blaetter[e.seite].id) { s.gehe(zu: id, y: y) } else { s.springe(e.seite) }
        } label: {
            Text(e.titel)
                .font(.system(size: e.unter ? 14.5 : 23, weight: e.unter ? .medium : .bold))
                .tracking(e.unter ? 0 : -0.5)
                .lineSpacing(e.unter ? 0 : -1)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, e.unter ? 5 : 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.white.opacity(genau ? 1 : hell ? 0.92 : e.unter ? 0.5 : 0.34))
                .scaleEffect(genau && e.unter ? 1.05 : 1, anchor: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.96))
    }
}
