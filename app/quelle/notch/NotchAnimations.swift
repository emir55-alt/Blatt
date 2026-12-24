//
//  NotchAnimations.swift
//  NotchIsland
//
//  Die VOLLSTÄNDIGE Bewegungs-Grammatik der Insel. Jede Kurve, die irgendwo im
//  Projekt läuft, steht hier — keine handgeschriebenen Federn mehr in den
//  Views. Der Grund ist nicht Ordnungsliebe: Zwei Elemente nebeneinander, die
//  sich mit 0,26 und 0,28 Sekunden bewegen, sehen nicht „fast gleich" aus,
//  sondern unsauber. Man kann nicht sagen, was stört — man sieht nur, dass es
//  stört. Eine gemeinsame Tabelle macht solche Abweichungen unmöglich.
//
//  Öffnen und Schließen sind bewusst ASYMMETRISCH: Öffnen mit leichtem
//  Overshoot (lebendig), Schließen schneller und ohne Bounce (die Insel „zieht
//  sich zurück" statt nachzufedern) — so verhält sich auch die Dynamic Island
//  des iPhone.
//
//  Notiert wird in `spring(duration:bounce:)` statt in `response`/
//  `dampingFraction`. Es ist dieselbe Feder (duration = response,
//  bounce = 1 − dampingFraction), aber die Zahl sagt jetzt, was man sieht:
//  „0,28 Nachfedern" statt „0,72 Dämpfung".
//
//  Alle Kurven kennen zusätzlich eine REDUZIERTE Variante für „Bewegung
//  reduzieren" (Bedienungshilfen). Reduziert heißt bei Apple nicht „gar keine
//  Animation", sondern: keine Federung, kein Skalieren, kein Versatz — nur
//  kurze, lineare Überblendungen, die den Zustandswechsel weiterhin erklären.
//

import SwiftUI
import QuartzCore

enum NotchAnimations {

    // MARK: - Morph der Insel-Silhouette

    /// Morph beim Öffnen: sichtbarer, aber dezenter Overshoot.
    static let open = Animation.spring(duration: 0.42, bounce: 0.28)

    /// Morph beim Schließen: kein Bounce, etwas schneller als `open`.
    ///
    /// 0,40 statt 0,30 s: Mit 0,30 war die Insel nach gut 160 ms (gemessen,
    /// 120 fps) schon in der Notch — das Schließen wirkte wie ein Zuschnappen
    /// und passte nicht zum weichen Öffnen. Jetzt hat es dasselbe Gewicht,
    /// nur ohne Nachfedern.
    static let close = Animation.spring(duration: 0.40, bounce: 0.05)

    /// Die GEÖFFNETE Insel geht ganz in die Notch zurück.
    ///
    /// Mit `close` bremste die Form genau an der Kontur der Notch auf null:
    /// Gut 140 ms lang (gemessen, 120 fps) stand ein schmaler schwarzer Saum
    /// um die Kamera, der langsam zuging — die Insel PARKTE neben der Notch,
    /// statt in ihr aufzugehen.
    ///
    /// Diese Feder trifft die Kante noch in voller Fahrt und schwingt um gut
    /// 3 pt ÜBER das Notch-Maß hinaus — aber nach innen, hinter die schwarze
    /// Hardware, wo es niemand sieht. Sichtbar bleibt ein Zug ohne Bounce
    /// (Regel 2), der Saum ist nach ~30 ms weg statt nach ~140 ms.
    ///
    /// Nur für diesen Fall: Beim Schrumpfen auf ein kleineres Panel oder beim
    /// Einziehen der Kompaktansicht läge der Überschwung im Sichtbaren.
    static let closeIntoNotch = Animation.spring(duration: 0.40, bounce: 0.30)
    static func closeIntoNotch(reduceMotion: Bool) -> Animation { reduceMotion ? reduced : closeIntoNotch }

    /// Ungefähre Einschwingzeit von `open` — wird genutzt, um den interaktiven
    /// Klick-Rahmen der Insel während der Animation nicht vorzeitig zu
    /// verkleinern (siehe `NotchWindowController.syncInteractiveRect`).
    static let morphSettleDuration: TimeInterval = 0.45

