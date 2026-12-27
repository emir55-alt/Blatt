// Nur im Testbetrieb: Was kostet eine Bewegung? Zählt ausgefallene Bilder, die Arbeit des Hauptthreads je Durchlauf
// und Bilder, in denen eine sichtbare Seite noch leer war. Gesteuert von tempo_test.py.
import AppKit

final class Taktmesser: NSObject {
    private let s: () -> Steuerung?, fertig: ([String: Any]) -> Void
    private let anfang = CACurrentMediaTime(), dauer: CFTimeInterval
    private var link: CADisplayLink?, wache: CFRunLoopObserver?
    private var zuletzt: CFTimeInterval = 0, takte = 0, verpasst = 0, laengste = 0.0
    private var wach: CFTimeInterval = 0, arbeit: [Double] = []
    private var leer = 0, da: Double?, scharf: Double?
    /// Je Bild gerufen: Sekunden seit dem letzten.
    var schritt: ((CFTimeInterval) -> Void)?

    init(_ fenster: NSWindow, dauer: Double, s: @escaping () -> Steuerung?, fertig: @escaping ([String: Any]) -> Void) {
        self.dauer = dauer; self.s = s; self.fertig = fertig
        super.init()
        wach = anfang
        wache = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, .max) { [weak self] _, was in
            MainActor.assumeIsolated {
                guard let self else { return }
                let t = CACurrentMediaTime()
                if was == .afterWaiting { self.wach = t } else { self.arbeit.append((t - self.wach) * 1000) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), wache, .commonModes)
        link = fenster.displayLink(target: self, selector: #selector(takt))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func takt(_ l: CADisplayLink) {
        let bild = l.targetTimestamp - l.timestamp, jetzt = CACurrentMediaTime()
        // Der erste Abstand zählt ab dem Beginn: Dort sitzt die Sperre beim Öffnen.
        let weg = zuletzt == 0 ? jetzt - anfang : l.timestamp - zuletzt
        takte += 1; laengste = max(laengste, weg * 1000)
        if zuletzt > 0 { verpasst += max(0, Int((weg / bild).rounded()) - 1) }
        zuletzt = l.timestamp
        if let f = s()?.flaeche, f.window != nil, !f.visibleRect.isEmpty {
            let r = f.m.seiten.sichtbar(f.visibleRect)
            if r.contains(where: { f.seitenAnsichten[$0].bytes == 0 }) { leer += 1 } else if da == nil { da = (jetzt - anfang) * 1000 }
            if scharf == nil, da != nil, !f.zeichner.arbeitet { scharf = (jetzt - anfang) * 1000 }
        }
        schritt?(weg)
        guard jetzt - anfang > dauer else { return }
        link?.invalidate(); link = nil
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), wache, .commonModes)
        let a = arbeit.sorted()
        func teil(_ p: Double) -> Double { a.isEmpty ? 0 : a[min(a.count - 1, Int(Double(a.count) * p))] }
        fertig(["hz": 1 / bild, "takte": takte, "verpasst": verpasst, "laengste": laengste, "p50": teil(0.5), "p95": teil(0.95), "p99": teil(0.99), "max": a.last ?? 0,
                "ueber8": a.filter { $0 > 8.3 }.count, "leer": leer, "da": da ?? -1, "scharf": scharf ?? -1])
    }
}
