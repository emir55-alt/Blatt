#!/usr/bin/env python3
"""Einrasten in gedruckten Formularen, auf dem virtuellen Bildschirm, nur an selbst erzeugten Dateien.

  ./einrast_test.py ORDNER [pdf|scan]     dasselbe Formular gezeichnet und als schiefer, verrauschter Scan (ohne Angabe beide)
"""
import atexit, json, os, random, subprocess, sys, time
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HIER = os.path.dirname(os.path.abspath(__file__))
ORDNER = os.path.realpath(sys.argv[1])
os.makedirs(ORDNER, exist_ok=True)
APP = os.environ.get("BLATT_APP", f"{HIER}/Blatt.app")
fehler = []


def pruefe(was, ok, info=""):
    print(("ok    " if ok else "FEHLT ") + was + ("" if ok else f"   {info}"), flush=True)
    if not ok:
        fehler.append(was)


# x0, y0, x1, y1 von oben links in Punkten
LINIEN = [(100, 200, 400, 200)]
PUNKTE = [(100, 260, 400)]
KAESTEN = [(60, 300, 300, 330), (60, 360, 70, 370), (120, 358, 136, 374), (60, 420, 500, 520)]
GITTER = (60, 560, 340, 644, 14)
KREIS = (200, 366, 6)
TEXTE = [(60, 198, 12, "Name:"), (64, 309, 7, "Vorname"), (76, 370, 11, "ja"),
         (60, 700, 12, "BITTE IN BLOCKSCHRIFT AUSFUELLEN UND UNTERSCHREIBEN"), (60, 716, 12, "Danach geben Sie das Blatt im Sekretariat ab, danke.")]


def striche():
    aus = list(LINIEN)
    for a, b, c, d in KAESTEN:
        aus += [(a, b, c, b), (a, d, c, d), (a, b, a, d), (c, b, c, d)]
    a, b, c, d, s = GITTER
    aus += [(a, y, c, y) for y in range(b, d + 1, s)] + [(x, b, x, d) for x in range(a, c + 1, s)]
    return aus


def als_pdf(pfad):
    z = ["0.5 w"] + [f"{a} {842 - b} m {c} {842 - d} l S" for a, b, c, d in striche()]
    z += [f"{x} {842 - y} 1 1 re f" for a, y, c in PUNKTE for x in range(a, c, 3)]
    x, y, r = KREIS; k = r * 0.5523; y = 842 - y
    z += [f"{x + r} {y} m {x + r} {y + k} {x + k} {y + r} {x} {y + r} c {x - k} {y + r} {x - r} {y + k} {x - r} {y} c {x - r} {y - k} {x - k} {y - r} {x} {y - r} c {x + k} {y - r} {x + r} {y - k} {x + r} {y} c S"]
    z += [f"BT /F1 {g} Tf {x} {842 - y} Td ({t}) Tj ET" for x, y, g, t in TEXTE]
    inhalt = "\n".join(z).encode()
    teile = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>",
             b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>",
             b"<</Length %d>>stream\n%s\nendstream" % (len(inhalt), inhalt), b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>"]
    aus, orte = b"%PDF-1.4\n", []
    for i, t in enumerate(teile, 1):
        orte.append(len(aus)); aus += b"%d 0 obj\n%s\nendobj\n" % (i, t)
    ab = len(aus)
    aus += b"xref\n0 6\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % o for o in orte) + b"trailer<</Size 6/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF" % ab
    open(pfad, "wb").write(aus)