    /// So lange nach dem Start des Schließens, bis die Kompaktansicht wieder
    /// herausfährt. Sichtbar in der Notch ist die Insel mit `close`/
    /// `closeIntoNotch` nach gut 0,2 s (der Rest der Feder läuft hinter der
    /// Hardware aus) — 0,30 s lassen danach einen kurzen Takt Ruhe: erst
    /// ganz hinein, dann wieder heraus, zwei Bewegungen statt einer
    /// verwischten, aber auch keine leere Notch, die wartet.
    static let collapseHold: TimeInterval = 0.30

    // MARK: - Rückzug in die Notch (Vollbild)

    /// Die Insel VERSCHWINDET nicht, sie geht in der Notch AUF.
    ///
    /// Ein erster Versuch schob sie hinter die Bildschirmkante. Das sah
    /// sauber aus, war aber die falsche Geschichte: Die Notch ist Hardware,
    /// sie bleibt sichtbar, egal was die App tut. Etwas, das an ihr
    /// vorbeifährt, behauptet, es hätte mit ihr nichts zu tun.
    ///
    /// Deshalb gibt es hier gar keinen eigenen Effekt: Zurückgezogen zeigt
    /// die Insel nichts (`NotchViewModel.displayedPanel`), schrumpft dadurch
    /// auf Notch-Maß und ist dann von der Aussparung nicht mehr zu
    /// unterscheiden — sie ist ja schwarz und exakt so groß. Es ist derselbe
    /// Morph, mit dem sie sich immer schließt, nur bis zum Ende gedacht.
    ///
    /// Etwas länger und weicher als `close`: Der Weg ist weiter (bis auf
    /// Notch-Maß statt nur bis kompakt), und anders als beim Schließen sieht
    /// niemand hin — hier geht gerade eine andere App in den Vordergrund.
    static let retract = Animation.spring(duration: 0.34, bounce: 0)

    /// Und wieder heraus. Federnd wie alles, was in dieser App ANKOMMT: Die
    /// Insel wächst aus der Notch, statt einfach wieder da zu sein.
    ///
    /// Etwas mehr Zeit und minimal weniger Nachfedern als `open`. Der Weg ist
    /// länger, und derselbe Bounce wirkt auf größerer Distanz übertrieben.
    static let reveal = Animation.spring(duration: 0.46, bounce: 0.24)

    // MARK: - Glas der Insel

    /// Wie die Insel zwischen Glas und Schwarz wechselt (siehe `IslandGlass`).
    static let glassFade = Animation.easeInOut(duration: 0.45)
    static func glassFade(reduceMotion: Bool) -> Animation { reduceMotion ? reduced : glassFade }

    static func retract(reduceMotion: Bool) -> Animation { reduceMotion ? reduced : retract }
    static func reveal(reduceMotion: Bool) -> Animation { reduceMotion ? reduced : reveal }

    // MARK: - Inhalt innerhalb der Insel

    /// Weiches Ein-/Ausblenden von Inhalten innerhalb der Insel.
    static let content = Animation.spring(duration: 0.32, bounce: 0.15)

    /// So viel später als die Form setzt Inhalt beim Öffnen ein. Die Form
    /// führt, der Inhalt folgt — und ALLES, was beim Öffnen erscheint
    /// (Panel-Inhalt, Umschalter), folgt im selben Takt. Zwei Elemente, die
    /// um ein paar Bilder versetzt einblenden, lesen sich als Ruckeln.
    static let contentLeadDelay: TimeInterval = contentOutDuration

    /// Inhalt VERLÄSST die Insel: immer schneller als sein Auftritt und ohne
    /// Feder. Was verschwindet, soll nicht um Aufmerksamkeit bitten — und es
    /// muss weg sein, bevor die Form kollabiert.
    static let contentOut = easeOutStrong(duration: contentOutDuration)
    /// Dauer von `contentOut`. Neuer Inhalt setzt beim Öffnen erst danach
    /// ein (`contentLeadDelay`). Beim Umschalten zwischen Panels gilt das
    /// NICHT — dort überlappen sie gewollt (siehe `panelIn`).
    static let contentOutDuration: TimeInterval = 0.10

