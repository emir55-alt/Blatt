# Vertrag zwischen App (Swift) und Kern (Rust), Etappe 2

Der Kern ist ein Programm `blatt-kern`, **ein Aufruf pro Auftrag**, kein Dauerprozess. Die App legt es neben ihr eigenes Programm (`Blatt.app/Contents/MacOS/blatt-kern`). Rendern und Bearbeiten macht nur Swift. Der Kern wird nur beim Öffnen, Sichern und Exportieren gerufen.

Antwort immer genau ein JSON-Objekt auf stdout. Erfolg: `"ok": true`, Exit 0. Fehler: `{"ok": false, "code": "...", "error": "deutscher Satz"}`, Exit 1. Codes: `password`, `no_incremental`, `not_found`, `verify`, `io`, `other`.

## Aufrufe
    blatt-kern open <pdf>
    blatt-kern save <pdf> <auftrag.json>                 # in dieselbe Datei
    blatt-kern save <pdf> <auftrag.json> --out <ziel>    # Kopie, Original bleibt
    blatt-kern export <pdf> <auftrag.json> <ziel>        # Auftrag anwenden, alles fest einbrennen, Original bleibt

## open
    {"ok": true, "encrypted": false, "incremental_ok": true,
     "annots": [{"nm": "blatt-<uuid>", "page": 0, "rect": [x0,y0,x1,y1], "source": "<JSON-Text>"}]}
Nur Annotationen mit `/BlattSource`. `page` zählt ab 0.

`nm` ist eindeutig. Trägt die Datei ein `/NM` doppelt oder gar nicht (kopierte Seite), heißt das Feld `<NM>~<Seite>~<Nummer>`. Beim nächsten Sichern schreibt der Kern diesen Namen als `/NM` hinein.

## Auftrag
    {"put": [{"nm": "blatt-<uuid>", "page": 0, "rect": [x0,y0,x1,y1], "ap": "/pfad/bild.pdf", "source": "<JSON-Text>"}],
     "remove": ["blatt-<uuid>"]}

- `rect`: PDF-User-Space der Seite (y nach oben), so wie es in `/Rect` steht. Keine Umrechnung im Kern.
- `ap`: einseitiges PDF mit dem Aussehen, **aufrecht wie man es sieht**, MediaBox ab 0,0 in sichtbarer Breite und Höhe (bei 90/270 Grad also gegenüber `rect` vertauscht). Der Kern setzt die `/Matrix` des Form-XObjects nach der Seitendrehung.
- `put` entfernt zuerst jede Annotation mit diesem `nm` auf **allen** Seiten (Wechsel der Seite) und legt sie neu an.
- Entfernt werden nur Annotationen mit `/BlattSource`, fremde bleiben auch bei gleichem Namen.
- `/Annots` wird als neue Liste an die Seite geschrieben (Seiten können sich eine Liste teilen).
- Die App schickt nur neue oder geänderte Felder, Gelöschtes steht in `remove`.
- Jede Art (Text, Formel, Stiftstrich, Häkchen, Unterschrift) wird gleich gespeichert: Annotation `Stamp`, `/F 4`, `/NM`, `/Rect`, `/AP /N`, `/Contents` = lesbarer Text, `/BlattSource` = `source`.
- `/Contents` nimmt der Kern aus `source.text`, sonst leer.

## source
    {"v": 1, "kasten": { ... Swift-Codable von Kasten ... }}
Gehört der App. Der Kern liest davon nur `kasten.text` für `/Contents`. `seite` darin ist egal, es gilt `page`.

## Sichern (im Kern, nur eine Stelle)
1. Original in eine Datei im selben Ordner kopieren (`std::fs::copy`, behält Rechte und Attribute).
2. Kopie öffnen, ändern, inkrementell speichern.
3. Neu öffnen und prüfen: Seitenzahl gleich, jedes `put`-`nm` genau einmal auf seiner Seite, jedes `remove`-`nm` weg.
4. Erst dann über das Ziel umbenennen. Bei jedem Fehler bleibt das Original unberührt, die Kopie wird gelöscht.

