// Das Regal: Die Dokumente stehen als große Blätter da, so dick, wie sie sind. Vorne steht, was dran ist.
import SwiftUI
import AppKit

/// Ohne `bild` wird das Titelblatt noch gelesen.
struct Buch: Identifiable, Equatable {
    let url: URL
    var umschlag: Umschlag?
    var id: String { url.path }
    var bild: NSImage? { umschlag?.bild }
    var name: String { umschlag?.titel ?? url.deletingPathExtension().lastPathComponent }
    var seiten: Int { umschlag?.seiten ?? 1 }
}

nonisolated struct Umschlag: @unchecked Sendable, Equatable {
    let stand: Date, bild: NSImage, titel: String?, seiten: Int

    static func stand(_ u: URL) -> Date? { (try? URL(fileURLWithPath: u.path).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }

    static func lies(_ url: URL, bild istBild: Bool) -> Umschlag? {
        guard let stand = stand(url) else { return nil }
        if istBild {
            let wie = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1270] as CFDictionary
            guard let q = CGImageSourceCreateWithURL(url as CFURL, nil), let c = CGImageSourceCreateThumbnailAtIndex(q, 0, wie) else { return nil }
            return Umschlag(stand: stand, bild: NSImage(cgImage: c, size: CGSize(width: c.width / 2, height: c.height / 2)), titel: nil, seiten: 1)
        }
        guard let d = CGPDFDocument(url as CFURL), d.isUnlocked, let s = d.page(at: 1) else { return nil }
        let quer = s.rotationAngle % 180 != 0, k = s.getBoxRect(.cropBox).size
        let g = quer ? CGSize(width: k.height, height: k.width) : k
        guard g.width > 0, g.height > 0 else { return nil }
        let mass = min(900 / g.width, 1800 / g.height), b = (g.width * mass).rounded(), h = (g.height * mass).rounded()
        guard b >= 1, h >= 1, let c = CGContext(data: nil, width: Int(b), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: b, height: h))
        c.scaleBy(x: mass, y: mass)
        c.concatenate(s.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: g), rotate: 0, preserveAspectRatio: true))
        c.drawPDFPage(s)
        guard let bild = c.makeImage() else { return nil }
        return Umschlag(stand: stand, bild: NSImage(cgImage: bild, size: CGSize(width: b / 2, height: h / 2)), titel: titel(d), seiten: d.numberOfPages)
    }

    /// Der Titel aus der Datei, wenn er nach einem Titel aussieht.
    private static func titel(_ d: CGPDFDocument) -> String? {
        var s: CGPDFStringRef?
        guard let i = d.info, CGPDFDictionaryGetString(i, "Title", &s), let s, let t = CGPDFStringCopyTextString(s) as String? else { return nil }
        let k = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return (3...60).contains(k.count) && k.range(of: #"microsoft|untitled|\.\w{2,4}$|_"#, options: [.regularExpression, .caseInsensitive]) == nil ? k : nil
    }
}

/// Die zuletzt offenen Dateien, die letzte vorn.
@Observable final class Buecher {
    private(set) var liste: [Buch] = []
    var nr: String?
    @ObservationIgnored var rahmen: [String: CGRect] = [:]
    @ObservationIgnored private var lager: [String: Umschlag] = [:]
    @ObservationIgnored private var kaputt: [String: Date] = [:]    // mit Kennwort oder unlesbar, bis sich die Datei ändert
    @ObservationIgnored private var liest: Task<Void, Never>?
    var gewaehlt: Buch? { liste.first { $0.id == nr } }
    /// Das vorderste Blatt und wo es steht, für den Flug.
    var vorne: (NSImage, CGRect)? {
        guard let b = gewaehlt, let bild = b.bild, let r = rahmen[b.id] else { return nil }
        return (bild, r)
    }

    /// Nimmt den Stand aus `Stellen` und liest fehlende Titelblätter nach, eins nach dem anderen.
    func lies() {
        // shortcut: zwölf Dateien, ein Titelblatt braucht rund 4,5 MB. Mehr, wenn jemand weiter zurück will.
        let dateien = Stellen.zuletzt(12).filter { kaputt[$0.path] == nil || kaputt[$0.path] != Umschlag.stand($0) }
        lager = lager.filter { k, _ in dateien.contains { $0.path == k } }
        rahmen = rahmen.filter { k, _ in dateien.contains { $0.path == k } }
        liste = dateien.map { Buch(url: $0, umschlag: lager[$0.path]) }
        if gewaehlt == nil { nr = liste.first?.id }
        lade(dateien)
    }

