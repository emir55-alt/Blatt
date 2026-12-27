// Eine Leiste aus Glas, die ihre Form der Aufgabe anpasst: lesen, suchen, ausfüllen, Ansicht, Seiten.
import SwiftUI
import AppKit

struct Leiste: View {
    let s: Steuerung
    private enum Art { case ruhe, suche, fund, marke, fuellen, ansicht, seiten, meldung }
    private var m: Modell { s.m }
    private var st: Stand { s.stand }
    private var art: Art {
        if m.meldung != nil { return .meldung }
        if st.raster { return .seiten }
        if m.sucheOffen, st.treffer { return .suche }
        if m.textGewaehlt || m.gewaehlt?.marke != nil { return .marke }
        if m.sucheOffen { return .fund }
        if st.leiste == .fuellen || m.wahl != nil || m.werkzeug != .auswahl { return .fuellen }
        return st.leiste == .ansicht ? .ansicht : .ruhe
    }
    private var feder: Animation { bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open }

    var body: some View {
        // Der Inhalt wechselt, das Glas bleibt dasselbe Stück und dehnt sich.
        ZStack(alignment: .bottom) {
            switch art {
            case .ruhe: ruhe.transition(.blurReplace)
            case .suche: Suchblatt(s: s).transition(.blurReplace)
            case .fund: fund.transition(.blurReplace)
            case .marke: Markieren(s: s).transition(.blurReplace)
            case .fuellen: Fuellen(s: s).transition(.blurReplace)
            case .ansicht: AnsichtWahl(s: s).transition(.blurReplace)
            case .seiten: seiten.transition(.blurReplace)
            case .meldung: Text(m.meldung ?? "").font(.fira(14, .halbfett)).padding(.horizontal, 22).frame(height: 52).transition(.blurReplace)
            }
        }
        .fixedSize()
        .clipShape(.rect(cornerRadius: 26))
        .dunklesGlas(26, dicht: art == .suche)
        .animation(feder, value: art)
        .onChange(of: m.suchRuf) { withAnimation(feder) { st.treffer = true } }
    }

    private var ruhe: some View {
        HStack(spacing: 4) {
            if st.verlauf.0 > 0 { pfeil(-1).transition(.scale(0.4).combined(with: .opacity)) }
            if st.verlauf.1 > 0 { pfeil(1).transition(.scale(0.4).combined(with: .opacity)) }
            Seitenangabe(m: m).padding(.leading, 12).padding(.trailing, 14)
            wort(T("Suchen", "Search")) { s.flaeche.oeffneSuche() }
            wort(T("Ausfüllen", "Fill")) { st.leiste = .fuellen }
            wort(T("Ansicht", "View")) { st.leiste = .ansicht }
        }
        .padding(.horizontal, 8).frame(height: 52)
        .animation(feder, value: st.verlauf.0 > 0).animation(feder, value: st.verlauf.1 > 0)
    }

    private func pfeil(_ r: Int) -> some View {
        Button { r < 0 ? s.zurueck() : s.vor() } label: {
            Winkel().stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 7, height: 13).scaleEffect(x: r < 0 ? 1 : -1)
                .frame(width: 34, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.84))
        .accessibilityLabel(r < 0 ? T("Zurück zur vorigen Stelle", "Back to previous location") : T("Vor zur nächsten Stelle", "Forward to next location"))
        .help(r < 0 ? T("Zurück zur vorigen Stelle", "Back to previous location") : T("Vor zur nächsten Stelle", "Forward to next location"))
    }

    private var fund: some View {
        HStack(spacing: 4) {
            Button { withAnimation(feder) { st.treffer = true }; m.suchRuf += 1 } label: {
                HStack(spacing: 10) {
                    Text(m.suchtext).font(.fira(14, .halbfett)).lineLimit(1)
                    Text(m.trefferZahl == 0 ? T("nichts gefunden", "no results") : T("\(m.trefferNr) von \(m.trefferZahl)", "\(m.trefferNr) of \(m.trefferZahl)"))
                        .font(.fira(14, .mittel)).monospacedDigit().foregroundStyle(Farbe.sand)
                }
                .frame(maxWidth: 320).fixedSize().padding(.horizontal, 12).frame(height: 36).contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(pressedScale: 0.95))
            fundPfeil(-1); fundPfeil(1)
            wort(T("Fertig", "Done")) { s.flaeche.schliesseSuche() }
        }
        .padding(.horizontal, 8).frame(height: 52)
    }

    private func fundPfeil(_ r: Int) -> some View {
        Button { s.flaeche.weitersuchen(r) } label: {
            Winkel().stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 7, height: 13).rotationEffect(.degrees(r < 0 ? 90 : -90))
                .frame(width: 34, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.84)).accessibilityLabel(r < 0 ? T("Vorige Fundstelle", "Previous match") : T("Nächste Fundstelle", "Next match"))
    }

    private var seiten: some View {
        HStack(spacing: 4) {
            Seitenangabe(m: m).padding(.leading, 12).padding(.trailing, 14)
            wort(T("Drehen", "Rotate")) { s.flaeche.dreheSeite(m.seite, um: 90) }
            wort(T("Löschen", "Delete")) { s.flaeche.loescheSeite(m.seite) }
            wort(T("Fertig", "Done")) { let i = m.seite; withAnimation(NotchAnimations.panelIn) { st.raster = false }; s.springe(i) }
        }
        .padding(.horizontal, 8).frame(height: 52)
    }
}