Verschlüsselt oder nicht inkrementell speicherbar: `save` ohne `--out` antwortet `no_incremental`. Mit `--out` darf voll neu geschrieben werden und der Katalog bekommt `/BlattKopie true`. Eine unbeschädigte, verschlüsselte Datei mit dieser Marke darf auch ohne `--out` als Ganzes neu geschrieben werden (atomar, mit Prüfung). Braucht die Datei ein Passwort: `password`.

## Die App und die Datei auf der Platte
- Die App behält die Datei im Speicher, wie zuletzt gelesen oder gesichert. Kopie (`--out`) und Export bekommen eine private Abschrift davon als `<pdf>`, gehen also auch, wenn das Original weg ist.
- Vor dem Sichern in dieselbe Datei vergleicht sie. Fehlt die Datei: Kopie anbieten. Wurde sie geändert: nachfragen, dann alle Felder in `put` und alle je bekannten, nicht mehr vorhandenen Namen in `remove`.

## Formularfelder (Etappe 4)
`open` liefert zusätzlich
    "fields": [{"name": "voller.Feldname", "type": "text|checkbox|radio|choice", "page": 0, "rect": [x0,y0,x1,y1],
                "value": "...", "on": "Ja", "options": ["..."], "readonly": false, "multiline": false}]
- Ein Eintrag je Widget. Radioknöpfe sind mehrere Widgets mit gleichem `name`, jedes mit eigenem `on`. Gleicher Name = gleicher Wert, auch über Seiten.
- `value` bei Checkbox und Radio: der gewählte `on`-Wert oder `Off`. `on` nur bei Checkbox und Radio, `options` nur bei choice.

Auftrag zusätzlich (optional): `"fields": [{"name": "...", "value": "..."}]`, nur geänderte.
- Gleicher atomarer Sicherweg. Die Prüfung nach dem Neuöffnen vergleicht die Werte.
- Das Aussehen der Widgets erzeugt **MuPDF**, nicht Swift. Bei kaputten Formularen (PDFKit): altes `/AP` weg, neu erzeugen, `/AS` setzen.
- `export` brennt auch die Widgets ein.

## Radioknöpfe mit gleichem `on` (Etappe 5)
Manche Formulare (PDFKit) geben allen Knöpfen einer Gruppe denselben `on`-Wert. Auftrag: `{"name","value","widget": i}`, i = Index des Widgets innerhalb der Gruppe in der Reihenfolge von `open`.
Der Kern setzt `/AS` nur bei Widget i auf den on-Wert, sonst `Off`, erzeugt fehlende `/Off`-Aussehen, und `open` liest die Wahl aus `/AS` je Widget (nicht aus `/V`). Die Prüfung nach dem Speichern vergleicht `/AS`.
Gilt für Gruppen, in denen sich ein `on` wiederholt. `value` `Off` mit `widget` schaltet alle aus.

## Seiten (Etappe 6)
Auftrag zusätzlich (optional): `"pages": {"order": [alte Indizes in neuer Reihenfolge, gelöschte fehlen], "rotate": {"neuerIndex": 0|90|180|270}}`.
- `rotate` ist der neue absolute Wert von `/Rotate`. `put[].page` und `fields` beziehen sich auf die **neuen** Indizes: Der Kern baut erst die Seiten um, dann schreibt er.
- Die Prüfung nach dem Neuöffnen vergleicht zusätzlich Seitenzahl und Drehung je Seite.
- Gelöschte Seiten: ihre Widgets auch aus `/AcroForm /Fields` entfernen, ihr Inhalt von der Seite (ein Lesezeichen hielte ihn sonst im Export).
- `source.kasten.dreh` (90/180/270, fehlt = aufrecht): wie das Feld auf dem Schirm gedreht ist. Gehört der App. Felder auf gedrehten Seiten schickt sie in `put` neu.
- Neu geschriebene Text- und Auswahlfelder auf gedrehten Seiten bekommen `/MK /R` = Seitendrehung, damit der Wert aufrecht steht.
- Bei einer von außen geänderten Datei werden Seitenänderungen nie in sie geschrieben, nur in eine Kopie.

