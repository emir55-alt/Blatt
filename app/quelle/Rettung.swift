// Ungesichertes überlebt einen Absturz: Eine Sekunde nach jeder Änderung liegt der Stand neben der App-Ablage
// und kommt beim nächsten Öffnen der Datei von selbst zurück. Sichern, Verwerfen und Schließen räumen ihn weg.
// Die PDF fasst das nie an. Für Dateien mit Passwort gibt es das nicht, ihr Text stünde sonst offen auf der Platte.
import Foundation
import CryptoKit

final class Rettung {
    private struct Inhalt: Codable, Equatable {
        var blaetter: [Blatt]       // `id`: die Seite in der Datei, wie sie dort steht
        var kaesten: [Kasten]
        var werte: [String: String]
    }
    /// `inhalt` ist fertig verpackt: Der Abdruck der Datei entsteht neben dem Hauptthread.
    nonisolated private struct Merkblatt: Codable { let abdruck: String, inhalt: Data }

    private static let ordner = testbetrieb ? FileManager.default.temporaryDirectory.appendingPathComponent("blatt-rettung")
        : URL.applicationSupportDirectory.appendingPathComponent("Blatt/Ungesichert")
    /// Eins nach dem anderen, sonst überholt das Schreiben das Wegräumen.
    private static let reihe = DispatchQueue(label: "local.blatt.rettung", qos: .utility)

    private weak var m: Modell?
    private var warte: Task<Void, Never>?
    private var liegt: URL?
    private var zuletzt: Inhalt?
    /// Ein Bild, wie es geöffnet wurde. Später gelesen könnte es schon ein anderes sein.
    private let bildDaten: Data?

    init(_ m: Modell) { self.m = m; bildDaten = m.bild.flatMap { try? Data(contentsOf: $0) } }

    private static func ort(_ m: Modell) -> URL {
        ordner.appendingPathComponent(abdruck(Data((m.bild ?? m.url).standardizedFileURL.path.utf8)) + ".json")
    }
    nonisolated private static func abdruck(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// Höchstens einmal je Sekunde, auch wenn jemand ohne Pause schreibt.
    func geaendert() {
        guard warte == nil, let m, m.passwort == nil else { return }
        warte = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            warte = nil
            schreibe()
        }
    }

    private func schreibe() {
        guard let m else { return }
        guard m.geaendert else { raeume(); return }
        let inhalt = Inhalt(blaetter: m.blaetter.compactMap { b in m.dateiBlaetter.firstIndex { $0.id == b.id }.map { Blatt(id: $0, dreh: b.dreh) } },
                            kaesten: m.stand(), werte: m.werte.filter { m.werteDatei[$0.key] != $0.value })
        guard inhalt != zuletzt else { return }
        let z = Self.ort(m)
        if let liegt, liegt != z { raeume() }
        liegt = z; zuletzt = inhalt
        guard let verpackt = try? JSONEncoder().encode(inhalt) else { return }
        let datei = stand(der: m)
        Self.reihe.async {
            let a = Self.abdruck(datei)
            try? FileManager.default.createDirectory(at: z.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? JSONEncoder().encode(Merkblatt(abdruck: a, inhalt: verpackt)).write(to: z, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: z.path)
        }
    }

    /// Worauf sich ein Stand bezieht.
    private func stand(der m: Modell) -> Data { (m.bild == nil ? nil : bildDaten) ?? m.datei }

    /// Nach dem Öffnen: Liegt noch etwas da, ist Blatt letztes Mal nicht ordentlich zu Ende gegangen. Ein Schritt, ⌘Z nimmt ihn zurück.
    func hole() {
        guard let m, m.passwort == nil, case let z = Self.ort(m), let d = try? Data(contentsOf: z) else { return }
        guard let b = try? JSONDecoder().decode(Merkblatt.self, from: d), let i = try? JSONDecoder().decode(Inhalt.self, from: b.inhalt) else { Self.hebeAuf(z); return }
        if b.abdruck == Self.abdruck(stand(der: m)) {
            m.stelleHer(i.blaetter, i.kaesten, i.werte)
        } else {
            // Die Datei ist inzwischen eine andere: Nur dazulegen, was ihr fehlt.
            Self.hebeAuf(z)
            let da = Set(m.kaesten.map(\.id))
            // `seite` zählt in der ungesicherten Ordnung: zurück auf die Seite der Datei, samt deren Drehung.
            let fehlt = i.kaesten.compactMap { k -> Kasten? in
                guard !da.contains(k.id), i.blaetter.indices.contains(k.seite) else { return nil }
                let war = i.blaetter[k.seite]
                guard m.blaetter.indices.contains(war.id) else { return nil }
                var n = k
                n.seite = war.id
                if k.marke == nil {
                    let g = ((k.dreh ?? 0) + m.blaetter[war.id].dreh - war.dreh + 360) % 360
                    n.dreh = g == 0 ? nil : g
                }
                return n
            }
            m.stelleHer(m.blaetter, m.kaesten + fehlt, [:])
        }
        liegt = z       // erst jetzt: Mitten im Wiederherstellen darf niemand die Datei wegräumen
        if m.geaendert { m.melde(T("Ungesichertes vom letzten Mal ist wieder da", "Unsaved changes from last time are back")) } else { raeume() }
    }

    /// Was sich nicht ganz zurückholen lässt, bleibt als `.alt` daneben liegen, je Datei das letzte.
    private static func hebeAuf(_ z: URL) {
        let alt = z.appendingPathExtension("alt")
        try? FileManager.default.removeItem(at: alt)
        try? FileManager.default.moveItem(at: z, to: alt)
    }

    /// Die Datei ist geschrieben: Was noch liegt, ist alt, auch an einem überschriebenen Ziel.
    /// Sofort, nicht erst in einer Sekunde. Bleibt etwas ungesichert, wird es neu gemerkt.
    func gesichert() {
        raeume()
        if let m { liegt = Self.ort(m); raeume() }
        geaendert()
    }

    /// Gesichert, verworfen oder geschlossen. Wartet, bis die Datei weg ist.
    func raeume() {
        warte?.cancel(); warte = nil; zuletzt = nil
        guard let z = liegt else { return }
        liegt = nil
        Self.reihe.sync { try? FileManager.default.removeItem(at: z) }
    }
}