    /// Das Titelblatt einer offenen Datei, damit sie beim Zurückgehen gleich ins Regal fliegen kann.
    func bereite(_ u: URL) {
        guard lager[u.path] == nil else { return }
        let bild = Bild.ist(u)
        Task { [weak self] in
            if let neu = await Task.detached(priority: .utility, operation: { Umschlag.lies(u, bild: bild) }).value { self?.lager[u.path] = neu }
        }
    }

    /// Beim Lesen bleiben nur das vorderste Buch und seine Nachbarn, die anderen kommen beim Zurückgehen sanft nach.
    func raeume() {
        liest?.cancel()
        let i = liste.firstIndex { $0.id == nr } ?? 0
        for j in liste.indices where abs(j - i) > 2 { lager[liste[j].id] = nil; liste[j].umschlag = nil }
    }

    private func lade(_ dateien: [URL]) {
        liest?.cancel()
        liest = Task { [weak self] in
            for u in dateien {
                guard !Task.isCancelled, let self else { return }
                if let da = lager[u.path], da.stand == Umschlag.stand(u) { continue }
                let bild = Bild.ist(u)
                let neu = await Task.detached(priority: .userInitiated) { Umschlag.lies(u, bild: bild) }.value
                guard !Task.isCancelled else { return }
                nimm(u, neu)
            }
        }
    }

    private func nimm(_ u: URL, _ neu: Umschlag?) {
        guard let i = liste.firstIndex(where: { $0.url == u }) else { return }
        withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.content) {
            if let neu { lager[u.path] = neu; liste[i].umschlag = neu; return }
            kaputt[u.path] = Umschlag.stand(u)
            liste.remove(at: i)
            if nr == u.path { nr = liste.indices.contains(i) ? liste[i].id : liste.last?.id }
        }
    }

    func waehle(_ url: URL) { if liste.contains(where: { $0.id == url.path }) { nr = url.path } }
    func waehle(_ b: Buch) { withAnimation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.dropFlight) { nr = b.id } }
    func schritt(_ r: Int) {
        guard !liste.isEmpty else { return }
        waehle(liste[min(liste.count - 1, max(0, (liste.firstIndex { $0.id == nr } ?? 0) + r))])
    }
}

struct Regal: View {
    let lage: Lage
    unowned let b: Blattfenster
    private static let links: CGFloat = 72, hoch = 0.74, oben = 0.38
    @State private var gelandet = false

    /// Wo das vorderste Blatt steht, auch bevor das Regal zu sehen ist.
    static func platz(_ bild: CGSize, in g: CGSize) -> CGRect {
        CGRect(x: links, y: g.height * oben, width: g.height * hoch * bild.width / max(bild.height, 1), height: g.height * hoch)
    }

