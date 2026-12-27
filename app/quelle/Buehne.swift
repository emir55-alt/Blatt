// Schwarz, darauf das Papier. Links der Inhalt, rechts der Stapel, unten eine Leiste aus Glas.
import SwiftUI
import AppKit

struct Buehne: View {
    let lage: Lage
    unowned let b: Blattfenster

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.gesture(WindowDragGesture()).allowsWindowActivationEvents(true)
            if let s = lage.steuerung {
                Leseplatz(s: s)
                    .id(ObjectIdentifier(s))
                    .scaleEffect(lage.regal && !bewegungRuhig ? 1.04 : 1)
                    .opacity(lage.regal ? 0 : 1)
                    .allowsHitTesting(!lage.regal)
                    .transition(.opacity)
            }
            if lage.regal { Regal(lage: lage, b: b).transition(.opacity.animation(.easeOut(duration: bewegungRuhig ? 0.15 : 0.26))) }
            // Als Auflage: Das Blatt ist höher als das Fenster und darf die Bühne nicht verschieben.
            Color.clear.allowsHitTesting(false).overlay(alignment: .topLeading) {
                if let f = lage.flug { Fliegend(f: f) { lage.flug = nil }.id(f.auf).transition(.identity) }
            }
            Kopfzeile(lage: lage, b: b)
        }
        .allowsWindowActivationEvents(testbetrieb ? true : nil)
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

struct Leseplatz: View {
    let s: Steuerung
    @State private var liste: [Eintrag] = []

    var body: some View {
        let st = s.stand, geteilt = st.zweite != nil, platz = s.stand.frei
        let marken = marken, spalte = !liste.isEmpty || !marken.isEmpty
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                Papier(s: s, links: geteilt || st.doppelt || !spalte ? 0 : Gliederung.breite)
                if let z = st.zweite {
                    Papier(s: z, links: 0).transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.trailing, Daumenkino.breite)
            .opacity(st.raster ? 0 : 1)
            .scaleEffect(st.raster && !bewegungRuhig ? 0.92 : 1)

            if spalte {
                let da = platz >= Gliederung.breite - 34 && !geteilt && !st.doppelt && !st.raster
                let notizen = !marken.isEmpty && (st.zeigtMarken || liste.isEmpty)
                ZStack(alignment: .topLeading) {
                    if notizen { MarkenSpalte(s: s, liste: marken).transition(wechsel(26)) }
                    else { Gliederung(s: s, liste: liste, unterWahl: !marken.isEmpty).transition(wechsel(-26)) }
                    if !marken.isEmpty { Spaltenwahl(s: s, gliederung: !liste.isEmpty, marken: true) }
                }
                    .compositingGroup()     // eine Ebene blendet, statt jede Zeile in jedem Bild neu zu zeichnen
                    .opacity(da ? 1 : 0).offset(x: da || bewegungRuhig ? 0 : -26).blur(radius: da ? 0 : 6)
                    .allowsHitTesting(da)
                    .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.panelIn, value: da)
            }
            if st.raster { Raster(s: s).transition(.opacity.combined(with: .scale(1.06))) }

            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.86), location: 0.45), .init(color: .black.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: 78).allowsHitTesting(false)

            DaumenkinoSicht(s: s, kapitel: kapitel, funde: funde, marken: marken.map { Farbstrich(seite: $0.seite, farbe: $0.farbe) })
                .frame(width: Daumenkino.breite).frame(maxWidth: .infinity, alignment: .trailing)
            Blaetterzahl(s: s).padding(.trailing, Daumenkino.breite - 4)
            Zeigehilfen(s: s)
            Leiste(s: s)
                .padding(.trailing, Daumenkino.breite)
                .padding(.leading, geteilt || st.doppelt || st.raster || !spalte ? 0 : min(platz, Gliederung.breite))
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .onChange(of: s.m.verzeichnis?.pages.count, initial: true) { liste = Inhaltsliste.baue(s.m) }
        .onChange(of: s.m.blaetter) { liste = Inhaltsliste.baue(s.m) }
    }

    /// shortcut: bei jeder Änderung neu gebaut, zwischenspeichern bei Tausenden Marken.
    private var marken: [Fundstelle] { Markenliste.baue(s.m) }
    private func wechsel(_ x: CGFloat) -> AnyTransition { bewegungRuhig ? .opacity : .opacity.combined(with: .offset(x: x)) }
    private var kapitel: [Int] { s.m.verzeichnis?.outline.isEmpty == false ? liste.filter { !$0.unter }.map(\.seite) : [] }
    private var funde: [Int] {
        _ = s.m.trefferZahl; _ = s.m.suchtext
        return s.m.sucheOffen ? s.flaeche.trefferAuf.keys.compactMap(s.m.jetzt).sorted() : []
    }
}

