//
//  NotchControls.swift
//  NotchIsland
//
//  Gemeinsame Bedienelemente der Insel. Alles Drückbare teilt sich EINE
//  Rückmeldung (`PressScaleStyle`) und EINE Hover-Behandlung — sonst fühlen
//  sich zwei Buttons nebeneinander unterschiedlich „lebendig" an, und genau
//  das nimmt man unbewusst als unsauber wahr.
//

import SwiftUI

/// Drück-Feedback: skaliert beim Klick kurz herunter — die UI „hört zu".
///
/// Bewusst dezent (0,92): Ein zu starkes Einfedern wirkt gummiartig; ein zu
/// schwaches spürt man nicht. Bei reduzierter Bewegung bleibt die Größe
/// unverändert, die Rückmeldung übernimmt dann allein die Deckkraft.
struct PressScaleStyle: ButtonStyle {

    /// Zielskalierung im gedrückten Zustand.
    var pressedScale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        // Der eigentliche Inhalt MUSS eine eigene View sein: SwiftUI befüllt
        // `@Environment` nur in View-Konformanzen, nicht im ButtonStyle selbst.
        // Stünde das Property hier oben, bliebe `reduceMotion` stumm auf
        // `false` — die Bedienungshilfe wäre wirkungslos, ohne dass irgendetwas
        // sichtbar kaputt aussieht.
        Content(configuration: configuration, pressedScale: pressedScale)
    }

    private struct Content: View {
        let configuration: ButtonStyleConfiguration
        let pressedScale: CGFloat

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? pressedScale : 1))
                .opacity(configuration.isPressed ? 0.7 : 1)
                .animation(NotchAnimations.press(reduceMotion: reduceMotion),
                           value: configuration.isPressed)
        }
    }
}

/// Runder Icon-Button mit gefülltem Hintergrund — für Aktionen, die auch im
/// Ruhezustand sichtbar sein sollen (Shelf: Teilen, Vorschau, Leeren).
///
/// Deckende Scheibe, kein Glas: Die Insel ist schwarz, und Glas darauf tastet
/// nur Schwarz ab — es liest sich als graues Loch statt als Material. So
/// sieht dieselbe Taste aus wie alles andere Drückbare auf der Insel (siehe
/// `NotchPillButtonStyle`).
struct CircleIconButton: View {
    let system: String
    let label: String
    /// 28 pt: Apples kleinste Kreis-Taste auf dem Mac. 26 lag knapp darunter.
    var size: CGFloat = 28
    var symbolSize: CGFloat = 12
    /// Farbige Taste (Symbol und Scheibe getönt) — wie Pause beim Timer.
    var tint: Color? = nil
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(tint ?? Farbe.tinte)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .background(background, in: Circle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hovering = $0 }
        .animation(NotchAnimations.hover, value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }

    private var background: Color {
        guard let tint else { return Farbe.tinte.opacity(hovering ? 0.18 : 0.12) }
        return tint.opacity(hovering ? 0.32 : 0.24)
    }
}
