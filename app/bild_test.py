#!/usr/bin/env python3
"""Bilder öffnen und sichern, auf dem virtuellen Bildschirm, nur an Kopien.

  ./bild_test.py ORDNER
"""
import atexit, hashlib, json, os, subprocess, sys, time

HIER = os.path.dirname(os.path.abspath(__file__))
ORDNER = os.path.realpath(sys.argv[1])
os.makedirs(ORDNER, exist_ok=True)
APP = os.environ.get("BLATT_APP", f"{HIER}/Blatt.app")
fehler = 0
if os.path.exists(f"{ORDNER}/foto.pdf"): os.remove(f"{ORDNER}/foto.pdf")     # vom letzten Lauf, sonst fragt Blatt nach einem anderen Namen


def bildpaar(name):
    png = f"{ORDNER}/quelle.png"
    subprocess.run(["sips", "-s", "format", "png", f"{HIER}/symbol/Blatt.icns", "--out", png], check=True, capture_output=True)
    subprocess.run(["sips", "-s", "format", "jpeg", "-z", "600", "900", png, "--out", f"{ORDNER}/{name}"], check=True, capture_output=True)
    return f"{ORDNER}/{name}"


def masse(p):
    o = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", p], capture_output=True, text=True).stdout.split()
    return int(o[o.index("pixelWidth:") + 1]), int(o[o.index("pixelHeight:") + 1])


def md5(p): return hashlib.md5(open(p, "rb").read()).hexdigest()


def pruefe(text, ok, info=""):
    global fehler
    print(("OK    " if ok else "FEHL  ") + text + ("" if ok else f"  {info}"))
    fehler += not ok


class Blatt:
    def __init__(self, *args):
        self.p = subprocess.Popen([f"{APP}/Contents/MacOS/blatt", "-AppleLanguages", "(de)", *args], env=dict(os.environ, BLATT_TEST="1"),
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
        atexit.register(lambda: self.p.poll() is None and self.p.kill())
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


def schreibe(a, text):
    a("bei 0 120 120")
    a(f"tippe {text}")
    a("taste esc")
    return a("taste esc")


# 1: als PDF daneben
jpg = bildpaar("foto.jpg")
vorher = md5(jpg)
a = Blatt(jpg)
s = a("stand")
pruefe("Bild öffnet, ohne Felder, nicht geändert", s["datei"].endswith("foto.pdf") and not s["kaesten"] and not s["geaendert"], s)
s = schreibe(a, "Hallo Bild")
pruefe("Textfeld auf dem Bild", len(s["kaesten"]) == 1 and s["geaendert"], s)
a.bild("bild-offen.png")
s = a("menue s cmd")
pruefe("⌘S fragt nach PDF oder Bild", bool(s["dialog"]), s)
a("knopf Als PDF sichern")
s = a("stand")
pruefe("PDF liegt neben dem Bild, Blatt arbeitet daran weiter",
       os.path.exists(f"{ORDNER}/foto.pdf") and os.path.realpath(s["datei"]) == f"{ORDNER}/foto.pdf" and not s["geaendert"], s)
pruefe("Bild unverändert", md5(jpg) == vorher)
a.fertig()
a = Blatt(f"{ORDNER}/foto.pdf")
s = a("stand")
pruefe("PDF wieder offen: Feld noch änderbar", len(s["kaesten"]) == 1, s)
a.fertig()

# 2: zurück ins Bild
jpg = bildpaar("ins-bild.jpg")
vorher, groesse = md5(jpg), masse(jpg)
a = Blatt(jpg)
schreibe(a, "Eingebrannt")
a("menue s cmd")
a("knopf Ins Bild sichern")
s = a("stand")
pruefe("Bild geändert, gleiche Pixelmaße", md5(jpg) != vorher and masse(jpg) == groesse, (masse(jpg), groesse))
pruefe("Fenster zeigt das neue Bild ohne Felder", not s["kaesten"] and not s["geaendert"] and s["datei"].endswith("ins-bild.pdf"), s)
pruefe("Original liegt im Papierkorb", os.path.exists(os.path.expanduser("~/.Trash/Original ins-bild.jpg")))
pruefe("kein PDF daneben", not os.path.exists(f"{ORDNER}/ins-bild.pdf"))
a.bild("bild-eingebrannt.png")
a.fertig()
print("ALLES OK" if not fehler else f"{fehler} FEHLER")