    /// Inhalt geht MIT der schrumpfenden Insel: Er zieht sich zur Mitte oben
    /// zusammen, wird unscharf und blendet aus, während die Form schließt.
    ///
    /// Vorher galt hier `contentOut` (0,10 s kräftiges Ease-out): Nach drei
    /// Bildern war alles weg, und danach schrumpfte eine LEERE schwarze Form
    /// in die Notch — Inhalt und Form erzählten zwei verschiedene
    /// Geschichten. Das weiche `ease` hält den Inhalt in den ersten Bildern
    /// noch sichtbar, bei ~60 % des Wegs ist er fast ganz weg; was dann noch
    /// übersteht, beschneidet die Maske an der Inselkante.
    static let contentCollapse = ease(duration: contentCollapseDuration)
    static let contentCollapseDuration: TimeInterval = 0.20
    /// So weit zieht sich Inhalt beim Schließen zusammen (zur Mitte oben).
    static let contentCollapseScale: CGFloat = 0.88

    /// Cover und Visualizer blenden beim Einfahren in die Notch über fast den
    /// ganzen Flug aus: Man sieht DASSELBE Cover in die Kamera fliegen und
    /// danach in der Kompaktansicht wieder herauskommen.
    static let tuckOut = ease(duration: 0.24)

    /// Ein Wert TAUSCHT (Titel, Cover, Zahl): eine einzige gemeinsame Kurve,
    /// damit Cover, Titel und Künstler beim Songwechsel wie EIN Vorgang
    /// wirken statt wie drei zufällig gleichzeitige.
    static let swap = easeOutStrong(duration: swapDuration)
    /// Dauer von `swap` — für Wechsel, die Core Animation statt SwiftUI
    /// zeichnet (Farbe der Visualizer-Balken), damit sie im selben Takt laufen.
    static let swapDuration: TimeInterval = 0.28

    /// Weg, den ein neues Panel beim Umschalten in der geöffneten Insel
    /// zurücklegt (siehe `AnyTransition.panelSlide`). Kurz genug, dass der
    /// Inhalt nicht über die Insel-Kante ragt — lang genug, dass man die
    /// Richtung liest. 24 pt gingen im Ausblenden unter: Man sah ein
    /// Überblenden, keine Richtung.
    static let panelSlideTravel: CGFloat = 36

    /// Das neue Panel beim Umschalten: SOFORT und mit derselben Dauer wie
    /// die Form (`open`), nur mit weniger Nachfedern — Inhalt und Insel sind
    /// EINE Bewegung. Vorher wartete es `contentLeadDelay`, während das alte
    /// schon weg war: Zwei, drei Bilder lang wuchs eine leere schwarze Fläche,
    /// und genau diese Lücke las sich als „aus — nichts — an".
    static let panelIn = Animation.spring(duration: 0.42, bounce: 0.16)

    /// Das alte Panel beim Umschalten: weicht zur Seite und zerläuft, WÄHREND
    /// das neue schon kommt. Die Unschärfe macht aus dem kurzen Übereinander
    /// eine Verwandlung statt zweier lesbarer Schichten.
    static let panelOut = easeOutStrong(duration: 0.20)

    // MARK: - Shelf

    /// Eine abgelegte Datei fliegt vom Ablegepunkt in den Stapel: eine Feder
    /// mit spürbarem Nachschwingen, wie etwas, das man hinwirft und das sich
    /// setzt.
    static let dropFlight = Animation.spring(duration: 0.55, bounce: 0.22)
    /// Nur so lange nach dem Ablegen fliegt eine Datei noch — sonst flöge sie
    /// erneut, wenn die Insel kurz darauf neu aufgebaut wird.
    static let dropFlightWindow: TimeInterval = 1.5

    // MARK: - Fortschrittsbalken

    /// Beim Titelwechsel läuft der Balken zurück, statt von voll auf null zu
    /// springen.
    static let seekRewindDuration: TimeInterval = 0.5

