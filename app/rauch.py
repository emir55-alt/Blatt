#!/usr/bin/env python3
"""Kurzer Rauchtest auf dem virtuellen Bildschirm, nur an einer Kopie des Übungsblatts.

  ./rauch.py ORDNER     Kopie, Bilder und Export landen in ORDNER
"""
import atexit, json, os, shutil, subprocess, sys, time

HIER = os.path.dirname(os.path.abspath(__file__))
WERKZEUG = os.path.expanduser("~/.claude/skills/screen-check/bin")
ORDNER = os.path.abspath(sys.argv[1])
os.makedirs(ORDNER, exist_ok=True)
APP = os.environ.get("BLATT_APP", f"{HIER}/Blatt.app")
PDF = f"{ORDNER}/probe.pdf"
shutil.copyfile(f"{HIER}/beispiel/Physics Worksheet.pdf", PDF)


class Blatt:
    def __init__(self, *args):
        self.p = subprocess.Popen([f"{APP}/Contents/MacOS/blatt", "-AppleLanguages", "(de)", *args], env=dict(os.environ, BLATT_TEST="1"),
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
        atexit.register(self.ende)
        time.sleep(1.5)

    def __call__(self, befehl):
        self.p.stdin.write(befehl + "\n")
        for zeile in self.p.stdout:
            if zeile.startswith("STAND "):
                self.s = json.loads(zeile[6:])
                return self.s
        raise SystemExit(f"ABGESTÜRZT bei: {befehl} (Code {self.p.poll()})")

    def bild(self, name):
        time.sleep(0.5)
        subprocess.run(["screencapture", "-x", "-o", f"-l{self.s['fenster']}", f"{ORDNER}/{name}"]).returncode and print(f"      KEIN BILD {name}: Bildschirm gesperrt oder im Ruhezustand")

    def fertig(self):
        self.p.stdin.write("ende\n")
        self.p.wait(timeout=5)

    def ende(self):
        if self.p.poll() is None:
            self.p.terminate()      # nur der selbst gestartete Prozess
            self.p.wait(timeout=5)


fehler = []


def pruefe(was, ok, info=""):
    print(("ok    " if ok else "FEHLT ") + was + ("" if ok else f"   {info}"))
    if not ok:
        fehler.append(was)


HAT = os.path.exists(f"{WERKZEUG}/vdisplay")          # ohne das Werkzeug braucht es einen echten zweiten Bildschirm
war_an = not HAT or "off" not in subprocess.run([f"{WERKZEUG}/vdisplay", "status"], capture_output=True, text=True).stdout.lower()
if not war_an:
    subprocess.run([f"{WERKZEUG}/vdisplay", "on"], stdout=subprocess.DEVNULL)
time.sleep(1)

a = Blatt()
s = a("stand")
pruefe("ohne Argument: leerer Zustand", s["datei"] == "", s)
a.bild("leer.png")
a(f"oeffne {PDF}")
s = a("stand")
pruefe("öffnen: Dokument ohne Felder, nicht geändert", s["datei"].endswith("probe.pdf") and not s["kaesten"] and not s["geaendert"], s)
a("bei 0 116 79")
a("tippe Max Muster, Größe und Maße")
s = a("menue s cmd")
pruefe("⌘S beim Schreiben: gesichert, Schreibmodus bleibt", not s["geaendert"] and s["schreibt"] and not s["dialog"], s)
a("taste esc")
a("taste esc")      # erst Schreiben beenden, dann Auswahl aufheben
a("bei 0 82 402")
a("tippe x_1 = (-b + sqrt(b^2 - 4ac)) / (2a)")
a("taste esc")
a("taste esc")
a("taste s")
a("zieh 0 100 500 260 540")
a("taste h")
a("bei 0 300 107")
s = a("taste esc")
pruefe("vier Felder, ungesichert", len(s["kaesten"]) == 4 and s["geaendert"], s)
s = a("menue s cmd")
pruefe("alle Arten gesichert", not s["geaendert"] and not s["dialog"], s)
vorher = s["kaesten"]
a("taste esc")
a.bild("gesichert.png")
a.fertig()

a = Blatt(PDF)
s = a("stand")
pruefe("Pfadargument: vier Felder wieder da, nicht geändert", len(s["kaesten"]) == 4 and not s["geaendert"], s)
gleich = lambda x, y: x["nm"] == y["nm"] and x["text"] == y["text"] and x["art"] == y["art"] and all(abs(x[n] - y[n]) < 0.01 for n in "xywh")
pruefe("Lage, Größe und Text unverändert", len(s["kaesten"]) == 4 and all(map(gleich, vorher, s["kaesten"])), (vorher, s["kaesten"]))
a.bild("wieder.png")
a("box 0 mitte 60 20")
a("taste esc")
a("box 1 mitte 0 0")
s = a("taste weg")
pruefe("verschieben und löschen: ungesichert", len(s["kaesten"]) == 3 and s["geaendert"], s)
s = a(f"export {ORDNER}/abgabe.pdf")
pruefe("Export gelingt, Marke bleibt", os.path.exists(f"{ORDNER}/abgabe.pdf") and s["geaendert"] and not s["dialog"], s)
s = a(f"kopie {ORDNER}/kopie.pdf")
pruefe("Kopie: Blatt arbeitet an der Kopie weiter", s["datei"].endswith("kopie.pdf") and not s["geaendert"], s)
a("box 0 mitte 10 10")
a("schliessen")
s = a("stand")
pruefe("Schließen mit Änderungen fragt", bool(s["dialog"]), s)
a.bild("frage.png")
s = a("knopf Abbrechen")
s = a("stand")
pruefe("Abbrechen behält alles", s["geaendert"] and not s["dialog"], s)
a("beenden")
s = a("stand")
pruefe("Beenden mit Änderungen fragt", bool(s["dialog"]), s)
a("knopf Abbrechen")
s = a(f"oeffne {PDF}")
s = a("stand")
pruefe("anderes Öffnen: zweiter Reiter, der erste behält seine Änderungen",
       s["datei"].endswith("probe.pdf") and len(s["alle"]) == 2 and s["alle"][0][1] and not s["dialog"], s)
a("zu 0")
s = a("stand")
pruefe("Reiter mit Änderungen schließen fragt", bool(s["dialog"]), s)
a("knopf Nicht sichern")
s = a("stand")
pruefe("Nicht sichern: erste Datei mit vier Feldern", s["datei"].endswith("probe.pdf") and len(s["kaesten"]) == 4 and not s["geaendert"], s)
a.fertig()

if not war_an:
    subprocess.run([f"{WERKZEUG}/vdisplay", "off"], stdout=subprocess.DEVNULL)
print("alles gut" if not fehler else f"{len(fehler)} fehlgeschlagen")
sys.exit(1 if fehler else 0)