extension View {
    /// Glas, das auch über weißem Papier dunkel bleibt. Der Rand bricht, die Mitte lässt das Papier nur ahnen.
    /// `dicht`: wo lange Texte darauf stehen, darf der Text darunter nicht mitlesen.
    func dunklesGlas(_ r: CGFloat, dicht: Bool = false) -> some View {
        background(.black.opacity(dicht ? 0.93 : 0.74), in: .rect(cornerRadius: r))
            .glassEffect(.clear.interactive(), in: .rect(cornerRadius: r))
            .shadow(color: .black.opacity(0.3), radius: 22, y: 10)
    }
}

/// Ein Wort als Knopf. Wörter sagen genauer als Zeichen, was passiert.
func wort(_ t: String, _ tun: @escaping () -> Void) -> some View {
    Button { withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open) { tun() } } label: {
        Text(t).font(.fira(14, .halbfett)).fixedSize()
            .padding(.horizontal, 12).frame(height: 40).contentShape(Rectangle())
    }
    .buttonStyle(PressScaleStyle(pressedScale: 0.9))
}

struct Winkel: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)) }
    }
}

/// Die gedruckte Seitenzahl groß, daneben die Seite in der Datei, wenn sie anders ist.
struct Seitenangabe: View {
    let m: Modell
    var body: some View {
        let druck = m.druckseite(m.seite), datei = "\(m.seite + 1)", zahl = m.seiten.zahl
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(druck ?? datei).font(.fira(26, .schmal)).monospacedDigit().tracking(-0.4)
                .frame(minWidth: 26, alignment: .trailing)
            Text(druck == nil || druck == datei ? T("von \(zahl)", "of \(zahl)") : T("Blatt \(datei) von \(zahl)", "PDF page \(datei) of \(zahl)"))
                .font(.fira(13, .mittel)).monospacedDigit().opacity(0.6)
        }
        .fixedSize()
        .festerText()
        .accessibilityElement(children: .combine)
    }
}

// MARK: Suchen

private struct Suchblatt: View {
    let s: Steuerung
    @State private var steht = ScrollPosition()
    private var m: Modell { s.m }
    private static let reihe: CGFloat = 56, rand: CGFloat = 10
    private func hoehe(_ zahl: Int) -> CGFloat { min(372, CGFloat(zahl) * Self.reihe + 2 * Self.rand) }
    /// Die Stelle in der Mitte. Gerechnet statt über die Kennung gesucht: Dafür baute SwiftUI jede einzelne Zeile.
    private func mitte(_ nr: Int, _ zahl: Int) -> CGFloat {
        let h = hoehe(zahl), ganz = CGFloat(zahl) * Self.reihe + 2 * Self.rand
        return min(max(0, ganz - h), max(0, Self.rand + (CGFloat(nr) + 0.5) * Self.reihe - h / 2))
    }

