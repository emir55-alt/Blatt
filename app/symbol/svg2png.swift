// svg2png a.svg b.svg ... : rendert SVG (1024) mit WebKit zu PNG mit Transparenz
import WebKit
class D: NSObject, WKNavigationDelegate { var f: (() -> Void)?; func webView(_ w: WKWebView, didFinish n: WKNavigation!) { f?() } }
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 1024)); w.setValue(false, forKey: "drawsBackground")
let d = D(); w.navigationDelegate = d
var rest = Array(CommandLine.arguments.dropFirst())
func next() {
    guard !rest.isEmpty else { exit(0) }
    let p = rest.removeFirst(), s = try! String(contentsOfFile: p, encoding: .utf8)
    d.f = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        let c = WKSnapshotConfiguration(); c.snapshotWidth = 1024
        w.takeSnapshot(with: c) { i, e in
            guard let i, let t = i.tiffRepresentation, let r = NSBitmapImageRep(data: t) else { print(e as Any); exit(1) }
            try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p.replacingOccurrences(of: ".svg", with: ".png"))); next() } } }
    w.loadHTMLString("<body style='margin:0;background:transparent'>" + s.replacingOccurrences(of: "<svg ", with: "<svg width='1024' height='1024' style='display:block' "), baseURL: nil)
}
next(); app.run()