    var body: some View {
        let l = lage.buecher
        GeometryReader { g in
            let hoch = g.size.height * Self.hoch
            ZStack(alignment: .topLeading) {
                Color.black.gesture(WindowDragGesture())
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 54) {
                        ForEach(l.liste) { buch($0, hoch: hoch, l) }
                        if l.liste.isEmpty { leeresBlatt(hoch: hoch) }
                    }
                    .scrollTargetLayout()
                    .frame(height: g.size.height * 0.62, alignment: .top)
                }
                .scrollIndicators(.never).scrollClipDisabled()
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: Binding { l.nr } set: { if let n = $0 { l.nr = n } }, anchor: .leading)
                .contentMargins(.leading, Self.links, for: .scrollContent)
                .contentMargins(.trailing, max(0, g.size.width - 460), for: .scrollContent)
                .frame(height: g.size.height * 0.62)
                .offset(y: g.size.height * Self.oben + (gelandet || bewegungRuhig ? 0 : 70))
                titel(l).padding(.leading, Self.links - 3).padding(.trailing, 60).padding(.top, g.size.height * 0.115)
                    .offset(y: gelandet || bewegungRuhig ? 0 : 18)
            }
        }
        .onAppear { withAnimation(bewegungRuhig ? nil : NotchAnimations.dropFlight) { gelandet = true } }
    }

    private func titel(_ l: Buecher) -> some View {
        ZStack(alignment: .topLeading) {
            if let u = l.gewaehlt {
                VStack(alignment: .leading, spacing: 10) {
                    Text(u.name.replacingOccurrences(of: "_", with: " "))
                        .font(.system(size: 68, weight: .bold)).tracking(-2.6).lineLimit(1).minimumScaleFactor(0.55)
                    Text(weiter(u)).font(.system(size: 19, weight: .medium)).opacity(0.62)
                }
                .id(u.id).transition(.blurReplace(.upUp))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(lage.ziehtDatei ? T("Loslassen zum Öffnen", "Release to open") : T("Zieh ein PDF hierher", "Drag a PDF here")).font(.system(size: 68, weight: .bold)).tracking(-2.6).lineLimit(1).minimumScaleFactor(0.55)
                    Text(T("Oder klick auf das leere Blatt und such eins aus.", "Or click the blank page and choose one.")).font(.system(size: 19, weight: .medium)).opacity(0.62)
                }
                .transition(.blurReplace(.upUp))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.content, value: l.nr)
        .allowsHitTesting(false)
    }

    /// Noch nichts gelesen: Ein leeres Blatt steht da und hebt sich, wenn eine Datei darüber schwebt.
    private func leeresBlatt(hoch: CGFloat) -> some View {
        Button { b.dialog() } label: {
            Rectangle().fill(.white).frame(width: hoch / 2.0.squareRoot(), height: hoch)
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.97))
        .offset(y: lage.ziehtDatei && !bewegungRuhig ? -26 : 0)
        .accessibilityLabel(T("Datei öffnen", "Open File"))
    }

    private func weiter(_ u: Buch) -> String {
        guard u.umschlag != nil else { return " " }
        let s = u.seiten == 1 ? T("1 Seite", "1 page") : T("\(u.seiten) Seiten", "\(u.seiten) pages")
        guard let st = Stellen.lies(u.url), st.id > 0, st.id < u.seiten else { return s }
        return T("Weiter auf Blatt \(st.id + 1) von \(u.seiten)", "Continue on page \(st.id + 1) of \(u.seiten)")
    }

    private func buch(_ u: Buch, hoch: CGFloat, _ l: Buecher) -> some View {
        let vorn = l.nr == u.id, form = u.bild?.size ?? CGSize(width: 210, height: 297), breit = hoch * form.width / form.height
        // Ein Strich je zehn Blatt, wie der Stapel beim Lesen.
        let lagen = min(26, max(1, u.seiten / 9))
        return Button {
            if vorn { b.oeffne(u.url, ab: l.vorne) } else { l.waehle(u) }
        } label: {
            HStack(alignment: .top, spacing: 0) {
                ZStack {
                    Color(white: 0.16)
                    if let bild = u.bild { Image(nsImage: bild).resizable().interpolation(.high).transition(.opacity) }
                }
                .frame(width: breit, height: hoch)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { l.rahmen[u.id] = $0 }
                    .opacity(vorn && lage.flug != nil ? 0 : 1)
                // Die Kanten rücken nach hinten zusammen und werden kürzer.
                Canvas { k, g in
                    for i in 0..<lagen {
                        let t = Double(i) / 14, x = 3 + 58 * (1 - exp(-t)), ab = 3 + 20 * (1 - exp(-t))
                        k.fill(Path(CGRect(x: x, y: ab, width: max(0.5, 1.6 * exp(-t * 0.7)), height: g.height)), with: .color(.white.opacity(0.85 * exp(-t * 0.8))))
                    }
                }
                .frame(width: 62, height: hoch).padding(.trailing, -62 * exp(-Double(lagen) / 14))
            }
            .overlay { Color.black.opacity(vorn ? 0 : 0.58) }
            .scaleEffect(vorn || bewegungRuhig ? 1 : 0.86, anchor: .bottomLeading)
            .offset(y: vorn ? 0 : 74)
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.97))
        .animation(bewegungRuhig ? NotchAnimations.reduced : NotchAnimations.dropFlight, value: vorn)
        .offset(y: lage.ziehtDatei && !bewegungRuhig ? 26 : 0)
        .accessibilityLabel(u.name).id(u.id)
    }
}