    /// Beim Öffnen laufen Messwerte (Ringe, Balken, Restzeiten) von null auf
    /// ihren Stand — wie die Ringe in Apples Fitness-App. Sie setzen mit dem
    /// übrigen Inhalt ein, nach der Form.
    static let fillInDelay: TimeInterval = contentLeadDelay
    /// Kurz, weil die Insel oft aufgeht: Mit dem Ease-out stehen nach der
    /// halben Zeit schon 7/8 da — gelesen wird der echte Wert, das Auslaufen
    /// ist nur noch Ankommen.
    static let fillInDuration: TimeInterval = 0.6

    /// Anteil des Auftritts zum Zeitpunkt `now`, 0 … 1, schon mit Kurve.
    /// `start == nil` heißt: noch nicht erschienen.
    static func fillIn(since start: Date?, now: Date) -> Double {
        guard let start else { return 0 }
        let t = (now.timeIntervalSince(start) - fillInDelay) / fillInDuration
        return easeOutCubic(t)
    }

    /// Mehrere Teile eines Auftritts nacheinander statt im Gleichschritt —
    /// als Welle von links (App-Ringe). `fill` ist der
    /// Anteil aus `FillIn` (schon mit Kurve), `position` 0 … 1 der Platz des
    /// Teils, `spread` der Anteil der Zeit, um den das letzte Teil später
    /// einsetzt. Jedes Teil läuft mit derselben Kurve, nur kürzer: Die Welle
    /// endet mit dem Auftritt, nichts schleppt hinterher.
    static func cascade(_ fill: Double, position: Double, spread: Double) -> Double {
        guard fill < 1 else { return 1 }
        // `fill` zurück auf die lineare Zeit, dann je Teil neu verzögert.
        let t = 1 - cbrt(1 - min(1, max(0, fill)))
        let start = min(1, max(0, position)) * spread
        return easeOutCubic((t - start) / (1 - spread))
    }
    /// Welle der App-Ringe: kurz versetzt, jeder Ring läuft selbst lange
    /// genug, um als Füllen gelesen zu werden.
    static let ringCascadeSpread: Double = 0.3

    // MARK: Fach-Karussell (Plan 013)

    /// Einrasten nach dem Wischen: federt sichtbar nach (Wunsch 02.12.2026,
    /// vorher 0.34/0.14 — „langweilig“), weil die Geste Schwung mitbringt.
    /// Die Geschwindigkeit der Finger wird übergeben (relativ zum Restweg),
    /// damit zwischen Ziehen und Einrasten keine Naht ist.
    static let carouselSpring = Spring(duration: 0.44, bounce: 0.3)
    /// Die Finger fassen die Karten: Die Brücke fließt schnell zusammen.
    static let carouselGrip = Animation.smooth(duration: 0.18)
    /// Loslassen: Der Spalt öffnet sich, die Brücke reißt, die Hälften ziehen
    /// sich ohne Nachschwingen rund — das Nachfedern gehört der Lage.
    static let carouselTear = Animation.spring(duration: 0.36, bounce: 0)
    static func carouselSnap(initialVelocity: Double, reduceMotion: Bool) -> Animation {
        reduceMotion ? reduced : .interpolatingSpring(carouselSpring, initialVelocity: initialVelocity)
    }
    /// Beim Öffnen rollt das Karussell durch die Stunden bis zur ersten
    /// Änderung: schnell los, lang auslaufen — je weiter, desto länger, aber
    /// nie länger als gut eine Sekunde.
    static func carouselRoll(steps: Int, reduceMotion: Bool) -> Animation {
        guard !reduceMotion else { return reduced }
        return easeOutStrong(duration: carouselRollDuration(steps: steps))
            .delay(fillInDelay)
    }
    static func carouselRollDuration(steps: Int) -> TimeInterval {
        min(1.1, 0.45 + 0.1 * Double(max(1, steps)))
    }
    /// Am laufenden Schultag frisst sich danach die Kante von links bis
    /// „jetzt" — sie setzt ein, wenn das Zählwerk fast steht (mit dem
    /// Ease-out ist es nach 60 % der Zeit praktisch da), damit man das
    /// Aufessen auf der Karte sieht, die stehen bleibt.
    static func eatSweep(afterRoll steps: Int) -> Animation {
        easeOutStrong(duration: 0.8)
            .delay(fillInDelay + carouselRollDuration(steps: steps) * 0.6)
    }

