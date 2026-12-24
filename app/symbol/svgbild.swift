// Macht Standbilder aus einer animierten SVG, ohne Fenster: svgbild <datei.svg> <breite> <höhe> <ziel-präfix> [sekunde …]   (ohne Sekunde: Grundzustand)
import AppKit
import WebKit
let a = CommandLine.arguments, b = Double(a[2])!, h = Double(a[3])!, zeiten = a.dropFirst(5).map { Double($0)! }
final class D: NSObject, WKNavigationDelegate { func webView(_ w: WKWebView, didFinish n: WKNavigation!) { Task { @MainActor in
    func bild(_ name: String) async throws {
        let k = WKSnapshotConfiguration(); k.snapshotWidth = NSNumber(value: b / 2)
        let i = try await w.takeSnapshot(configuration: k)
        try NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
    }
    do {
        if zeiten.isEmpty { _ = try await w.evaluateJavaScript("document.getAnimations().forEach(a=>a.cancel());1"); try await bild(a[4] + ".png") }
        for t in zeiten { _ = try await w.evaluateJavaScript("document.getAnimations().forEach(a=>{a.pause();a.currentTime=\(t * 1000)});1"); try await Task.sleep(for: .milliseconds(120)); try await bild(a[4] + "-\(String(format: "%05.2f", t)).png") }
        exit(0)
    } catch { print(error); exit(1) }
} } }
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let w = WKWebView(frame: NSRect(x: 0, y: 0, width: b, height: h)), d = D(); w.navigationDelegate = d
w.loadHTMLString("<body style='margin:0;background:#888'>" + (try! String(contentsOfFile: a[1], encoding: .utf8)), baseURL: nil)
app.run()