struct Papier: View {
    let s: Steuerung, links: CGFloat
    var body: some View {
        Rollflaeche(rolle: s.rolle)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in setze() }
            .onChange(of: links, initial: true) { setze() }
    }
    private func setze() {
        (s.rolle.contentView as? MittelClip)?.links = links
        DispatchQueue.main.async { s.lege(); s.neueBreite(); s.messe() }
    }
}

// MARK: Kopfzeile

/// Offene Dokumente als Titel. Der Strich darunter läuft mit der Vorderkante voraus und zieht die Hinterkante nach.
struct Kopfzeile: View {
    let lage: Lage
    unowned let b: Blattfenster
    @State private var lagen: [Int: CGRect] = [:]
    @State private var links: CGFloat = 0
    @State private var rechts: CGFloat = 0

    var body: some View {
        HStack(spacing: 22) {
            Button { b.regalUm() } label: {
                RegalZeichen(offen: lage.regal).frame(width: 34, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(pressedScale: 0.88)).help(T("Regal (⌘E)", "Shelf (⌘E)")).accessibilityLabel(T("Regal", "Shelf"))
            HStack(spacing: 22) {
                ForEach(Array(lage.reiter.enumerated()), id: \.element.kennung) { i, s in
                    let vorn = i == lage.aktiv
                    Button { b.waehle(i) } label: {
                        HStack(spacing: 6) {
                            Text(s.quelle.deletingPathExtension().lastPathComponent).lineLimit(1).truncationMode(.middle).frame(maxWidth: 200).fixedSize(horizontal: true, vertical: false)
                            if s.m.geaendert { Circle().fill(Farbe.offen).frame(width: 6, height: 6).transition(.scale).accessibilityLabel(T("Nicht gesichert", "Unsaved")) }
                        }
                        .font(.fira(14, .halbfett))
                        .opacity(vorn ? 1 : 0.45)
                        .frame(height: 30).contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle(pressedScale: 0.95))
                    .contextMenu { Button(T("Schließen", "Close")) { b.schliesse(i) } }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("kopf")) } action: { lagen[i] = $0; if i == lage.aktiv { ruecke(false) } }
                    .transition(.blurReplace)
                }
            }
            .compositingGroup()
            .opacity(lage.regal ? 0 : 1).offset(y: lage.regal && !bewegungRuhig ? -14 : 0)
            .allowsHitTesting(!lage.regal)
            Spacer(minLength: 0)
            if lage.regal { wort(T("Datei öffnen", "Open File")) { b.dialog() }.transition(.blurReplace) }
        }
        .padding(.leading, 98).padding(.trailing, 14)
        .frame(height: 56)
        .overlay(alignment: .topLeading) {
            Capsule().fill(.white).frame(width: max(0, rechts - links), height: 2)
                .offset(x: links, y: 45).opacity(lage.regal || lage.reiter.count < 2 ? 0 : 1)
        }
        .coordinateSpace(.named("kopf"))
        .background { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
        .onChange(of: lage.aktiv) { ruecke(true) }
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.panelIn, value: lage.reiter.count)
    }

    private func ruecke(_ sanft: Bool) {
        guard let z = lagen[lage.aktiv] else { return }
        guard sanft, !bewegungRuhig else { links = z.minX; rechts = z.maxX; return }
        let vor = z.minX > links
        withAnimation(vor ? NotchAnimations.indicatorTrail : NotchAnimations.indicatorLead) { links = z.minX }
        withAnimation(vor ? NotchAnimations.indicatorLead : NotchAnimations.indicatorTrail) { rechts = z.maxX }
    }
}

/// Drei Blätter, die im Regal stehen. Offen lehnen sie sich zurück.
struct RegalZeichen: View {
    let offen: Bool
    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<3) { i in
                RoundedRectangle(cornerRadius: 1).fill(.white.opacity(offen ? 1 : 0.7))
                    .frame(width: 4, height: [13, 16, 11][i])
                    .rotationEffect(.degrees(offen ? 0 : [0, 0, -14][i]), anchor: .bottomTrailing)
            }
        }
        .animation(bewegungRuhig ? nil : NotchAnimations.open, value: offen)
    }
}

// MARK: Zeiger auf dem Papier