    /// Kräftiges Ease-out für Werte, die pro Bild selbst gerechnet werden
    /// (Rücklauf des Seek-Balkens, Auftritt der Messwerte) — setzt sofort ein
    /// und läuft lang aus, wie `easeOutStrong`.
    static func easeOutCubic(_ t: Double) -> Double {
        1 - pow(1 - min(1, max(0, t)), 3)
    }

    // MARK: - Titelwechsel

    /// Der neue Titel gleitet an seinen Platz: eine Feder mit einem Hauch
    /// Nachschwingen, damit er ANKOMMT statt nur stehen zu bleiben.
    static let trackIn = Animation.spring(duration: 0.5, bounce: 0.16)
    /// Der alte Titel räumt deutlich schneller, als der neue kommt — sonst
    /// lägen beide lesbar übereinander.
    static let trackOut = easeOutStrong(duration: 0.22)
    /// Die Künstlerzeile folgt dem Titel um diesen Versatz: Zwei Zeilen, die
    /// exakt gleichzeitig gleiten, lesen sich als starrer Block.
    static let trackStagger: TimeInterval = 0.05

    // MARK: - Kurven

    /// Kräftiges Ease-out. Das eingebaute `.easeOut` ist zu zaghaft: Es
    /// beschleunigt so weich aus dem Stand, dass ein Ausblenden in den ersten
    /// Bildern kaum etwas tut — genau dort, wo das Auge hinsieht. Diese Kurve
    /// setzt sofort ein und läuft lang aus; bei gleicher Dauer wirkt sie
    /// deutlich reaktionsschneller.
    static func easeOutStrong(duration: TimeInterval) -> Animation {
        .timingCurve(0.23, 1, 0.32, 1, duration: duration)
    }