    var body: some View {
        let zahl = m.trefferZahl, nr = m.trefferNr - 1
        VStack(spacing: 0) {
            if zahl > 0 {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<zahl, id: \.self) { i in ZStack { zeile(i, hier: i == nr) }.frame(height: Self.reihe) }
                    }
                    .padding(.vertical, Self.rand)
                }
                .scrollIndicators(.never)
                .scrollPosition($steht)
                .frame(height: hoehe(zahl))
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.09), .init(color: .black, location: 0.93), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .transition(.opacity)
            }
            HStack(spacing: 12) {
                Suchfeld(m: m, s: s, ruf: m.suchRuf)
                if !m.suchtext.isEmpty {
                    Text(m.verzeichnis == nil ? T("liest noch", "still reading") : m.scans > 0 ? T("\(zahl), liest noch", "\(zahl), still reading") : zahl == 0 ? T("nichts gefunden", "no results") : zahl == 1 ? T("1 Stelle", "1 match") : T("\(zahl) Stellen", "\(zahl) matches"))
                        .font(.fira(14, .mittel)).monospacedDigit().foregroundStyle(zahl > 0 ? Farbe.sand : .white.opacity(0.6)).fixedSize()
                }
                wort(T("Fertig", "Done")) { s.flaeche.schliesseSuche() }
            }
            .padding(.leading, 24).padding(.trailing, 8).frame(height: 56)
        }
        .frame(width: 580)
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open, value: min(zahl, 7))
        .onAppear { steht.scrollTo(y: mitte(nr, zahl)) }
        .onChange(of: nr) { withAnimation(bewegungRuhig ? nil : NotchAnimations.lyricScroll) { steht.scrollTo(y: mitte(nr, zahl)) } }
        .onChange(of: m.suchtext) { steht.scrollTo(y: mitte(nr, zahl)) }
    }

    @ViewBuilder private func zeile(_ i: Int, hier: Bool) -> some View {
        let _ = m.suchtext      // `flaeche.treffer` beobachtet SwiftUI nicht, sonst bliebe die Zeile beim Weitertippen alt
        if s.flaeche.treffer.indices.contains(i), let v = m.verzeichnis {
            let f = s.flaeche.treffer[i], seite = m.jetzt(f.id) ?? 0, (vor, wort, nach) = v.umgebung(f, weite: 46)
            Button {
                s.flaeche.weitersuchen(i - s.flaeche.trefferNr)
                withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open) { s.stand.treffer = false }
            } label: {
                HStack(spacing: 16) {
                    Text(m.druckseite(seite) ?? "\(seite + 1)")
                        .font(.fira(28, .schmal)).monospacedDigit().tracking(-0.4)
                        .foregroundStyle(hier ? Farbe.sand : .white).frame(width: 46, alignment: .trailing)
                    (Text(glatt(vor.count < 46 ? vor : String(vor.drop { !$0.isWhitespace }.drop(while: \.isWhitespace)))).foregroundStyle(.white.opacity(0.6)) + Text(wort).foregroundStyle(.white).fontWeight(.bold) + Text(glatt(nach.count < 46 ? nach : String(nach[..<(nach.lastIndex(where: \.isWhitespace) ?? nach.endIndex)]))).foregroundStyle(.white.opacity(0.6)))
                        .font(.fira(14)).lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 18).padding(.trailing, 24).frame(height: 56).contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(pressedScale: 0.97))
        }
    }
    /// Eine Zeile, und die Punktreihen aus Inhaltsverzeichnissen werden zu einem Auslassungszeichen.
    private func glatt(_ t: String) -> String {
        t.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: #"(\s*\.){3,}"#, with: " …", options: .regularExpression)
    }
}

private struct Suchfeld: NSViewRepresentable {
    let m: Modell
    let s: Steuerung
    let ruf: Int        // ⌘F: (wieder) hineinschreiben

    final class Feld: NSTextField {
        var ruf = -1
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.nimm() }
        }
        func nimm() { window?.makeFirstResponder(self); currentEditor()?.selectAll(nil) }
    }

    final class Helfer: NSObject, NSTextFieldDelegate {
        let s: Steuerung
        init(_ s: Steuerung) { self.s = s }
        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSTextField { s.flaeche.suche(f.stringValue) }
        }
        func control(_ c: NSControl, textView: NSTextView, doCommandBy befehl: Selector) -> Bool {
            switch befehl {
            case #selector(NSResponder.cancelOperation(_:)): s.flaeche.schliesseSuche()
            case #selector(NSResponder.insertNewline(_:)):
                withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open) { s.stand.treffer = false }
                s.flaeche.window?.makeFirstResponder(s.flaeche)
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Helfer { Helfer(s) }

    func makeNSView(context: Context) -> Feld {
        let f = Feld(string: m.suchtext)
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.placeholderString = T("Suchen", "Search")
        f.font = .fira(17, .mittel)
        f.usesSingleLineMode = true
        f.cell?.isScrollable = true
        f.delegate = context.coordinator
        f.ruf = ruf
        return f
    }

    func updateNSView(_ f: Feld, context: Context) {
        if f.ruf != ruf {
            f.ruf = ruf
            DispatchQueue.main.async { f.nimm() }
        }
    }
}

