// Sichern, Kopie, Export und die Dialoge dazu.
import AppKit
import UniformTypeIdentifiers

/// Eine Frage oder Meldung am Fenster. `dann` bekommt die Nummer des Knopfs.
/// `feld`: ein Eingabefeld darüber, es hat gleich die Schreibmarke.
func frage(_ fenster: NSWindow?, _ titel: String, _ text: String, _ knoepfe: [String] = ["OK"], feld: NSTextField? = nil, dann: @escaping (Int) -> Void = { _ in }) {
    guard let fenster else { return }
    let a = NSAlert()
    a.messageText = titel
    a.informativeText = text
    for k in knoepfe {
        let b = a.addButton(withTitle: k)
        if k == T("Abbrechen", "Cancel") { b.keyEquivalent = "\u{1b}" }
    }
    if let feld {
        feld.frame = CGRect(x: 0, y: 0, width: 230, height: 24)
        a.accessoryView = feld
        a.window.initialFirstResponder = feld
    }
    a.beginSheetModal(for: fenster) { r in
        a.window.orderOut(nil)
        DispatchQueue.main.async { dann(r.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue) }
    }
}

extension Steuerung {
    var ohneDialog: Bool { fenster?.attachedSheet == nil }

    private func melde(_ titel: String, _ fehler: Error) {
        let text = (fehler as? Fehler)?.text ?? fehler.localizedDescription
        frage(fenster, titel, T("\(text)\nDeine Änderungen sind noch da.", "\(text)\nYour changes are still here."))
    }

    /// `alles`: in die von außen geänderte Datei alle Felder schreiben, nach Rückfrage.
    func sichern(alles: Bool = false, dann: @escaping (Bool) -> Void = { _ in }) {
        if let bild = m.bild { sichereBild(bild, dann: dann); return }
        do {
            try Dokument.schreibe(m, .selbst(alles: alles))
            rettung.gesichert()
            m.melde(T("Gesichert", "Saved"))
            dann(true)
            // Danach zeigen, was jetzt wirklich in der Datei steht.
            if alles { DispatchQueue.main.async { [m] in (NSApp.delegate as? App)?.ladeNeu(m) } }
        } catch let f as Fehler where f.code == "fremd" {
            frage(fenster, T("„\(m.name).pdf“ wurde von einem anderen Programm geändert", "“\(m.name).pdf” was changed by another app"),
                  T("Sichern schreibt alle deine Felder in die neue Fassung. Eine Kopie enthält genau das, was du hier siehst.", "Saving writes all your fields into the new version. A copy contains exactly what you see here."),
                  [T("Sichern", "Save"), T("Als Kopie sichern …", "Save As…"), T("Abbrechen", "Cancel")]) { [self] i in
                if i == 0 { sichern(alles: true, dann: dann) } else if i == 1 { sichernAls(dann: dann) } else { dann(false) }
            }
        } catch let f as Fehler where f.code == "fremde_seiten" {
            bieteKopie(T("„\(m.name).pdf“ wurde von einem anderen Programm geändert", "“\(m.name).pdf” was changed by another app"),
                       T("Geänderte Seiten lassen sich nur als Kopie sichern. Sie enthält genau das, was du hier siehst.", "Changed pages can only be saved to a copy. It contains exactly what you see here."), dann)
        } catch let f as Fehler where f.code == "no_incremental" {
            bieteKopie(T("Diese PDF kann nicht direkt gesichert werden", "This PDF can’t be saved directly"),
                       T("Sie ist geschützt oder beschädigt. Sichere deine Änderungen unter einem anderen Namen, das Original bleibt wie es ist.", "It is protected or damaged. Save your changes under a different name; the original stays as it is."), dann)
        } catch {
            let text = (error as? Fehler)?.text ?? error.localizedDescription
            bieteKopie(T("„\(m.name).pdf“ wurde nicht gesichert", "“\(m.name).pdf” wasn’t saved"), T("\(text)\nDeine Änderungen sind noch da.", "\(text)\nYour changes are still here."), dann)
        }
    }

    private func bieteKopie(_ titel: String, _ text: String, _ dann: @escaping (Bool) -> Void) {
        frage(fenster, titel, text, [T("Als Kopie sichern …", "Save As…"), T("Abbrechen", "Cancel")]) { [self] i in
            if i == 0 { sichernAls(dann: dann) } else { dann(false) }
        }
    }