    /// `easeOutStrong` für Core Animation — dieselben Kontrollpunkte, damit
    /// die Visualizer-Balken im selben Takt laufen wie der SwiftUI-Inhalt.
    static var easeOutStrongTiming: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
    }

    /// `easeOutStrong` für Keyframes (siehe `ProgressRing`).
    static let easeOutStrongCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.23, y: 1),
                                                     endControlPoint: UnitPoint(x: 0.32, y: 1))

    /// Reine Farb-/Helligkeitswechsel: symmetrisch weich (CSS `ease`). Ein
    /// Farbwechsel hat keine Richtung, in die er „ankommen" müsste.
    static func ease(duration: TimeInterval) -> Animation {
        .timingCurve(0.25, 0.1, 0.25, 1, duration: duration)
    }

    // MARK: - Peek neben der Notch

    /// Deckkraft des Covers, wenn es nach einer Passage wieder aus der Notch
    /// kommt (`tuckFade`).
    static let peek = Animation.spring(duration: 0.40, bounce: 0.26)

    /// Kompaktinhalt (Download, Netzteil, Timer, Last, Ablage) wird von der
    /// Inselkante GETRAGEN: Er fährt genau so weit wie sie (die ganze
    /// Peek-Breite, siehe `notchPeek(side:delay:peek:)`) und mit ihrer Feder —
    /// hinaus mit `open`, hinein mit `close`. So bleibt er im festen Abstand
    /// zur Kante und kommt unter der Kamera hervor wie das Cover bei Musik.
    ///
    /// Vorher hatte er eine eigene Feder und nur 44 pt Weg: Er blendete erst
    /// nach ~130 ms NEBEN der Notch ein (in den breiten Streifen von 76 pt
    /// begann er gar nicht unter ihr), und beim Rückzug war er nach ~80 ms
    /// weg — danach schrumpfte 250 ms lang eine leere schwarze Form.
    static func peekMotion(hidden: Bool, delay: TimeInterval, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return hidden ? close : open.delay(delay)
    }

    /// Die Deckkraft hat eine eigene Kurve: Heraus wird der Inhalt schnell
    /// sichtbar, solange er noch fährt (die Kante gibt ihn ohnehin erst nach
    /// und nach frei). Hinein blendet er über fast den ganzen Flug aus
    /// (`tuckOut`) — man sieht ihn in die Notch fahren, wie das Cover.
    static func peekFade(hidden: Bool, delay: TimeInterval, reduceMotion: Bool) -> Animation {
        guard !reduceMotion else { return hidden ? reducedFast : reduced }
        return hidden ? tuckOut : peekFadeIn.delay(delay)
    }
    static let peekFadeIn = easeOutStrong(duration: 0.30)

    /// Größe und Unschärfe unter der Kamera. Kaum kleiner: Nichts taucht aus
    /// dem Nichts auf — der Inhalt soll wie ein Gegenstand herausrutschen,
    /// nicht aufploppen. Die Unschärfe verbindet ihn mit der weichen Kante.
    static let peekHiddenScale: CGFloat = 0.9
    static let peekBlur: CGFloat = 3

    /// Die beiden Seiten treten leicht VERSETZT auf (links zuerst). Exakt
    /// gleichzeitig wirkt die Insel wie ein sich öffnender Vorhang; ein Versatz
    /// von wenigen Bildern lässt sie ausfahren. Verzögert liegt der Inhalt nur
    /// tiefer unter der Kamera — die Kante holt ihn ein, nie umgekehrt.
    static let peekLeadDelay: TimeInterval = 0.05
    static let peekTrailDelay: TimeInterval = 0.08

    // MARK: - Bedienelemente

    /// Der Auswahl-Daumen im Panel-Umschalter läuft auf ZWEI Federn: Die
    /// Kante in Laufrichtung zieht straff voraus (`indicatorLead`), die
    /// hintere folgt weicher (`indicatorTrail`). Dazwischen dehnt sich der
    /// Daumen kurz und zieht sich am Ziel wieder zusammen — er fließt
    /// hinüber, statt als starre Scheibe zu rutschen (siehe
    /// `PanelSwitcher.moveThumb(to:)`).
    ///
    /// Beide straffer als `content`: Der Weg ist nur ein Icon breit, und eine
    /// weiche Feder auf kurzer Strecke wirkt zäh statt beschwingt. Der
    /// Unterschied zwischen beiden ist bewusst klein — groß genug, dass man
    /// die Dehnung spürt, zu klein, um sie als Gummi zu sehen.
    static let indicatorLead = Animation.spring(duration: 0.26, bounce: 0.14)
    static let indicatorTrail = Animation.spring(duration: 0.38, bounce: 0.08)

    /// Der Songtext auf dem Sperrbildschirm rückt zur nächsten Zeile: Die
    /// neue Zeile wächst aus der kleinen Folgezeile groß in die Mitte. Ruhig
    /// und fast ohne Nachfedern: Er bewegt sich alle paar Sekunden, während
    /// man liest — ein Wippen bei jedem Zeilenwechsel würde beim Lesen stören.
    static let lyricScroll = Animation.spring(duration: 0.6, bounce: 0.08)

    /// Die gesungene Zeile räumt die Mitte: schnell, damit sie der neuen
    /// nicht im Weg steht — gehen geht schneller als kommen.
    static let lyricOut = easeOutStrong(duration: 0.34)

    /// Die kleinen Zeilen darüber und darunter: Die alte geht sofort, die
    /// neue kommt erst, wenn die aufsteigende große Zeile ihren Platz fast
    /// geräumt hat — sonst lagen oben drei Texte übereinander.
    static let lyricSideOut = easeOutStrong(duration: 0.18)
    static let lyricSideIn = lyricScroll.delay(0.16)

    /// Die Signatur unter dem Songtext wird beim Hovern zur Glaskarte mit
    /// Zeitleiste und Tasten. Ein Hauch Federung: Die Karte ist ein
    /// Gegenstand, der sich auffaltet.
    static let lockCardMorph = Animation.spring(duration: 0.42, bounce: 0.14)

    /// Das Cover auf dem Sperrbildschirm sinkt bei Pause zurück und tritt bei
    /// Wiedergabe wieder vor — Apple Musics Geste für „läuft / läuft nicht".
    /// Mit einem Hauch Nachfedern, denn das Cover ist ein Gegenstand, der
    /// sich bewegt, kein Schalter, der umspringt.
    static let artworkPlayState = Animation.spring(duration: 0.5, bounce: 0.2)

    /// Der Farbhintergrund der Sperrbildschirm-Karte wechselt mit dem Titel.
    /// Langsam und als reines Überblenden: Er ist Stimmung, nicht Information —
    /// ein schneller Wechsel würde den Blick vom neuen Cover wegziehen.
    static let backdrop = ease(duration: 0.6)

    /// Der Fortschrittsring der Schulstunde rückt einmal pro Minute ein Stück
    /// weiter. Linear, weil er fortlaufend wächst — eine Kurve mit Anlauf
    /// ließe ihn jede Minute kurz anfahren und abbremsen.
    static let ringProgress = Animation.linear(duration: 0.6)

    /// Ein einmaliger Moment (Glocke des Timers, Federn eines Symbols) landet
    /// MIT der Ankunft: Die Insel kreuzt ihr Maß nach gut 0,2 s und schwingt
    /// dann nach — dort setzt er ein, als Teil derselben Geste. Mit 0,45 s
    /// kam er als zweiter Takt, nachdem alles schon stand („an — Pause —
    /// hüpf").
    static let momentDelay: TimeInterval = 0.22

    /// Ein Symbol, das sich selbst zeichnet (Haken des Downloads), beginnt
    /// früher als ein Federn: Der Strich braucht seine
    /// Zeit und soll fertig sein, wenn die Insel steht. Er beginnt, sobald
    /// das Symbol unter der Kamera hervorkommt.
    static let drawDelay: TimeInterval = 0.10

    /// Ein Ring beginnt von vorn (Stundenwechsel): Er schließt sich, das Ende
    /// läuft ihm VORWÄRTS hinterher, bis er leer ist, und erst dann wächst
    /// der neue — nie läuft er rückwärts. Das ist die Dauer des Nachlaufens;
    /// das Wachsen dauert so lange wie jeder Auftritt (`fillInDuration`).
    static let ringWipeDuration: TimeInterval = 0.3

    /// Leeren: Der Stapel sinkt in die Ablage. Schneller als ein Auftritt —
    /// was weggeräumt wird, soll nicht um Aufmerksamkeit bitten.
    static let shelfSinkOut = easeOutStrong(duration: 0.24)

    /// Das erste Kamerabild stellt sich scharf, wie beim Öffnen der Kamera
    /// auf dem iPhone — im selben Takt wie das Einblenden (`backdrop`).
    static let mirrorFocusDuration: TimeInterval = 0.6

    /// Lauftext für zu lange Titel (siehe `MarqueeText`). Linear, weil es
    /// eine gleichmäßige Fahrt ist, kein Ankommen: Jede Kurve ließe den Text
    /// am Anfang zögern und am Ende abbremsen — beim Mitlesen stört beides.
    static func marquee(duration: TimeInterval) -> Animation {
        .linear(duration: duration)
    }

    /// Drück-Feedback (siehe `PressScaleStyle`).
    static let press = Animation.spring(duration: 0.20, bounce: 0.30)

    /// Hover-Aufhellungen. Reine Farbwechsel, keine Bewegung — deshalb eine
    /// kurze Rampe und keine Feder: Eine Feder auf einer Farbe hat nichts,
    /// worüber sie hinausschießen könnte, und kostet nur Zeit.
    static let hover = ease(duration: 0.15)

    /// Ein Element wird zum aktiven Ziel (Drop-Zone, Scrub-Balken unter dem
    /// Zeiger). Etwas lebhafter als `content`: Hier antwortet die UI direkt
    /// auf eine laufende Geste und darf das zeigen.
    static let target = Animation.spring(duration: 0.27, bounce: 0.25)

    /// Losgelassen schnellt der über sein Ende gedehnte Scrub-Balken zurück
    /// — mit sichtbarem Nachfedern, wie ein Gummiband. Reduziert: gar keine
    /// Dehnung (siehe `SeekBar.rubberBand`).
    static let scrubRelease = Animation.spring(duration: 0.45, bounce: 0.4)

    // MARK: - Visualizer

    /// Bildrate, mit der der Visualizer neue Pegel abfragt.
    static let levelTickRate: Double = 30

    // Zwischen zwei Abfragen gleitet jeder Balken LINEAR zum neuen Wert,
    // genau eine Abfrage lang — linear, weil die Bewegung fortlaufend ist:
    // Jede Kurve mit Anlauf würde an jeder Abfrage kurz abbremsen und wieder
    // anfahren. Das Gleiten rechnet Core Animation (`VisualizerBarsView`),
    // keine SwiftUI-`Animation`, damit die App nicht jeden Frame aufwacht.

    /// Pause: Die Balken sinken zu Punkten zusammen, ohne nachzufedern
    /// (Core Animation, siehe `VisualizerBarsView`).
    static let levelSettleDuration: TimeInterval = 0.35

    // MARK: - Bewegungsreduzierte Varianten

    /// Ersatz für JEDE federnde Kurve, wenn „Bewegung reduzieren" aktiv ist:
    /// gleiche gefühlte Dauer, aber ohne Nachschwingen. Das kräftige
    /// Ease-out wie überall: Mit dem eingebauten `.easeOut` setzte mit
    /// „Bewegung reduzieren" jeder Morph spürbar verzögert ein.
    static let reduced = easeOutStrong(duration: 0.22)

    /// Ersatz für die kurzen Kurven (Druck, Hover, Zielwechsel). `reduced`
    /// wäre hier länger als das Original — die Bedienungshilfe darf die
    /// Oberfläche nicht träger machen, nur ruhiger.
    static let reducedFast = easeOutStrong(duration: 0.13)

    static func open(reduceMotion: Bool) -> Animation { reduceMotion ? reduced : open }
    static func close(reduceMotion: Bool) -> Animation { reduceMotion ? reduced : close }
    static func content(reduceMotion: Bool) -> Animation { reduceMotion ? reduced : content }
    static func press(reduceMotion: Bool) -> Animation { reduceMotion ? reducedFast : press }
    static func target(reduceMotion: Bool) -> Animation { reduceMotion ? reducedFast : target }
}