// MARK: Markieren

/// Text ist gewählt oder eine Marke: dieselbe Leiste, im zweiten Fall ändert sie, was schon da ist.
private struct Markieren: View {
    let s: Steuerung
    private var m: Modell { s.m }
    private var marke: Marke? { m.gewaehlt?.marke }
    private var feder: Animation { bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open }

    var body: some View {
        HStack(spacing: 2) {
            HStack(spacing: 2) {
                ForEach(Array(Markenfarbe.allCases.enumerated()), id: \.element) { i, f in
                    let an = marke?.farbe == f
                    Button { s.flaeche.markiere(nil, f) } label: {
                        // Ein Zug mit dem Marker, kein Farbpunkt.
                        Zug().fill(Color(nsColor: f.tag)).frame(width: 38, height: an ? 26 : 14)
                            .frame(width: 46, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle(pressedScale: 0.82))
                    .accessibilityLabel(f.name).accessibilityAddTraits(an ? .isSelected : []).help("\(f.name) (\(i + 1))")
                }
            }
            .padding(.leading, 4).padding(.trailing, 8)
            .animation(feder, value: marke?.farbe)
            linie(T("Unterstreichen (5)", "Underline (5)"), .underline, 9)
            linie(T("Durchstreichen (6)", "Strikethrough (6)"), .strike, 1)
            wort(T("Notiz", "Note")) { s.flaeche.schreibeNotiz() }.padding(.leading, 6)
            if marke == nil {
                wort(T("Kopieren", "Copy")) { s.flaeche.copy(nil) }
            } else {
                wort(T("Löschen", "Delete")) { m.loesche() }
            }
        }
        .padding(.horizontal, 8).frame(height: 52)
    }

    private func linie(_ t: String, _ sorte: Marke.Sorte, _ y: CGFloat) -> some View {
        let an = marke?.sorte == sorte
        return Button { s.flaeche.markiere(sorte) } label: {
            Text("Ab").font(.fira(15, .halbfett))
                .overlay { Rectangle().fill(Color(nsColor: (marke?.farbe ?? m.markenfarbe).tag)).frame(width: 24, height: an ? 3.5 : 2).offset(y: y) }
                .scaleEffect(an ? 1.18 : 1)
                .frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.84))
        .animation(feder, value: an)
        .accessibilityLabel(t).accessibilityAddTraits(an ? .isSelected : []).help(t)
    }

    /// Schräg angesetzt und abgehoben wie eine breite Markerspitze.
    struct Zug: Shape {
        func path(in r: CGRect) -> Path {
            let k = r.height * 0.28
            return Path { p in
                p.move(to: CGPoint(x: r.minX + k, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 1))
                p.addLine(to: CGPoint(x: r.maxX - k, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - 1))
                p.closeSubpath()
            }
        }
    }
}

// MARK: Ausfüllen

private struct Fuellen: View {
    let s: Steuerung
    private var m: Modell { s.m }
    private var stil: Stil { m.gewaehlt?.stil ?? m.vorgabe }

    var body: some View {
        HStack(spacing: 2) {
            werkzeug("Text", .text, m.werkzeug == .auswahl) { s.flaeche.waehle(.auswahl) }
            werkzeug(T("Stift", "Pen"), .stift, m.werkzeug == .stift) { s.flaeche.waehle(.stift) }
            werkzeug(T("Häkchen", "Checkmark"), .haken, m.werkzeug == .haken) { s.flaeche.waehle(.haken) }
            werkzeug(T("Unterschrift", "Signature"), .name, false) { s.flaeche.waehleUnterschrift() }
            HStack(spacing: 4) {
                ForEach(Stiftfarbe.allCases, id: \.self) { f in
                    let an = stil.farbe == f
                    Button { m.setzeStil(T("Farbe", "Color")) { $0.farbe = f } } label: {
                        // Auf schwarzem Glas braucht auch Schwarz einen Rand.
                        Circle().fill(Color(nsColor: f.ns)).overlay(Circle().strokeBorder(.white.opacity(an ? 1 : 0.4), lineWidth: an ? 2.5 : 1))
                            .frame(width: an ? 24 : 16, height: an ? 24 : 16).frame(width: 28, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle(pressedScale: 0.8)).accessibilityLabel(f.name).help(f.name)
                }
            }
            .padding(.horizontal, 10)
            .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open, value: stil.farbe)
            groesse(-1, 11)
            Text("\(Int(stil.groesse))").font(.fira(20, .schmal)).monospacedDigit().frame(width: 24)
            groesse(1, 17)
            wort(T("Fertig", "Done")) { m.wahl = nil; s.flaeche.waehle(.auswahl); s.stand.leiste = .ruhe }.padding(.leading, 6)
        }
        .padding(.horizontal, 8).frame(height: 68)
    }

