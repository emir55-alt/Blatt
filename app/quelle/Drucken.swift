// Drucken: Der Kern exportiert den Stand in eine vorübergehende Datei, die druckt PDFKit.
import AppKit
import PDFKit

extension Steuerung {
    /// `probe`: nur für den Test, dann geht der Druck ohne Dialog und ohne Drucker in diese Datei.
    @discardableResult
    func drucken(probe: URL? = nil) -> Bool {
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("blatt-druck-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: ordner) }
        do {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            let z = ordner.appendingPathComponent("druck.pdf")
            try Dokument.schreibe(m, .export(z))
            let info = NSPrintInfo.shared.copy() as! NSPrintInfo
            info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
            if let probe {
                info.jobDisposition = .save
                info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = probe
            }
            guard let pdf = try? Dokument.entsperrt(Data(contentsOf: z), pfad: z, passwort: m.passwort),
                  let op = pdf.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true) else {
                throw Fehler(text: T("Die Druckfassung lässt sich nicht lesen.", "The print version can’t be read."))
            }
            druckDok = pdf
            op.jobTitle = m.name
            if probe != nil {
                op.showsPrintPanel = false; op.showsProgressPanel = false
                return op.run()
            }
            guard let fenster else { return false }
            op.runModal(for: fenster, delegate: nil, didRun: nil, contextInfo: nil)
            return true
        } catch {
            let text = (error as? Fehler)?.text ?? error.localizedDescription
            frage(fenster, T("Drucken hat nicht geklappt", "Printing failed"), text)
            return false
        }
    }
}