## Index (Ausbau, Stufe 1)
`blatt-kern index <pdf>` (`-`: die PDF kommt über stdin, für erkannten Text) läuft einmal nach dem Öffnen im Hintergrund, eigener Prozess. Suche, Code kopieren, Verweise und Gliederung arbeiten danach im Speicher der App.
    {"ok": true, "index": {"pages": [{"text","x","lines","code","m","links","label"}], "outline": [{"title","level","page","y"}]}}
- Punkte sind Seitenpunkte von MuPDF (y nach unten). `m` = `[a,b,c,d,tx,ty]` führt in den PDF-Raum der Seite.
- `text`: Zeilen mit `\n` getrennt, am Zeilenende getrennte Wörter zusammengesetzt. `x`: linke Kante je UTF-16-Zeichen, Zehntelpunkte. `lines`: `[Anfang in text, x0, y0, x1, y1]`, Zehntelpunkte.
- `code`: `{"rect", "w": Spaltenbreite, "rows": [[Grundlinie in Zehntelpunkten, "Zeile mit Einzug"]]}`, Leerzeilen als `""`.
- `links`: `{"rect","page","y"}` in der Datei oder `{"rect","uri"}` nach außen. `label`: gedruckte Seitenzahl. `page` und `level` zählen ab 0.
- Die App ordnet über `Blatt.id` zu (Index beim Öffnen). Umsortieren, Drehen und Sichern machen den Index nicht ungültig.

## Marken und Notizen (Ausbau, Stufe 2)
`put[]` bekommt optionale Felder. Fehlt `kind`, ist es wie bisher ein `Stamp` mit `ap`.
    {"nm","page","rect","source", "kind": "highlight|underline|strike|note", "quads": [[8 Zahlen], ...], "color": [r,g,b], "text": "Notiz"}
- `ap` fehlt bei diesen Arten: Das Aussehen baut der **Kern** (Marker: Fläche mit Mischmodus Multiply, sonst Linie; `note`: kleines Zeichen).
- `quads`: je Zeile oben links, oben rechts, unten links, unten rechts, **wie man es auf der gedrehten Seite sieht**, in PDF-User-Space. Nur bei den ersten drei Arten, dort Pflicht. `color`: 0 bis 1, so wie es in `/C` steht.
- Gespeichert als Standard: `/Subtype Highlight|Underline|StrikeOut|Text`, `/QuadPoints`, `/C`, `/Contents` = `text`, dazu wie immer `/NM`, `/F 4`, `/AP`, `/BlattSource`. Kein `/T` (kein Name in der Datei).
- `note` zusätzlich `/Name /Comment` und die Schalter NoZoom und NoRotate. Auf Seiten mit `/Rotate` ≠ 0 stattdessen nur `/F 4` und eine gegengedrehte `/Matrix`, weil PDFKit und das Einbrennen NoRotate ignorieren.
- Die Prüfung nach dem Sichern vergleicht auch Unterart, Anzahl der Vierecke und `/Contents`.
- `export` brennt Marken ein. Notiztexte stehen dann nicht mehr in der Datei.

`open` liefert zusätzlich die Marken **anderer Programme**, nur zum Lesen:
    "marks": [{"page", "kind": "highlight|underline|strike|note", "rect", "quads", "color": [r,g,b] oder null, "text"}]
Ohne die eigenen (`/BlattSource`), ohne versteckte. `Squiggly` zählt als `underline`. Sie werden nie geändert.

## Passwort (Ausbau, Stufe 2)
`blatt-kern --pw plain <pdf>` schreibt die entschlüsselte PDF als Bytes auf stdout (bei Fehler Code ≠ 0 und das übliche JSON). Die App nutzt das nur, wenn PDFKit das richtige Passwort ablehnt (Umlaute), und legt die Bytes nie auf die Platte.
`--pw` als erstes Argument vor jedem Aufruf: Der Kern liest das Passwort als erste Zeile von stdin (nie als Argument, das sähe man in `ps`).
Ohne `--pw` bei geschützter Datei: `password`. Mit falschem Passwort: `password_wrong`. Es gilt für die Quelle und für die Prüfung der geschriebenen Datei, nicht für `ap`.
Geschützte Dateien bleiben beim Sichern geschützt (`Encryption::Keep`), sonst gelten die Regeln für verschlüsselte Dateien von oben.
