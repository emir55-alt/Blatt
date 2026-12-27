// Rollen und Zoomen übernimmt AppKit (NSScrollView mit magnification, auch mit zwei Fingern).
// Die Fläche darin rechnet immer in PDF-Punkten, Klicks werden von AppKit mit umgerechnet.
import SwiftUI
import AppKit

/// Hält die Seiten in der Mitte. Klicks neben den Seiten gehen an die Zeichenfläche.
final class MittelClip: NSClipView {
    /// So viel ist links für die Gliederung frei. Breites Papier schiebt sich darüber.
    var links: CGFloat = 0 { didSet { if links != oldValue { scroll(to: constrainBoundsRect(bounds).origin) } } }
    /// Meldet eine neue Breite, sobald sie wirklich gilt; die von SwiftUI gemeldete kommt früher.
    var breiteNeu: (() -> Void)?
    override func setFrameSize(_ n: NSSize) {
        let alt = frame.width
        super.setFrameSize(n)
        if alt != n.width, let b = breiteNeu { DispatchQueue.main.async(execute: b) }
    }
    override func constrainBoundsRect(_ p: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(p)
        guard let d = documentView else { return r }
        if d.frame.width < r.width {
            let l = links * r.width / max(frame.width, 1), frei = r.width - l
            r.origin.x = d.frame.width <= frei ? -(l + (frei - d.frame.width) / 2) : d.frame.width - r.width
        }
        if d.frame.height < r.height { r.origin.y = (d.frame.height - r.height) / 2 }
        return r
    }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { documentView?.acceptsFirstMouse(for: e) ?? false }
    override func mouseDown(with e: NSEvent) { documentView?.mouseDown(with: e) }
    override func mouseDragged(with e: NSEvent) { documentView?.mouseDragged(with: e) }
    override func mouseUp(with e: NSEvent) { documentView?.mouseUp(with: e) }
}

struct Rollflaeche: NSViewRepresentable {
    let rolle: NSScrollView
    func makeNSView(context: Context) -> NSScrollView { rolle }
    func updateNSView(_ v: NSScrollView, context: Context) {}
    /// Sonst misst SwiftUI über Auto Layout und läuft dafür durch jede Seite des Dokuments.
    func sizeThatFits(_ p: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? { p.replacingUnspecifiedDimensions() }

    static func baue(_ flaeche: Blattflaeche) -> NSScrollView {
        let s = NSScrollView()
        s.contentView = MittelClip()
        s.documentView = flaeche
        s.drawsBackground = false; s.contentView.drawsBackground = false
        s.hasVerticalScroller = false; s.hasHorizontalScroller = false; s.autohidesScrollers = true
        s.scrollerStyle = .overlay
        s.allowsMagnification = true; s.minMagnification = 0.5; s.maxMagnification = 4
        s.automaticallyAdjustsContentInsets = false
        return s
    }
}