    private func groesse(_ r: Int, _ g: CGFloat) -> some View {
        Button { s.groesseSchritt(r) } label: { Text("A").font(.fira(g, .halbfett)).frame(width: 26, height: 40).contentShape(Rectangle()) }
            .buttonStyle(PressScaleStyle(pressedScale: 0.82)).accessibilityLabel(r < 0 ? T("Kleinere Schrift", "Smaller text") : T("Größere Schrift", "Larger text"))
    }

    private func werkzeug(_ t: String, _ z: Strichzeichen.Art, _ an: Bool, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            VStack(spacing: 5) {
                Strichzeichen(art: z, an: an).frame(width: 30, height: 22)
                Text(t).font(.fira(12, .halbfett)).fixedSize()
            }
            .opacity(an ? 1 : 0.6).scaleEffect(an ? 1.06 : 1)
            .frame(width: t.count > 9 ? 84 : 66, height: 60).contentShape(Rectangle())
            .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open, value: an)
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.88)).accessibilityAddTraits(an ? .isSelected : [])
    }
}

/// Mit einem Strich gezeichnet, so wie das Werkzeug selbst. Beim Wählen zieht sich der Strich neu.
struct Strichzeichen: View {
    enum Art { case text, stift, haken, name }
    let art: Art, an: Bool
    @State private var bis: CGFloat = 1
    var body: some View {
        Strich(art: art).trim(from: 0, to: bis)
            .stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .onChange(of: an) { _, jetzt in
                guard jetzt, !bewegungRuhig else { return }
                bis = 0
                withAnimation(.easeOut(duration: 0.45)) { bis = 1 }
            }
    }
    private struct Strich: Shape {
        let art: Art
        func path(in r: CGRect) -> Path {
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
            return Path { k in
                switch art {
                case .text:
                    k.move(to: p(0.22, 0.95)); k.addLine(to: p(0.5, 0.05)); k.addLine(to: p(0.78, 0.95))
                    k.move(to: p(0.33, 0.62)); k.addLine(to: p(0.67, 0.62))
                case .stift:
                    k.move(to: p(0.02, 0.72))
                    k.addCurve(to: p(0.42, 0.3), control1: p(0.16, 0.05), control2: p(0.42, 0.0))
                    k.addCurve(to: p(0.58, 0.68), control1: p(0.42, 0.72), control2: p(0.28, 1.15))
                    k.addCurve(to: p(0.98, 0.35), control1: p(0.76, 0.35), control2: p(0.8, 0.9))
                case .haken:
                    k.move(to: p(0.2, 0.55)); k.addLine(to: p(0.42, 0.92)); k.addLine(to: p(0.82, 0.08))
                case .name:
                    k.move(to: p(0.02, 0.8))
                    k.addCurve(to: p(0.3, 0.12), control1: p(0.2, 0.7), control2: p(0.38, 0.3))
                    k.addCurve(to: p(0.3, 0.85), control1: p(0.16, -0.05), control2: p(0.14, 0.9))
                    k.addCurve(to: p(0.52, 0.5), control1: p(0.42, 0.8), control2: p(0.44, 0.45))
                    k.addCurve(to: p(0.68, 0.55), control1: p(0.56, 1.0), control2: p(0.64, 0.8))
                    k.addCurve(to: p(1.0, 0.6), control1: p(0.74, 0.95), control2: p(0.84, 0.7))
                }
            }
        }
    }
}

// MARK: Ansicht

