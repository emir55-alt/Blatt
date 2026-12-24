//
//  NotchTypography.swift
//  NotchIsland
//
//  Die Schrift- und Farbstufen der Insel. Vorher standen 17 verschiedene
//  Schriftgrößen und acht Weiß-Abstufungen verstreut in den Views — 9,5,
//  10,5 und 11,5 pt nebeneinander. Das sieht nicht falsch aus, nur unruhig,
//  und man kann nicht sagen, warum. Apple arbeitet mit wenigen, klar
//  getrennten Stufen; hier stehen sie an einem Ort.
//
//  Gilt für die Insel. Der Sperrbildschirm hat seine eigene, größere Skala
//  (siehe `LockScreenNowPlayingView`) — er wird aus anderthalb Metern gelesen.
//

import SwiftUI

/// Schriftstufen der Insel.
enum NotchType {
    /// Die große Zahl einer Live Activity (Restzeit, Countdown, Prozent) —
    /// die Antwort auf die Frage, mit der man drüberfährt.
    static let hero = Font.fira(34, .halbfett)
    /// Einheit bzw. Beschriftung neben der großen Zahl („Min.", „%", „Timer").
    static let heroUnit = Font.fira(14, .halbfett)
    /// Titel im geöffneten Player — eine Stufe über `title`, weil Titel und
    /// Cover dort die Hauptsache sind.
    static let headline = Font.fira(14, .halbfett)
    /// Künstler unter dem Player-Titel.
    static let body = Font.fira(14)
    /// Erste Zeile eines Panels: Titel, Dateiname, Fach.
    static let title = Font.fira(14, .halbfett)
    /// Zweite Zeile: was darunter erklärt wird. Nie kleiner als 11 pt.
    static let subtitle = Font.fira(12)
    /// Werte in einer Zeile (Prozente, Restzeiten).
    static let value = Font.fira(13, .mittel)
    /// Beiläufige Angabe neben einem Wert (Programmname neben der Last).
    static let caption = Font.fira(12, .mittel)
    /// Beschriftung kleiner Knöpfe.
    static let button = Font.fira(13, .halbfett)
}

/// Helligkeitsstufen für Text und Symbole auf der schwarzen Insel.
enum NotchInk {
    static let primary = Farbe.tinte
    /// Zweite Zeile, gedimmte Symbole.
    static let secondary = Color(nsColor: Farbe.schrift(0.55, 0.64))
    /// Platzhalter, Hinweise ohne eigene Aussage.
    static let tertiary = Color(nsColor: Farbe.schrift(0.3, 0.46))
}

/// Kleiner Text-Knopf als Kapsel — wie „Rückgängig" in Apples Hinweisen.
struct NotchPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Content(configuration: configuration)
    }

    private struct Content: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .font(NotchType.button)
                .foregroundStyle(NotchInk.primary)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Farbe.tinte.opacity(configuration.isPressed ? 0.24 : hovering ? 0.18 : 0.12),
                            in: Capsule())
                .contentShape(Capsule())
                .scaleEffect(reduceMotion || !configuration.isPressed ? 1 : 0.96)
                .onHover { hovering = $0 }
                .animation(NotchAnimations.hover, value: hovering)
                .animation(NotchAnimations.press(reduceMotion: reduceMotion), value: configuration.isPressed)
        }
    }
}