    /// Fragt nach dem Ziel. Danach wird an der Kopie weitergearbeitet.
    func sichernAls(dann: @escaping (Bool) -> Void = { _ in }) {
        waehleZiel(T("Als Kopie sichern", "Save As"), T("\(m.name) Kopie", "\(m.name) copy"), dann: { dann(false) }) { [self] z in
            if Dokument.dieselbe(z, m.url) && FileManager.default.fileExists(atPath: m.url.path) { sichern(dann: dann) } else { dann(kopiere(nach: z)) }
        }
    }

    @discardableResult
    func kopiere(nach z: URL) -> Bool {
        do {
            try Dokument.schreibe(m, .kopie(z))
            m.bild = nil
            rettung.gesichert()
            fenster?.title = m.dateiname
            m.melde(T("Als Kopie gesichert", "Saved as a copy"))
            return true
        } catch {
            melde(T("Die Kopie wurde nicht gesichert", "The copy wasn’t saved"), error)
            return false
        }
    }

    /// Ein Bild: jedes Mal fragen, ob als PDF daneben oder zurück ins Bild.
    private func sichereBild(_ bild: URL, dann: @escaping (Bool) -> Void) {
        guard m.geaendert else { dann(true); return }
        frage(fenster, T("„\(bild.lastPathComponent)“ sichern", "Save “\(bild.lastPathComponent)”"),
              T("Als PDF bleiben deine Felder später änderbar, das Bild bleibt wie es ist. Ins Bild werden sie eingebrannt, das Original kommt als Kopie in den Papierkorb.", "As a PDF, your fields stay editable and the image stays as it is. Saved into the image, they become permanent and a copy of the original goes to the Trash."),
              [T("Als PDF sichern", "Save as PDF"), T("Ins Bild sichern", "Save into Image"), T("Abbrechen", "Cancel")]) { [self] i in
            if i == 0 {
                let z = bild.deletingPathExtension().appendingPathExtension("pdf")
                if FileManager.default.fileExists(atPath: z.path) { sichernAls(dann: dann) }
                else { let ok = kopiere(nach: z); if ok { m.melde(T("Als PDF gesichert", "Saved as PDF")) }; dann(ok) }
            } else if i == 1 {
                let flach = FileManager.default.temporaryDirectory.appendingPathComponent("blatt-\(UUID().uuidString).pdf")
                defer { try? FileManager.default.removeItem(at: flach) }
                do {
                    try Dokument.schreibe(m, .export(flach))
                    try Bild.schreibe(flach, nach: bild)
                    rettung.raeume()        // eingebrannt: käme sonst ein zweites Mal
                } catch { melde(T("Das Bild wurde nicht gesichert", "The image wasn’t saved"), error); dann(false); return }
                m.melde(T("Ins Bild gesichert", "Saved into the image"))
                let m = self.m
                // Das Fenster zeigt danach das neue Bild, die Felder sind jetzt Teil davon.
                (NSApp.delegate as? App)?.ersetze(m, durch: bild)
                dann(true)
            } else { dann(false) }
        }
    }

    func exportieren() {
        waehleZiel(T("Als feste Kopie exportieren", "Export as Flattened Copy"), T("\(m.name) Abgabe", "\(m.name) submission")) { [self] z in exportiere(nach: z) }
    }

    func exportiere(nach z: URL) {
        if Dokument.dieselbe(z, m.url) {
            frage(fenster, T("Bitte einen anderen Namen wählen", "Choose a different name"), T("Die feste Kopie lässt sich nicht mehr ändern und darf deshalb das Original nicht ersetzen.", "A flattened copy can’t be edited anymore, so it must not replace the original."))
            return
        }
        do {
            try Dokument.schreibe(m, .export(z))
            m.melde(T("Exportiert", "Exported"))
        } catch {
            melde(T("Der Export hat nicht geklappt", "The export failed"), error)
        }
    }

    func waehleZiel(_ titel: String, _ name: String, art: UTType = .pdf, dann abbruch: @escaping () -> Void = {}, _ tun: @escaping (URL) -> Void) {
        guard let fenster else { return }
        let p = NSSavePanel()
        p.title = titel
        p.message = titel
        p.allowedContentTypes = [art]
        p.nameFieldStringValue = "\(name).\(art.preferredFilenameExtension!)"
        p.directoryURL = (m.bild ?? m.url).deletingLastPathComponent()
        p.beginSheetModal(for: fenster) { r in
            p.orderOut(nil)
            let z = r == .OK ? p.url : nil
            DispatchQueue.main.async { if let z { tun(z) } else { abbruch() } }
        }
    }
}
