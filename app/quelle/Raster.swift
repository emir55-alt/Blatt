// Alle Seiten nebeneinander. Ziehen ordnet um, die anderen rücken dabei schon zur Seite.
import SwiftUI
import AppKit

struct Raster: View {
    let s: Steuerung
    @State private var ordnung: [Int] = []          // `Blatt.id`
    @State private var zieht: (id: Int, weg: CGSize, ab: CGPoint)?
    @State private var sicht: ClosedRange<CGFloat> = 0...900
    @State private var wo = ScrollPosition(edge: .top)
    private static let breit: CGFloat = 128, luft: CGFloat = 30, rand: CGFloat = 60

    var body: some View {
        GeometryReader { g in
            let innen = g.size.width - Daumenkino.breite - 2 * Self.rand
            let n = max(2, Int((innen + Self.luft) / (Self.breit + Self.luft))), je = (innen + Self.luft) / CGFloat(n)
            let r = s.m.seiten.flaeche(s.m.seite).size, hoch = Self.breit * min(1.6, max(0.6, r.height / r.width)), zeile = hoch + 46
            let platz = { (i: Int) -> CGPoint in CGPoint(x: Self.rand + CGFloat(i % n) * je + (je - Self.luft - Self.breit) / 2, y: 84 + CGFloat(i / n) * zeile) }
            let liste = ordnung.isEmpty ? s.m.blaetter.map(\.id) : ordnung
            ScrollView {
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(height: 84 + CGFloat((liste.count + n - 1) / n) * zeile + 80)
                    ForEach(Array(liste.enumerated()).filter { i, id in platz(i).y + zeile > sicht.lowerBound - 200 && platz(i).y < sicht.upperBound + 200 || id == zieht?.id }, id: \.element) { i, id in
                        if let jetzt = s.m.jetzt(id) {
                            let fest = zieht?.id == id
                            Kachel(s: s, seite: jetzt, breit: Self.breit, hoch: hoch, hier: jetzt == s.m.seite, gehoben: fest)
                                .offset(x: fest ? zieht!.ab.x + zieht!.weg.width : platz(i).x, y: fest ? zieht!.ab.y + zieht!.weg.height : platz(i).y)
                                .zIndex(fest ? 1 : 0)
                                .animation(fest || bewegungRuhig ? nil : NotchAnimations.panelIn, value: i)
                                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("raster")).onChanged { v in
                                    if zieht == nil { ordnung = liste; withAnimation(NotchAnimations.press) { zieht = (id, .zero, platz(i)) } }
                                    zieht?.weg = v.translation
                                    let m = CGPoint(x: zieht!.ab.x + v.translation.width + Self.breit / 2 - Self.rand, y: zieht!.ab.y + v.translation.height + hoch / 2 - 84)
                                    let ziel = min(liste.count - 1, max(0, Int(m.y / zeile) * n + min(n - 1, max(0, Int(m.x / je)))))
                                    if let alt = ordnung.firstIndex(of: id), alt != ziel { ordnung.remove(at: alt); ordnung.insert(id, at: ziel) }
                                }.onEnded { _ in
                                    let von = s.m.jetzt(id) ?? 0, nach = ordnung.firstIndex(of: id) ?? von
                                    withAnimation(bewegungRuhig ? nil : NotchAnimations.panelIn) { zieht = nil }
                                    if von != nach { s.flaeche.verschiebeSeite(von, vor: nach > von ? nach + 1 : nach) }
                                    ordnung = []
                                })
                                .onTapGesture {
                                    if jetzt == s.m.seite { withAnimation(NotchAnimations.panelIn) { s.stand.raster = false } }
                                    s.springe(jetzt)
                                }
                        }
                    }
                }
                .coordinateSpace(.named("raster"))
            }
            .scrollIndicators(.never)
            .scrollPosition($wo)
            // In Schritten: Neu ausgewählt wird erst, wenn eine Reihe dazukommen kann, nicht in jedem Bild.
            .onScrollGeometryChange(for: ClosedRange<CGFloat>.self) { let r = $0.visibleRect; return (r.minY / 100).rounded(.down) * 100...(max(r.minY, r.maxY) / 100).rounded(.up) * 100 } action: { _, neu in sicht = neu }
            .onAppear { wo.scrollTo(y: max(0, platz(s.m.seite).y - g.size.height * 0.4)) }
        }
    }
}

private struct Kachel: View {
    let s: Steuerung, seite: Int, breit: CGFloat, hoch: CGFloat, hier: Bool, gehoben: Bool
    @State private var bild: NSImage?
    var body: some View {
        VStack(spacing: 8) {
            Group { if let bild { Image(nsImage: bild).resizable().aspectRatio(contentMode: .fit) } else { Color(cgColor: Nacht.papier) } }
                .frame(width: breit, height: hoch)
                .overlay { if hier { Rectangle().strokeBorder(.white, lineWidth: 3).padding(-7) } }
                .scaleEffect(gehoben ? 1.1 : 1).shadow(color: .black.opacity(gehoben ? 0.7 : 0), radius: 24, y: 16)
            HStack(spacing: 6) {
                Text(s.m.druckseite(seite) ?? "\(seite + 1)").font(.fira(17, .schmal)).monospacedDigit().opacity(hier ? 1 : 0.6)
                if s.m.geaendert(seite: seite) { Circle().fill(Farbe.offen).frame(width: 6, height: 6).accessibilityLabel(T("Nicht gesichert", "Unsaved")) }
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button(T("Nach links drehen", "Rotate Left")) { s.flaeche.dreheSeite(seite, um: -90) }
            Button(T("Nach rechts drehen", "Rotate Right")) { s.flaeche.dreheSeite(seite, um: 90) }
            Divider()
            Button(T("Seite löschen", "Delete Page")) { s.flaeche.loescheSeite(seite) }.disabled(s.m.blaetter.count < 2)
        }
        .task(id: [seite, s.m.drehstand, s.stand.gewechselt]) {
            await s.m.seiten.ladeVorschau(seite, breite: 120)
            if !Task.isCancelled { bild = s.m.seiten.vorschau(seite) }
        }
    }
}
