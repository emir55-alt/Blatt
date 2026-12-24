// Der Inhalt als Register: alle Kapitel mit Seite untereinander, das aktuelle ist eine weiße Fläche mit seinen Unterkapiteln.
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
    @Namespace private var raum

    var body: some View {
        let hier = Inhaltsliste.jetzt(liste, seite: s.m.seite), kopf = hier.flatMap { h in liste.first { $0.id == h }?.kopf }
        // Unterkapitel nur dort, wo man gerade ist.
        let zeigt = liste.filter { !$0.unter || $0.kopf == kopf }
        VStack(spacing: 0) {
            ScrollViewReader { rolle in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(zeigt) { e in
                            zeile(e, da: e.id == kopf, genau: e.id == hier)
                                .id(e.id)
                                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -10)), removal: .opacity))
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                }
                .scrollIndicators(.never)
                .mask(VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
                })
                // Passt alles hinein, bleibt das Register stehen. Sonst zieht es mit.
                .onChange(of: hier, initial: true) { alt, neu in
                    guard let neu else { return }
                    if alt == neu { DispatchQueue.main.async { rolle.scrollTo(neu, anchor: UnitPoint(x: 0, y: 0.42)) } }
                    else { withAnimation(bewegungRuhig ? nil : NotchAnimations.lyricScroll) { rolle.scrollTo(neu, anchor: UnitPoint(x: 0, y: 0.42)) } }
                }
            }
            Text(stand(kopf)).font(.fira(12)).monospacedDigit().foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.top, 7)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.15)).frame(height: 1) }
                .padding(.horizontal, 12).padding(.bottom, 12)
        }
        .padding(.top, unterWahl ? 90 : 46)
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.lyricScroll, value: hier)
        .frame(width: Self.breite)
    }

    private func stand(_ kopf: Int?) -> String {
        let von = T("von", "of")
        if s.m.verzeichnis?.outline.isEmpty != false { return "\(T("Seite", "Page")) \(s.m.seite + 1) \(von) \(s.m.blaetter.count), \(T("ohne Gliederung", "no outline"))" }
        let k = liste.filter { !$0.unter }
        return "\(T("Kapitel", "Chapter")) \((k.firstIndex { $0.id == kopf } ?? 0) + 1) \(von) \(k.count)"
    }

    private func zeile(_ e: Eintrag, da: Bool, genau: Bool) -> some View {
        Button {
            if let y = e.y, let id = Optional(s.m.blaetter[e.seite].id) { s.gehe(zu: id, y: y) } else { s.springe(e.seite) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(e.titel).lineLimit(da ? 2 : 1).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(s.m.druckseite(e.seite) ?? "\(e.seite + 1)").monospacedDigit().fixedSize()
            }
            .font(e.unter ? .fira(13, genau ? .halbfett : .normal) : .fira(14, da ? .halbfett : .mittel))
            .foregroundStyle(da ? .black : .white.opacity(genau ? 1 : e.unter ? 0.6 : 0.68))
            .padding(.leading, e.unter ? 22 : 10).padding(.trailing, 10)
            .padding(.vertical, da ? 4 : 0)
            .frame(minHeight: e.unter ? 20 : 23)
            .background { if da { RoundedRectangle(cornerRadius: 7).fill(.white).matchedGeometryEffect(id: "hier", in: raum) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.97))
        .help(e.titel)
        .accessibilityAddTraits(genau ? .isSelected : [])
    }
}
