#!/usr/bin/env python3
"""Prüft die englische Oberfläche: Menüleiste, Kontextmenü, Dialog und Meldungen ohne deutschen Text, dazu die Sprachwahl.

  ./sprache_test.py ORDNER     arbeitet nur an einer Kopie in ORDNER, auf dem virtuellen Bildschirm
"""
import json, os, re, shutil, subprocess, sys, time

HIER = os.path.dirname(os.path.abspath(__file__))
ORDNER = os.path.abspath(sys.argv[1])
os.makedirs(ORDNER, exist_ok=True)
APP = os.environ.get("BLATT_APP", f"{HIER}/Blatt.app")
DEUTSCH = re.compile(r"[äöüÄÖÜß„]|\b(Sichern|Ablage|Bearbeiten|Werkzeug|Darstellung|Fenster|Seite|Seiten|Notiz|Notizen|Abbrechen|Kopie|Marke|Regal|Schrift|Farbe|Fett|Kursiv|Stift|Nach|Als|Feld|Der|Die|Das|nicht)\b")


class Blatt:
    def __init__(self, sprache="en", heft=f"{ORDNER}/kein-heft"):
        self.p = subprocess.Popen([f"{APP}/Contents/MacOS/blatt", "-AppleLanguages", f"({sprache})"],
                                  env=dict(os.environ, BLATT_TEST="1", BLATT_HEFT=heft),
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)

    def __call__(self, befehl):
        self.p.stdin.write(befehl + "\n")
        for zeile in self.p.stdout:
            if zeile.startswith("STAND "):
                return json.loads(zeile[6:])
        raise SystemExit(f"ABGESTÜRZT bei: {befehl} (Code {self.p.poll()})")

    def warte(self, bedingung, sekunden=8):
        ende = time.time() + sekunden
        while True:
            s = self("stand")
            if bedingung(s) or time.time() > ende:
                return s
            time.sleep(0.05)

    def fertig(self):
        if self.p.poll() is None:
            self.p.kill()
            self.p.wait(timeout=5)


fehler = []


def pruefe(was, ok, info=""):
    print(("ok    " if ok else "FEHLT ") + was + ("" if ok else f"   {str(info)[:600]}"), flush=True)
    if not ok:
        fehler.append(was)


def englisch(was, texte):
    pruefe(was, texte and not [t for t in texte if DEUTSCH.search(t)], [t for t in texte if DEUTSCH.search(t)] or texte)


def pdf():
    ziel = f"{ORDNER}/probe-{os.getpid()}-{time.time_ns()}.pdf"
    shutil.copyfile(f"{HIER}/beispiel/Physics Worksheet.pdf", ziel)
    return ziel


for sprache, datei in [("de", "Ablage"), ("fr", "File")]:
    a = Blatt(sprache)
    try:
        a.warte(lambda s: False, 0.5)
        pruefe(f"Sprache {sprache}: Menü {datei}", datei in a("menueleiste")["antwort"], a("menueleiste")["antwort"][:6])
    finally:
        a.fertig()

a = Blatt()
try:
    a(f"oeffne {pdf()}")
    a.warte(lambda s: s.get("blaetter") and not s["liest"])
    titel = a("menueleiste")["antwort"]
    englisch("Menüleiste", titel)
    pruefe("Menü File, Edit, Save Notes als Markdown ohne Heft",
           {"File", "Edit", "View", "Window", "Save", "Undo", "Save as Markdown…"} <= set(titel), titel)
    a("bei 0 100 100")
    s = a("rechtsbei 0 300 300")
    englisch("Kontextmenü auf dem Papier", [p[0] for p in s["menue"]])
    a("menue f cmd")
    a.warte(lambda s: False, 0.3)
    a("taste esc")
    a(f"kopie {ORDNER}/kopie-{os.getpid()}.pdf")
    s = a.warte(lambda s: s["meldung"])
    englisch("Meldung nach Kopie", [s["meldung"]])
    a(f"export {ORDNER}/fest-{os.getpid()}.pdf")
    s = a.warte(lambda s: s["meldung"] and "cop" not in s["meldung"])
    englisch("Meldung nach Export", [s["meldung"]])
    a("menue 2 cmd")
    a("bei 0 200 200")
    a("tippe hello")
    a("taste esc")
    a("schliessen")
    s = a.warte(lambda s: s["dialog"])
    englisch("Dialog beim Schließen", s["dialog"])
    pruefe("Knopf Cancel", a("knopf Cancel")["antwort"] == "")
finally:
    a.fertig()

print(f"\n{len(fehler)} Fehler" if fehler else "\nalles ok")
sys.exit(1 if fehler else 0)