/// Wohin ein Verweis führt, und der Kopierknopf am Code. Beides hängt an der Stelle, nicht am Zeiger.
struct Zeigehilfen: View {
    let s: Steuerung
    @State private var kopiert = ""

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let c = s.stand.code {
                    Button {
                        let z = s.flaeche.zwischenablage
                        z.clearContents(); z.setString(c.text, forType: .string)
                        withAnimation(NotchAnimations.open) { kopiert = c.id }
                    } label: {
                        HStack(spacing: 6) {
                            HakenForm().trim(from: 0, to: kopiert == c.id ? 1 : 0).stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                .frame(width: kopiert == c.id ? 12 : 0, height: 10)
                            Text(kopiert == c.id ? T("Kopiert", "Copied") : T("Code kopieren", "Copy Code")).contentTransition(.interpolate)
                        }
                        .font(.fira(13, .halbfett))
                        .padding(.horizontal, 12).frame(height: 28)
                        .dunklesGlas(10)
                    }
                    .buttonStyle(PressScaleStyle(pressedScale: 0.92))
                    .fixedSize()
                    // Rechts neben dem Block: dort steht nie Text, der Knopf verdeckt also nichts.
                    .offset(x: min(c.rahmen.maxX + 16, g.size.width - Daumenkino.breite - 140), y: max(66, c.rahmen.minY - 6))
                    .transition(.scale(0.7, anchor: .topLeading).combined(with: .blurReplace))
                    .id(c.id)
                    .onDisappear { kopiert = "" }
                }
                if let v = s.stand.verweis { karte(v, in: g.size) }
            }
        }
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open, value: s.stand.verweis?.id)
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open, value: s.stand.code?.id)
    }

    /// Ein Ausschnitt der Zielseite, der aus dem Verweis herauswächst.
    private func karte(_ v: Zeig, in g: CGSize) -> some View {
        let breit: CGFloat = v.bild == nil ? 300 : 440, hoch: CGFloat = v.bild.map { breit * CGFloat($0.height) / CGFloat($0.width) } ?? 58
        let oben = v.rahmen.minY - hoch - 14 > 66
        let x = min(max(16, v.rahmen.midX - breit * 0.4), g.width - Daumenkino.breite - breit - 8), y = oben ? v.rahmen.minY - hoch - 12 : v.rahmen.maxY + 12
        let anker = UnitPoint(x: (v.rahmen.midX - x) / breit, y: oben ? 1.04 : -0.04)
        return ZStack(alignment: .bottomTrailing) {
            if let bild = v.bild {
                Image(decorative: bild, scale: 2).resizable()
                Text(v.seite).font(.fira(30, .schmal)).tracking(-0.5)
                    .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 36)
                    .background(.black, in: .rect(cornerRadius: 9)).padding(10)
            } else {
                Text(v.text).font(.fira(14, .mittel)).lineLimit(2).foregroundStyle(.white).padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(.black)
            }
        }
        .frame(width: breit, height: hoch)
        .clipShape(.rect(cornerRadius: 14))
        .shadow(color: .black.opacity(0.45), radius: 30, y: 14).shadow(color: .black.opacity(0.35), radius: 3)
        .offset(x: x, y: y)
        .allowsHitTesting(false)
        .transition(.scale(0.35, anchor: UnitPoint(x: (x + anker.x * breit) / g.width, y: (y + anker.y * hoch) / g.height)).combined(with: .opacity))
        .id(v.id)
    }
}

struct HakenForm: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.08)); p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)) }
    }
}

/// Der Flug zwischen Regal und Leseplatz.
struct Fliegend: View {
    let f: Flug, fertig: () -> Void
    @State private var da = false
    @State private var weg = false
    var body: some View {
        let r = da ? f.nach : f.von
        Image(nsImage: f.bild).resizable().interpolation(.high)
            .frame(width: r.width, height: r.height)
            .shadow(color: .black.opacity(0.6), radius: da ? 4 : 30, y: 10)
            .offset(x: r.minX, y: r.minY)
            .opacity(weg ? 0 : 1)
            .allowsHitTesting(false)
            .onAppear {
                // Zurück liegt am Ziel dasselbe Bild im Regal, da braucht es kein Ausblenden.
                withAnimation(.spring(duration: 0.5, bounce: 0), completionCriteria: .logicallyComplete) { da = true } completion: { if !f.auf { fertig() } }
                if f.auf { withAnimation(.easeOut(duration: 0.22).delay(0.34)) { weg = true } completion: { fertig() } }
            }
    }
}