// MARK: - Inhalts-Transitionen

/// Blur + Fade + minimaler Scale — nichts erscheint „aus dem Nichts".
/// Der Blur überbrückt den Crossfade zwischen zwei Zuständen, sodass das Auge
/// EINE Verwandlung sieht statt zweier überlappender Objekte.
///
/// Bei reduzierter Bewegung entfallen Blur und Scale: Es bleibt eine reine
/// Deckkraft-Überblendung, die den Wechsel erklärt, ohne zu bewegen.
private struct BlurFadeModifier: ViewModifier {
    var active: Bool
    var reduceMotion: Bool
    /// Maßstab im verborgenen Zustand. Beim Abgang kleiner
    /// (`contentCollapseScale`): Der Inhalt zieht sich mit der Insel zusammen.
    var hiddenScale: CGFloat = 0.96

    func body(content: Content) -> some View {
        content
            .opacity(active ? 0 : 1)
            .blur(radius: active && !reduceMotion ? 6 : 0)
            .scaleEffect(active && !reduceMotion ? hiddenScale : 1, anchor: .top)
    }
}

// Mockup: nur die Kurven und der Blur-Wechsel sind übernommen, der Rest gehört zur Notch.
extension AnyTransition {
    static func notchInhalt(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: BlurFadeModifier(active: true, reduceMotion: reduceMotion),
                                 identity: BlurFadeModifier(active: false, reduceMotion: reduceMotion))
                .animation(NotchAnimations.content(reduceMotion: reduceMotion).delay(NotchAnimations.contentLeadDelay)),
            removal: .modifier(active: BlurFadeModifier(active: true, reduceMotion: reduceMotion, hiddenScale: NotchAnimations.contentCollapseScale),
                               identity: BlurFadeModifier(active: false, reduceMotion: reduceMotion))
                .animation(NotchAnimations.contentOut))
    }
}
