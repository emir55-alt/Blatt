// Merkt, wenn ein anderes Programm die Datei neu schreibt (LaTeX, Typst, Export). Ohne Abfragen im Takt.
import Foundation

final class Waechter {
    private let url: URL
    private let neu: () -> Void
    private var ordner: DispatchSourceFileSystemObject?
    private var datei: DispatchSourceFileSystemObject?
    private var stand: [Int]
    private var warten: Task<Void, Never>?

    /// `neu` kommt, sobald sich die Datei geändert hat und 0,25 s Ruhe war. Auch nach eigenem Sichern.
    init(_ url: URL, _ neu: @escaping () -> Void) {
        self.url = url; self.neu = neu
        stand = Self.stand(url)
        // Der Ordner meldet Ersetzen und Umbenennen, die Datei selbst das Schreiben an Ort und Stelle.
        ordner = quelle(url.deletingLastPathComponent(), .write)
        datei = quelle(url, [.write, .extend])
    }
    deinit { warten?.cancel(); ordner?.cancel(); datei?.cancel() }

    private func quelle(_ u: URL, _ was: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        let fd = open(u.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let q = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: was, queue: .main)
        q.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.pruefe() } }
        q.setCancelHandler { close(fd) }
        q.resume()
        return q
    }

    private static func stand(_ u: URL) -> [Int] {
        var s = stat()
        return stat(u.path, &s) == 0 ? [Int(s.st_ino), Int(s.st_size), s.st_mtimespec.tv_sec, s.st_mtimespec.tv_nsec] : []
    }

    /// Später noch einmal melden, wenn es gerade nicht passt.
    func spaeter() { stand = []; pruefe(nach: 1) }

    private func pruefe(nach sekunden: Double = 0.25) {
        warten?.cancel()
        warten = Task { [weak self] in
            try? await Task.sleep(for: .seconds(sekunden))
            guard !Task.isCancelled, let self else { return }
            let jetzt = Self.stand(self.url)
            guard !jetzt.isEmpty, jetzt != self.stand else { return }     // gerade weg: Der Ordner meldet sich wieder
            self.stand = jetzt
            self.datei?.cancel()
            self.datei = self.quelle(self.url, [.write, .extend])         // eine ersetzte Datei ist eine andere
            self.neu()
        }
    }
}