private struct AnsichtWahl: View {
    let s: Steuerung
    @State private var knopf: CGRect = .zero
    private var st: Stand { s.stand }

    var body: some View {
        HStack(spacing: 2) {
            wahl(T("Eine Seite", "Single Page"), .eine, !st.doppelt && st.zweite == nil) { s.setzeDoppelt(false) }
            wahl(T("Zwei Seiten", "Two Pages"), .zwei, st.doppelt) { s.setzeDoppelt(true) }
            wahl(T("Geteilt", "Split"), .geteilt, st.zweite != nil) { s.geteiltUm() }
            wahl(T("Alle Seiten", "All Pages"), .alle, false) { st.raster = true }
            Button { s.nachtUm(ab: CGPoint(x: knopf.midX, y: knopf.midY)) } label: {
                let nacht = st.gewechselt >= 0 && Nacht.an
                bild(T("Nachtpapier", "Night Paper"), .nacht, nacht)
            }
            .buttonStyle(PressScaleStyle(pressedScale: 0.88))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { knopf = $0 }
            HStack(spacing: 0) {
                zoom(T("Kleiner", "Zoom Out"), false) { s.kleiner() }
                Text("\(Int((s.m.zoom * 100).rounded())) %").font(.fira(20, .schmal)).monospacedDigit().frame(width: 52)
                zoom(T("Größer", "Zoom In"), true) { s.groesser() }
            }
            .padding(.leading, 8)
            wort(T("Fertig", "Done")) { st.leiste = .ruhe }.padding(.leading, 4)
        }
        .padding(.horizontal, 8).frame(height: 76)
    }

    private func zoom(_ t: String, _ plus: Bool, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            ZStack { Capsule().frame(width: 13, height: 2.2); if plus { Capsule().frame(width: 2.2, height: 13) } }
                .frame(width: 32, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.8)).accessibilityLabel(t)
    }

    private func wahl(_ t: String, _ a: Papierzeichen.Art, _ an: Bool, _ tun: @escaping () -> Void) -> some View {
        Button { withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.panelIn) { tun() } } label: { bild(t, a, an) }
            .buttonStyle(PressScaleStyle(pressedScale: 0.88)).accessibilityAddTraits(an ? .isSelected : [])
    }

    private func bild(_ t: String, _ a: Papierzeichen.Art, _ an: Bool) -> some View {
        VStack(spacing: 6) {
            Papierzeichen(art: a, an: an).frame(width: 40, height: 30)
            Text(t).font(.fira(12, .halbfett)).fixedSize()
        }
        .opacity(an ? 1 : 0.62)
        .frame(width: 82, height: 68).contentShape(Rectangle())
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.open, value: an)
    }
}

/// Kleine Blätter, die so liegen wie nachher das Papier.
struct Papierzeichen: View {
    enum Art { case eine, zwei, geteilt, alle, nacht }
    let art: Art, an: Bool
    var body: some View {
        switch art {
        case .eine: blatt(21, 28)
        case .zwei: HStack(spacing: an ? 1 : 3) { blatt(18, 25); blatt(18, 25) }
        case .geteilt: HStack(spacing: an ? 5 : 3) { blatt(18, 28, ab: -5); blatt(18, 28, ab: 5) }
        case .alle: VStack(spacing: 3) { ForEach(0..<2) { _ in HStack(spacing: 3) { ForEach(0..<3) { _ in blatt(10, 13, zeilen: 0) } } } }
        case .nacht:
            ZStack {
                blatt(21, 28)
                Rectangle().fill(.black).frame(width: 19, height: 26).mask(alignment: .bottomTrailing) { Circle().frame(width: an ? 70 : 26, height: an ? 70 : 26).offset(x: 9, y: 9) }
            }.clipShape(.rect(cornerRadius: 1.5))
        }
    }
    private func blatt(_ b: CGFloat, _ h: CGFloat, zeilen: Int = 4, ab: CGFloat = 0) -> some View {
        RoundedRectangle(cornerRadius: 1.5).fill(.white).frame(width: b, height: h)
            .overlay { VStack(alignment: .leading, spacing: 2.6) { ForEach(0..<zeilen, id: \.self) { i in Rectangle().fill(.black.opacity(0.55)).frame(width: b * [0.62, 0.62, 0.5, 0.36][i], height: 1.2) } }.offset(y: ab * 0.6) }
            .clipShape(.rect(cornerRadius: 1.5))
    }
}
