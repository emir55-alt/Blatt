//
//  NotchShape.swift
//  NotchIsland
//
//  Die Grundform der Insel: oben bündig mit dem Bildschirmrand (mit weichen
//  konkaven „Flügeln“, die sanft in die Notch übergehen), unten abgerundet.
//  Das ist die Silhouette, die die Insel nahtlos aus der Notch wachsen lässt.
//
//  Alle vier Ecken sind STETIG gekrümmt („Squircle"), nicht kreisförmig. Bei
//  einer Kreisecke springt die Krümmung am Tangentenpunkt schlagartig von 0
//  auf 1/r — genau diese Kante sieht man als hartes „Andocken" der Rundung.
//  Eine stetige Ecke lässt die Krümmung sanft anlaufen; sie greift dafür weiter
//  in die Kanten hinein (Bein = 1,3 · Radius), bleibt aber gleich „tief".
//  Apple verwendet diese Geometrie an jedem Gerät und in jedem Fenster.
//

import SwiftUI

struct NotchShape: Shape {

    /// Radius der abgerundeten Unterkanten.
    var bottomCornerRadius: CGFloat

    /// Radius der konkaven oberen „Flügel“, die in den Bildschirmrand übergehen.
    var topWingRadius: CGFloat

    /// Anteil, mit dem die Kontrollpunkte Richtung Eckpunkt gezogen werden.
    ///
    /// Zusammen mit `NotchMetrics.continuousCornerLegFactor` (1,30) so gewählt,
    /// dass der Scheitel der Kurve exakt so weit von der Ecke entfernt liegt wie
    /// bei einer Kreisecke gleichen Radius' (r·(√2−1)) — die Ecke wirkt also
    /// nicht flacher, nur weicher angebunden.
    private static let pull: CGFloat = 0.7325

    /// Macht Eckradien animierbar, damit der Morph flüssig ist.
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomCornerRadius, topWingRadius) }
        set {
            bottomCornerRadius = newValue.first
            topWingRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()

        let factor = NotchMetrics.continuousCornerLegFactor
        let width = max(0, rect.width)
        let height = max(0, rect.height)

        // Beinlängen statt Radien: So weit greift die Rundung in die Kanten.
        // Der obere Flügel darf höchstens die halbe Breite und die volle Höhe
        // beanspruchen.
        let top = max(0, min(topWingRadius * factor, width / 2, height))

        // Die beiden unteren Ecken müssen nebeneinander auf die Unterkante
        // passen UND unter den Flügel: Die frühere Schranke `height/2` war zu
        // streng (vertikal liegt pro Seite nur EINE untere Ecke).
        let bottomLimit = min(height - top, (width - 2 * top) / 2)
        let bottom = max(0, min(bottomCornerRadius * factor, bottomLimit))

        // Start oben links am Bildschirmrand.
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Konkaver Flügel oben links: krümmt nach innen-unten.
        addCorner(&path,
                  corner: CGPoint(x: rect.minX + top, y: rect.minY),
                  to: CGPoint(x: rect.minX + top, y: rect.minY + top))

        // Linke Kante nach unten.
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))

        // Untere linke Ecke.
        addCorner(&path,
                  corner: CGPoint(x: rect.minX + top, y: rect.maxY),
                  to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY))

        // Untere Kante.
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))

        // Untere rechte Ecke.
        addCorner(&path,
                  corner: CGPoint(x: rect.maxX - top, y: rect.maxY),
                  to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom))

        // Rechte Kante nach oben.
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))

        // Konkaver Flügel oben rechts.
        addCorner(&path,
                  corner: CGPoint(x: rect.maxX - top, y: rect.minY),
                  to: CGPoint(x: rect.maxX, y: rect.minY))

        path.closeSubpath()
        return path
    }

    /// Hängt eine stetig gekrümmte Ecke an: vom aktuellen Punkt um `corner`
    /// herum nach `end`. Beide Schenkel sind gleich lang, die Kontrollpunkte
    /// liegen anteilig (`pull`) auf dem Weg zum Eckpunkt.
    private func addCorner(_ path: inout Path, corner: CGPoint, to end: CGPoint) {
        let start = path.currentPoint ?? corner
        let control1 = CGPoint(x: start.x + (corner.x - start.x) * Self.pull,
                               y: start.y + (corner.y - start.y) * Self.pull)
        let control2 = CGPoint(x: end.x + (corner.x - end.x) * Self.pull,
                               y: end.y + (corner.y - end.y) * Self.pull)
        path.addCurve(to: end, control1: control1, control2: control2)
    }
}

#if DEBUG
#Preview("NotchShape") {
    VStack(spacing: 24) {
        NotchShape(bottomCornerRadius: 22, topWingRadius: 9)
            .fill(.black)
            .frame(width: 380, height: 158)

        NotchShape(bottomCornerRadius: 10, topWingRadius: 9)
            .fill(.black)
            .frame(width: 200, height: 32)
    }
    .padding(40)
    .background(Color.gray.opacity(0.3))
}
#endif