def als_scan(pfad):
    m = 200 / 72
    b = Image.new("L", (round(595 * m), round(842 * m)), 238)
    d = ImageDraw.Draw(b)
    for s in striche():
        d.line([v * m for v in s], fill=60, width=2)
    for a, y, c in PUNKTE:
        for x in range(a, c, 3):
            d.rectangle([x * m, y * m, (x + 1) * m, (y + 1) * m], fill=60)
    x, y, r = KREIS
    d.ellipse([(x - r) * m, (y - r) * m, (x + r) * m, (y + r) * m], outline=60, width=2)
    for x, y, g, t in TEXTE:
        d.text((x * m, y * m), t, fill=50, font=ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", round(g * m)), anchor="ls")
    b = b.rotate(0.3, Image.BICUBIC, fillcolor=238).filter(ImageFilter.GaussianBlur(0.6))
    random.seed(1)
    rausch = Image.frombytes("L", b.size, random.randbytes(b.width * b.height)).point(lambda v: v // 16)
    b = Image.blend(b, Image.composite(b, rausch, Image.new("L", b.size, 255)), 0).convert("L")
    b = Image.frombytes("L", b.size, bytes(max(0, p - r) for p, r in zip(b.tobytes(), rausch.tobytes())))
    b.save(pfad, "PDF", resolution=200, quality=70)


class Blatt:
    def __init__(self, heim):
        self.p = subprocess.Popen([f"{APP}/Contents/MacOS/blatt", "-AppleLanguages", "(de)"], env=dict(os.environ, BLATT_TEST="1", CFFIXED_USER_HOME=heim),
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


def lauf(art):
    datei, spiel = f"{ORDNER}/{art}-{os.getpid()}.pdf", 1.5 if art == "pdf" else 4       # der Scan liegt schief
    (als_pdf if art == "pdf" else als_scan)(datei)
    a = Blatt(f"{ORDNER}/heim-{art}")
    a(f"oeffne {datei}"); time.sleep(1); a("fenster 1280 820")
    nah = lambda x, y: abs(x - y) <= spiel

    def text(x, y, inhalt="Muster"):
        """Klickt, tippt, gibt das neue Feld zurück und wählt es ab."""
        n = len(a("stand")["kaesten"])
        a(f"bei 0 {x} {y}"); a(f"tippe {inhalt}"); a("taste esc")
        s = a("taste esc")
        return s["kaesten"][-1] if len(s["kaesten"]) == n + 1 else {"fest": None, "x": 0, "y": 0, "w": 0, "h": 0}

    def sitzt(k, x, w, unten=None, mitte=None):
        return k["fest"] and nah(k["x"], x) and abs(k["w"] - w) <= 2 * spiel and (unten is None or nah(k["y"] + k["h"], unten)) and (mitte is None or nah(k["y"] + k["h"] / 2, mitte))

    def haken(x, y): return a(f"bei 0 {x} {y}")["kaesten"]

    def drin(k, x, y, gross): return k["art"] == "Häkchen" and nah(k["x"] + k["w"] / 2, x) and nah(k["y"] + k["h"] / 2, y) and 0.6 * gross <= k["w"] <= 1.15 * gross

    k = text(250, 192); pruefe(f"{art}: Text steht auf der Linie, so breit wie sie", sitzt(k, 101, 298, unten=200), k)
    k = text(300, 254); pruefe(f"{art}: gepunktete Linie", sitzt(k, 101, 298, unten=260), k)
    k = text(200, 320); pruefe(f"{art}: Zelle, unter der kleinen Beschriftung", sitzt(k, 63, 234, mitte=320), k)
    k = text(200, 450); pruefe(f"{art}: hoher Rahmen, Höhe vom Klick", sitzt(k, 63, 434, mitte=450), k)
    k = text(202, 604); pruefe(f"{art}: Rechenkästchen bleiben frei", k["fest"] is False, k)
    k = text(450, 640); pruefe(f"{art}: leere Stelle bleibt frei", k["fest"] is False and nah(k["x"], 450), k)
    k = text(200, 690); pruefe(f"{art}: Großbuchstaben sind keine Linie", k["fest"] is False, k)
    text(420, 300); a("taste h")
    n = len(a.s["kaesten"])
    k = haken(67, 363); pruefe(f"{art}: Häkchen sitzt im Kästchen", len(k) == n + 1 and drin(k[-1], 65, 365, 10), k[-1])
    k = haken(124, 377); pruefe(f"{art}: knapp daneben geklickt, größeres Kästchen", len(k) == n + 2 and drin(k[-1], 128, 366, 16), k[-1])
    k = haken(203, 368); pruefe(f"{art}: runder Auswahlknopf", len(k) == n + 3 and drin(k[-1], 200, 366, 12), k[-1])
    a("taste esc"); a("taste h")
    k = haken(66, 366); pruefe(f"{art}: zweiter Klick nimmt das Häkchen weg", len(k) == n + 2, len(k))
    k = a("menue z cmd")["kaesten"]; pruefe(f"{art}: ⌘Z bringt es zurück", len(k) == n + 3, len(k))
    k = haken(520, 366); pruefe(f"{art}: ohne Kästchen sitzt es am Klick", len(k) == n + 4 and nah(k[-1]["x"] + k[-1]["w"] / 2, 520) and abs(k[-1]["w"] - 14.4) < 0.1, k[-1])
    a("taste esc")
    i = next(i for i, k in enumerate(a.s["kaesten"]) if k["art"] == "Häkchen")
    a(f"box {i} mitte 0 0"); s = a("stil farbe blau"); pruefe(f"{art}: Größe des Häkchens gilt nicht für den nächsten Text", s["vorgabe"][1] == 12, s["vorgabe"])
    a("taste esc")
    subprocess.run(["screencapture", "-x", "-o", f"-l{a.s['fenster']}", f"{ORDNER}/{art}.png"])
    vorher = a.s["kaesten"]
    s = a("menue s cmd"); a(f"zu 0"); a(f"oeffne {datei}"); time.sleep(1); s = a("stand")
    pruefe(f"{art}: gesichert und wieder geöffnet, alles am selben Ort", len(s["kaesten"]) == len(vorher) and all(abs(p[n] - q[n]) < 0.05 for p, q in zip(vorher, s["kaesten"]) for n in "xywh"), s["kaesten"])
    # Nachtpapier und gedrehte Seite: dieselbe Linie, andere Lage
    for k in range(len(vorher)): a("box 0 mitte 0 0"); a("taste weg")
    a("nacht 300 300"); time.sleep(1)
    k = text(250, 192); pruefe(f"{art}: auf Nachtpapier", sitzt(k, 101, 298, unten=200), k)
    a("nacht 300 300"); a("seitenmenue 0 rechts"); a("seitenmenue 0 rechts"); time.sleep(0.5)
    k = text(595 - 250, 842 - 208); pruefe(f"{art}: auf den Kopf gedrehte Seite", sitzt(k, 595 - 400 + 1, 298, unten=842 - 200), k)
    a.p.stdin.write("ende\n"); a.p.wait(timeout=5)


for art in sys.argv[2:] or ["pdf", "scan"]:
    lauf(art)
print("alles gut" if not fehler else f"{len(fehler)} fehlgeschlagen")
sys.exit(1 if fehler else 0)
