// Eine Feder für alles, was AppKit selbst bewegt. Sie startet immer vom jetzigen Wert mit dem jetzigen Tempo,
// lässt sich jederzeit umlenken oder festhalten und steht danach still.
import AppKit

final class Feder: NSObject {
    private(set) var wert: CGFloat
    private(set) var ziel: CGFloat
    private(set) var tempo: CGFloat = 0
    private var steif: CGFloat = 0, bremse: CGFloat = 0, genau: CGFloat = 0.01
    private var link: CADisplayLink?, zuletzt: CFTimeInterval = 0
    private weak var ansicht: NSView?
    private let neu: (CGFloat) -> Void
    var fertig: () -> Void = {}
    var laeuft: Bool { link != nil }

    init(_ ansicht: NSView, wert: CGFloat = 0, neu: @escaping (CGFloat) -> Void) {
        self.ansicht = ansicht; self.wert = wert; ziel = wert; self.neu = neu
    }

    func setze(_ w: CGFloat) { halt(); wert = w; ziel = w; tempo = 0; neu(w) }
    func halt() { link?.invalidate(); link = nil; tempo = 0; ziel = wert }

    /// `dauer` und `sprung` wie bei SwiftUI: spring(duration:bounce:).
    func zu(_ z: CGFloat, ab: CGFloat? = nil, tempo t: CGFloat? = nil, dauer: CGFloat, sprung: CGFloat = 0, genau g: CGFloat = 0.01) {
        if let ab { wert = ab }
        if let t { tempo = t }
        ziel = z; genau = g
        let w = 2 * .pi / dauer
        steif = w * w; bremse = 2 * w * (1 - sprung)
        // Ohne sichtbares Fenster steht der Takt des Bildschirms still, dann gleich ans Ziel.
        guard !bewegungRuhig, let ansicht, ansicht.window?.occlusionState.contains(.visible) == true else { setze(z); fertig(); return }
        guard link == nil else { return }
        zuletzt = 0
        link = ansicht.displayLink(target: self, selector: #selector(takt))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func takt(_ l: CADisplayLink) {
        // Gerechnet wird für den Augenblick, in dem das Bild zu sehen ist. Wann der Hauptthread drankommt, schwankt.
        let jetzt = l.targetTimestamp, dt = zuletzt == 0 ? l.targetTimestamp - l.timestamp : min(jetzt - zuletzt, 0.05)
        zuletzt = jetzt
        let schritte = max(1, Int(dt * 960))
        let h = CGFloat(dt) / CGFloat(schritte)
        for _ in 0..<schritte {
            tempo += (steif * (ziel - wert) - bremse * tempo) * h
            wert += tempo * h
        }
        if abs(ziel - wert) < genau && abs(tempo) < genau * 20 {
            wert = ziel; tempo = 0
            link?.invalidate(); link = nil
            neu(wert); fertig()
            return
        }
        neu(wert)
    }
}

/// Wie stark ein Zug über den Rand hinaus nachgibt.
func gummi(_ ueber: CGFloat, _ mass: CGFloat) -> CGFloat { ueber * mass * 0.55 / (mass + 0.55 * abs(ueber)) }
/// Wohin ein Schwung trägt.
func schwung(_ tempo: CGFloat, _ rate: CGFloat = 0.995) -> CGFloat { tempo / 1000 * rate / (1 - rate) }
