#!/usr/bin/env python3
"""Absturzrettung: Ungesichertes überlebt SIGKILL, und Altes kommt nie zurück. Auf dem virtuellen Bildschirm.

  ./rettung_test.py ORDNER [NAME ...]     arbeitet nur in ORDNER; NAME wählt einzelne Abschnitte
"""
import base64, copy, hashlib, io, json, os, shutil, signal, stat, subprocess, sys, threading, time, uuid
from concurrent.futures import ThreadPoolExecutor

HIER = os.path.dirname(os.path.abspath(__file__))
ORDNER = os.path.realpath(sys.argv[1]) + f"/lauf-{os.getpid()}"       # immer neu: sonst liegen Stände vom letzten Lauf da
os.makedirs(ORDNER, exist_ok=True)
APP = os.environ.get("BLATT_APP", f"{HIER}/Blatt.app")
ABLAGE = subprocess.run(["getconf", "DARWIN_USER_TEMP_DIR"], capture_output=True, text=True).stdout.strip() + "blatt-rettung"
MELDUNG = "Ungesichertes vom letzten Mal ist wieder da"

lokal = threading.local()
fehler, laufende = [], []


def sag(text):
    print(text, file=getattr(lokal, "aus", None) or sys.stdout, flush=True)


def pruefe(was, ok, info=""):
    sag(("ok    " if ok else "FEHLT ") + was + ("" if ok else f"   {str(info)[:500]}"))
    if not ok:
        fehler.append(was)


class Blatt:
    def __init__(self, *args):
        self.p = subprocess.Popen([f"{APP}/Contents/MacOS/blatt", "-AppleLanguages", "(de)", *args], env=dict(os.environ, BLATT_TEST="1"),
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
        laufende.append(self.p)

    def __call__(self, befehl):
        self.p.stdin.write(befehl + "\n")
        for zeile in self.p.stdout:
            if zeile.startswith("STAND "):
                self.s = json.loads(zeile[6:])
                return self.s
        raise RuntimeError(f"ABGESTÜRZT bei: {befehl} (Code {self.p.wait()})")

    def auf(self, pfad):
        self(f"oeffne {pfad}")
        return self("stand")

    def absturz(self):
        self.p.send_signal(signal.SIGKILL)
        self.p.wait(timeout=5)

    def fertig(self):
        if self.p.poll() is None:
            self.p.stdin.write("ende\n")
            self.p.wait(timeout=5)


def pdf(name, seiten=4, formular=False, marke=""):
    """Eine kleine PDF mit Textzeilen, auf Wunsch mit Textfeld und Häkchen."""
    obj = {1: "", 2: "", 3: "<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>"}
    def neu(t):
        obj[len(obj) + 1] = t
        return len(obj)
    def strom(t, kopf=""):
        return f"<<{kopf}/Length {len(t)}>>stream\n{t}\nendstream"
    kinder, felder = [], []
    for i in range(seiten):
        text = strom("BT /F 14 Tf " + " ".join(f"1 0 0 1 72 {760 - 30 * z} Tm (Seite {i + 1} Zeile {z} Alpha Beta Gamma Delta {marke}) Tj" for z in range(8)) + " ET")
        s = neu("")
        inhalt = neu(text)
        annots = ""
        if formular and i == 0:
            leer = neu(strom("", "/Type/XObject/Subtype/Form/BBox[0 0 16 16]"))
            voll = neu(strom("2 2 12 12 re f", "/Type/XObject/Subtype/Form/BBox[0 0 16 16]"))
            a = neu(f"<</Type/Annot/Subtype/Widget/FT/Tx/T(name)/Rect[72 300 300 324]/P {s} 0 R/DA(/F 12 Tf 0 g)/F 4>>")
            b = neu(f"<</Type/Annot/Subtype/Widget/FT/Btn/T(ja)/Rect[72 250 88 266]/P {s} 0 R/V/Off/AS/Off/F 4/AP<</N<</Yes {voll} 0 R/Off {leer} 0 R>>>>>>")
            felder = [a, b]
            annots = f"/Annots[{a} 0 R {b} 0 R]"
        obj[s] = f"<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Resources<</Font<</F 3 0 R>>>>/Contents {inhalt} 0 R{annots}>>"
        kinder.append(s)
    form = f"/AcroForm<</Fields[{' '.join(f'{f} 0 R' for f in felder)}]/DR<</Font<</F 3 0 R>>>>>>" if felder else ""
    obj[1] = f"<</Type/Catalog/Pages 2 0 R{form}>>"
    obj[2] = f"<</Type/Pages/Count {seiten}/Kids[{' '.join(f'{k} 0 R' for k in kinder)}]>>"
    d = bytearray(b"%PDF-1.7\n")
    orte = []
    for n in sorted(obj):
        orte.append(len(d))
        d += f"{n} 0 obj\n{obj[n]}\nendobj\n".encode()
    xref = len(d)
    d += f"xref\n0 {len(obj) + 1}\n0000000000 65535 f \n".encode() + "".join(f"{o:010d} 00000 n \n" for o in orte).encode()
    d += f"trailer\n<</Size {len(obj) + 1}/Root 1 0 R>>\nstartxref\n{xref}\n%%EOF\n".encode()
    pfad = f"{ORDNER}/{name}"
    open(pfad, "wb").write(d)
    return pfad


def ort(pfad):
    """Die Rettungsdatei zu einer Datei. Foundation schreibt /private/tmp als /tmp."""
    p = os.path.realpath(pfad)
    if p.startswith(("/private/tmp/", "/private/var/")):
        p = p[len("/private"):]
    return f"{ABLAGE}/{hashlib.sha256(p.encode()).hexdigest()}.json"


def liegt(pfad):
    """Der Inhalt der Rettungsdatei, None wenn keine oder eine unlesbare da ist."""
    try:
        return json.loads(base64.b64decode(json.load(open(ort(pfad)))["inhalt"]))
    except (OSError, ValueError, KeyError):
        return None


def warte_stand(pfad, bedingung=lambda i: True, sekunden=5):
    ende = time.time() + sekunden
    while time.time() < ende:
        i = liegt(pfad)
        if i is not None and bedingung(i):
            return i
        time.sleep(0.05)
    return None


def texte(x):
    return sorted(k["text"] for k in x["kaesten"])


def md5(p):
    return hashlib.md5(open(p, "rb").read()).hexdigest()


def feld(a, text, x=200, y=400, seite=0, offen=False):
    a(f"rechtsbei {seite} {x} {y}")
    a("waehle Neues Feld hier")
    s = a(f"tippe {text}")
    if not offen:
        a("taste esc")
        s = a("taste esc")
    return s


def hat(t):
    return lambda i: any(k.get("text") == t or t in json.dumps(k, ensure_ascii=False) for k in i["kaesten"])


def marke_und_notiz(a):
    a("textwahl 0 72 78 330 86")
    a("waehlebar")
    a("taste 1")
    a("taste n")
    a("tippe Randnotiz")
    a("taste esc")
    return a("taste esc")


# MARK: Abschnitte

def grundfall():
    p = pdf("grund.pdf")
    vorher = md5(p)
    a = Blatt()
    a.auf(p)
    s = marke_und_notiz(a)
    t0 = time.time()
    s = feld(a, "Textfeld eins")
    soll = a("stand")["kaesten"]
    i = warte_stand(p, lambda i: len(i["kaesten"]) == 2)
    pruefe("Stand liegt nach etwa einer Sekunde da", i and time.time() - t0 < 3, (i, soll))
    pruefe("Rechte: Ordner 0700, Datei 0600", stat.S_IMODE(os.stat(ABLAGE).st_mode) == 0o700 and i and stat.S_IMODE(os.stat(ort(p)).st_mode) == 0o600,
           (oct(os.stat(ABLAGE).st_mode), i and oct(os.stat(ort(p)).st_mode)))
    a.absturz()
    pruefe("PDF nach Absturz unberührt", md5(p) == vorher)
    b = Blatt()
    s = b.auf(p)
    pruefe("Marke mit Notiz und Textfeld überleben", [(k["art"], k["text"]) for k in s["kaesten"]] == [(k["art"], k["text"]) for k in soll] and len(soll) == 2
           and "Randnotiz" in texte(s) and s["geaendert"], (soll, s["kaesten"]))
    pruefe("Meldung beim Wiederherstellen", s["meldung"] == MELDUNG, s["meldung"])
    subprocess.run(["screencapture", "-x", "-o", f"-l{s['fenster']}", f"{ORDNER}/wiederhergestellt.png"])
    s = b("widerruf")
    pruefe("Ein Widerruf stellt den Dateistand her", not s["kaesten"] and not s["geaendert"], s["kaesten"])
    time.sleep(1.4)
    pruefe("Nach dem Widerruf liegt nichts mehr da", not os.path.exists(ort(p)))
    s = b("menue z cmd shift")
    pruefe("Wiederholen bringt es zurück und merkt es wieder", len(s["kaesten"]) == 2 and warte_stand(p), s["kaesten"])
    pruefe("PDF bleibt bis zum Sichern gleich", md5(p) == vorher)
    b.fertig()


def seiten():
    p = pdf("seiten.pdf")
    a = Blatt()
    a.auf(p)
    a("seitenmenue 1 weg")
    a("seitenzieh 2 0")
    s = a("seitenmenue 1 rechts")
    soll = s["seiten"]
    i = warte_stand(p, lambda i: [[x["id"], x["dreh"]] for x in i["blaetter"]] == soll)
    a.absturz()
    b = Blatt()
    s = b.auf(p)
    pruefe("Seite löschen, verschieben, drehen überleben", i and soll == [[3, 0], [0, 90], [2, 0]] and s["seiten"] == soll, (soll, s["seiten"]))
    s = b("widerruf")
    pruefe("Ein Widerruf stellt auch die Seiten her", s["seiten"] == [[0, 0], [1, 0], [2, 0], [3, 0]] and not s["geaendert"], s["seiten"])
    b.fertig()


def formular():
    p = pdf("formular.pdf", formular=True)
    a = Blatt()
    s = a.auf(p)
    a("feld 0")
    a("tippe Muster Max")
    a("taste esc")
    s = a("feld 1")
    soll = s["formular"]
    warte_stand(p, lambda i: len(i["werte"]) == 2)
    a.absturz()
    b = Blatt()
    s = b.auf(p)
    pruefe("Formularwerte überleben", [f[2] for f in soll] == ["Muster Max", "Yes"] and s["formular"] == soll and s["meldung"] == MELDUNG, (soll, s["formular"]))
    s = b("widerruf")
    pruefe("Ein Widerruf leert das Formular wieder", [f[2] for f in s["formular"]] == ["", "Off"] and not s["geaendert"], s["formular"])
    b.fertig()


def beim_tippen():
    p = pdf("tippen.pdf", formular=True)
    a = Blatt()
    a.auf(p)
    feld(a, "halber Sa", offen=True)
    i = warte_stand(p, hat("halber Sa"))
    a.absturz()
    b = Blatt()
    s = b.auf(p)
    pruefe("Absturz mitten beim Tippen im Textfeld", i and texte(s) == ["halber Sa"] and not s["schreibt"], s["kaesten"])
    b("feld 0")
    b("tippe Halb")
    i = warte_stand(p, lambda i: i["werte"].get("name") == "Halb")
    b.absturz()
    c = Blatt()
    s = c.auf(p)
    pruefe("Absturz mitten beim Tippen im Formularfeld", i and s["formular"][0][2] == "Halb" and texte(s) == ["halber Sa"], (s["formular"], s["kaesten"]))
    c.fertig()


def sichern():
    p = pdf("sichern.pdf")
    a = Blatt()
    a.auf(p)
    feld(a, "bleibt")
    warte_stand(p, hat("bleibt"))
    a.absturz()
    a = Blatt()
    a.auf(p)
    s = a("menue s cmd")
    pruefe("Nach dem Sichern liegt nichts mehr da", not s["geaendert"] and not os.path.exists(ort(p)), s["dialog"])
    a.absturz()
    b = Blatt()
    s = b.auf(p)
    pruefe("Wiederhergestelltes sichern und neu öffnen: nichts doppelt", texte(s) == ["bleibt"] and not s["geaendert"] and s["meldung"] != MELDUNG, s["kaesten"])
    # Gelöscht und gleich gesichert, während der alte Stand noch liegt
    feld(b, "weg damit", y=500)
    warte_stand(p, hat("weg damit"))
    s = b("stand")
    n = next(i for i, k in enumerate(s["kaesten"]) if k["text"] == "weg damit")
    b(f"box {n} mitte 0 0")
    b("taste weg")
    b("menue s cmd")
    b.absturz()
    c = Blatt()
    s = c.auf(p)
    pruefe("Absturz direkt nach dem Sichern bringt nichts Altes zurück", texte(s) == ["bleibt"] and not s["geaendert"], texte(s))
    # Nach gesicherten Seitenänderungen zählt die neue Ordnung der Datei
    c("seitenmenue 0 weg")
    c("menue s cmd")
    feld(c, "danach", y=500, seite=1)
    c("seitenmenue 1 rechts")
    warte_stand(p, lambda i: hat("danach")(i) and i["blaetter"][1]["dreh"] == 90)
    soll = c("stand")
    c.absturz()
    d = Blatt()
    s = d.auf(p)
    was = lambda s: ([x[1] for x in s["seiten"]], [(k["text"], k["seite"], k["dreh"], k["pdf"]) for k in s["kaesten"]])
    pruefe("Nach gesicherter Seitenänderung weiter ändern und abstürzen", len(s["seiten"]) == 3 and was(s) == was(soll), (was(soll), was(s)))
    d.fertig()


def aufraeumen():
    p, q, r = pdf("verwerfen.pdf"), pdf("tab.pdf"), pdf("ende.pdf")
    a = Blatt()
    a.auf(p)
    feld(a, "x")
    warte_stand(p)
    a("beenden")
    s = a("knopf Abbrechen")
    s = a("stand")
    pruefe("Beenden abgebrochen: Stand bleibt liegen", s["geaendert"] and liegt(p), s)
    a("zu 0")
    a("knopf Nicht sichern")
    a("stand")
    pruefe("Nach Tab schließen ohne Sichern liegt nichts da", not os.path.exists(ort(p)))
    a.auf(q)
    feld(a, "y")
    warte_stand(q)
    a("schliessen")
    a("stand")
    a("knopf Abbrechen")
    a("beenden")
    a("stand")
    a.p.stdin.write("knopf Nicht sichern\n")
    a.p.wait(timeout=5)
    pruefe("Nach Verwerfen beim Beenden liegt nichts da", not os.path.exists(ort(q)))
    a = Blatt()
    a.auf(r)
    feld(a, "z")
    warte_stand(r)
    a("menue s cmd")
    a.p.stdin.write("beenden\n")
    a.p.wait(timeout=5)
    pruefe("Nach Sichern und Beenden liegt nichts da", not os.path.exists(ort(r)))


def zweimal_und_zwei_tabs():
    p, q = pdf("eins.pdf"), pdf("zwei.pdf")
    a = Blatt()
    a.auf(p)
    feld(a, "erstes")
    a.auf(q)
    feld(a, "zweites")
    warte_stand(p, hat("erstes"))
    warte_stand(q, hat("zweites"))
    a.absturz()
    b = Blatt()
    s = b.auf(p)
    b.absturz()                       # gleich wieder, noch bevor neu geschrieben ist
    b = Blatt()
    s = b.auf(p)
    pruefe("Zweimal hintereinander abgestürzt", texte(s) == ["erstes"], s["kaesten"])
    feld(b, "dazu", y=500)
    warte_stand(p, hat("dazu"))
    b.absturz()
    b = Blatt()
    s = b.auf(p)
    pruefe("Nach weiterem Ändern und Absturz ist beides da", texte(s) == ["dazu", "erstes"], s["kaesten"])
    s = b.auf(q)
    pruefe("Zwei Tabs: jeder bekommt seins", texte(s) == ["zweites"] and [x[1] for x in s["alle"]] == [True, True], (s["kaesten"], s["alle"]))
    b.fertig()


def bild():
    png, jpg = f"{ORDNER}/q.png", f"{ORDNER}/foto.jpg"
    subprocess.run(["sips", "-s", "format", "png", f"{HIER}/symbol/Blatt.icns", "--out", png], check=True, capture_output=True)
    subprocess.run(["sips", "-s", "format", "jpeg", "-z", "600", "900", png, "--out", jpg], check=True, capture_output=True)
    vorher = md5(jpg)
    a = Blatt()
    a.auf(jpg)
    feld(a, "auf dem Bild", x=200, y=200)
    i = warte_stand(jpg)
    a.absturz()
    b = Blatt()
    s = b.auf(jpg)
    pruefe("Geöffnetes Bild überlebt", i and texte(s) == ["auf dem Bild"] and md5(jpg) == vorher, s["kaesten"])
    b("menue s cmd")
    b("knopf Ins Bild sichern")
    s = b("stand")
    pruefe("Nach „Ins Bild sichern“ liegt nichts da", md5(jpg) != vorher and not os.path.exists(ort(jpg)), (s["dialog"], liegt(jpg)))
    b.absturz()
    c = Blatt()
    s = c.auf(jpg)
    pruefe("Eingebranntes kommt nicht doppelt", not s["kaesten"] and not s["geaendert"], s["kaesten"])
    c.fertig()


def aussen():
    p = pdf("aussen.pdf", formular=True)
    a = Blatt()
    a.auf(p)
    a("seitenmenue 0 weg")               # das Feld liegt danach auf der Seite, die in der Datei die zweite ist
    feld(a, "auf Seite zwei")
    a("seitenmenue 0 rechts")
    warte_stand(p, lambda i: hat("auf Seite zwei")(i) and i["blaetter"][0]["dreh"] == 90)
    a.absturz()
    open(p, "ab").write(b"% fremd\n")
    neu = md5(p)
    b = Blatt()
    s = b.auf(p)
    k = s["kaesten"]
    pruefe("Außen geändert: Seiten bleiben, Feld auf seiner Seite", s["seiten"] == [[0, 0], [1, 0], [2, 0], [3, 0]] and len(k) == 1 and k[0]["seite"] == 1, (s["seiten"], k))
    pruefe("Außen geändert: PDF unberührt", md5(p) == neu)
    pruefe("Außen geändert: Feld gegen die verworfene Drehung zurückgedreht", len(k) == 1 and k[0]["dreh"] == 0, k)
    b.fertig()

    q = pdf("kuerzer.pdf", formular=True)
    a = Blatt()
    a.auf(q)
    a("feld 0")
    a("tippe alt")
    a("taste esc")
    feld(a, "vorne")
    feld(a, "hinten", seite=3)
    warte_stand(q, hat("hinten"))
    a.absturz()
    pdf("kuerzer.pdf", seiten=2, formular=True, marke="neu")
    b = Blatt()
    s = b.auf(q)
    pruefe("Außen gekürzt: der ganze Stand bleibt als .alt liegen", os.path.exists(ort(q) + ".alt"))
    pruefe("Außen gekürzt: nur passende Felder, kein Formularwert", texte(s) == ["vorne"] and len(s["seiten"]) == 2 and s["formular"][0][2] == "", (s["kaesten"], s["formular"]))
    b.fertig()

    o = pdf("neugelesen.pdf")
    a = Blatt()
    a.auf(o)
    a("seitenmenue 0 rechts")
    warte_stand(o)
    a("widerruf")                        # die Datei liegt noch, gleich liest Blatt neu
    open(o, "ab").write(b"% fremd\n")
    time.sleep(2)
    s = a("stand")
    pruefe("Neu gelesen nach Widerruf: nichts Altes bleibt liegen", not s["geaendert"] and not os.path.exists(ort(o)), liegt(o))
    a.fertig()

    r = pdf("laufend.pdf")
    a = Blatt()
    a.auf(r)
    feld(a, "während")
    warte_stand(r, hat("während"))
    open(r, "ab").write(b"% fremd\n")
    time.sleep(1.0)
    feld(a, "danach", y=500)
    warte_stand(r, hat("danach"))
    a.absturz()
    b = Blatt()
    s = b.auf(r)
    pruefe("Während Ungesichertem außen geändert: Felder kommen dazu", texte(s) == ["danach", "während"] and s["meldung"] == MELDUNG, (s["kaesten"], s["meldung"]))
    b.fertig()


def kaputt():
    p = pdf("kaputt.pdf")
    os.makedirs(ABLAGE, mode=0o700, exist_ok=True)
    gut = True
    for inhalt in (b"", b"{", b"\x00\xff" * 100, json.dumps({"abdruck": "x", "inhalt": base64.b64encode(b"[1]").decode()}).encode(),
                   json.dumps({"abdruck": hashlib.sha256(open(p, "rb").read()).hexdigest(),
                               "inhalt": base64.b64encode(json.dumps({"blaetter": [{"id": 99, "dreh": 0}], "kaesten": [], "werte": {}}).encode()).decode()}).encode()):
        open(ort(p), "wb").write(inhalt)
        a = Blatt()
        s = a.auf(p)
        gut &= s["datei"].endswith("kaputt.pdf") and not s["geaendert"] and not os.path.exists(ort(p))
        a.fertig()
    pruefe("Kaputte oder leere Rettungsdatei: öffnet trotzdem, Datei weg", gut)
    pruefe("Unlesbares bleibt als .alt liegen", os.path.exists(ort(p) + ".alt"))


def kopien():
    p, z, x = pdf("original.pdf"), f"{ORDNER}/kopie.pdf", f"{ORDNER}/export.pdf"
    # Am Ziel liegt noch ein Stand von früher
    pdf("kopie.pdf")
    a = Blatt()
    a.auf(z)
    feld(a, "uralt")
    warte_stand(z)
    a.absturz()
    a = Blatt()
    a.auf(p)
    feld(a, "mit")
    warte_stand(p)
    a(f"export {x}")
    time.sleep(1.2)
    pruefe("Export lässt den Stand liegen", liegt(p) and not os.path.exists(ort(x)))
    s = a(f"kopie {z}")
    pruefe("Sichern unter / Kopie: nichts bleibt liegen", not s["geaendert"] and not os.path.exists(ort(p)) and not os.path.exists(ort(z)), (liegt(p), liegt(z)))
    a.absturz()
    a = Blatt()
    s = a.auf(z)
    pruefe("In der Kopie kommt nichts Altes zurück", texte(s) == ["mit"] and not s["geaendert"], s["kaesten"])
    s = a.auf(p)
    pruefe("Das Original bleibt ohne Felder", not s["kaesten"] and not s["geaendert"], s["kaesten"])
    a.fertig()


def passwort():
    p, zu = pdf("offen.pdf"), f"{ORDNER}/zu.pdf"
    swift = f'import PDFKit; let d = PDFDocument(url: URL(fileURLWithPath: "{p}"))!; precondition(d.write(to: URL(fileURLWithPath: "{zu}"), withOptions: [.userPasswordOption: "geheim", .ownerPasswordOption: "chef"]))'
    subprocess.run(["swift", "-e", swift], check=True, capture_output=True)
    a = Blatt()
    a(f"oeffne {zu}")
    a("passwort geheim")
    a("knopf Öffnen")
    s = a("stand")
    feld(a, "streng geheim")
    time.sleep(1.8)
    s = a("stand")
    pruefe("Passwortdatei schreibt nichts", s["datei"].endswith("zu.pdf") and s["geaendert"] and not os.path.exists(ort(zu)), (s["datei"], s.get("kaesten")))
    a.fertig()


def oeffnen():
    """Sechs Starts zugleich: Kommt die Fensterbreite spät, blieb die Seite früher klein bei Zoom 1 stehen."""
    def zoom(n):
        a = Blatt()
        a.auf(pdf(f"oeffnen{n}.pdf"))
        z = a("stand")["zoom"]
        a.fertig()
        return z
    with ThreadPoolExecutor(6) as viele:
        zooms = list(viele.map(zoom, range(24)))
    pruefe("24 Starts unter Last, jede Seite in Lesegröße", all(z > 1.3 for z in zooms), zooms)


def tempo():
    p = f"{ORDNER}/tempo.pdf"
    if "BLATT_BUCH" not in os.environ:
        return sag("--    tempo übersprungen: BLATT_BUCH=buch.pdf setzen (ab 35 Seiten, z. B. Think Python 2)")
    shutil.copyfile(os.environ["BLATT_BUCH"], p)
    a = Blatt()
    a.auf(p)
    feld(a, "Vorlage", x=100, y=100, seite=20)
    i = warte_stand(p)
    a.absturz()
    k = i["kaesten"][0]
    viele = []
    for n in range(300):
        neu = copy.deepcopy(k)
        neu.update(id=str(uuid.uuid4()).upper(), seite=20 + n // 20)
        dx, dy = 90 * (n % 4), -25 * (n % 20 // 4)
        (x, y), maass = neu["rahmen"]
        neu["rahmen"] = [[x + dx, y + dy], maass]
        viele.append(neu)
    i["kaesten"] = viele
    merk = json.load(open(ort(p)))
    merk["inhalt"] = base64.b64encode(json.dumps(i).encode()).decode()
    json.dump(merk, open(ort(p), "w"))
    a = Blatt()
    s = a.auf(p)
    pruefe("300 Felder wieder da", len(s["kaesten"]) == 300, len(s["kaesten"]))
    a("seite 20")
    a("box 0 mitte 0 0 2")
    s = a("tempo 200")
    tippen = s["antwort"]
    a("taste esc")
    a("taste esc")
    s = a("tempo 60")
    blaettern = s["antwort"]
    i = warte_stand(p, hat("a" * 200))
    sag(f"      mit 300 Feldern: {tippen[0]:.2f} ms je Zeichen, {blaettern[0]:.2f} ms je Seitensprung, Stand {os.path.getsize(ort(p)) / 1e3:.0f} kB")
    pruefe("Tippen und Blättern mit 300 Feldern flott, Getipptes liegt da", tippen[0] < 33 and blaettern[0] < 100 and i, (tippen, blaettern, bool(i)))
    a("menue s cmd")
    a.fertig()


ALLE = [grundfall, seiten, formular, beim_tippen, sichern, aufraeumen, zweimal_und_zwei_tabs, bild, aussen, kaputt, kopien, passwort]


def laufe(f):
    lokal.aus = io.StringIO()
    try:
        f()
    except Exception as e:
        pruefe(f"{f.__name__} läuft durch", False, repr(e))
    return lokal.aus.getvalue()


wahl = sys.argv[2:]
try:
    with ThreadPoolExecutor(4) as pool:
        for aus in pool.map(laufe, [f for f in ALLE if not wahl or f.__name__ in wahl]):
            print(aus, end="", flush=True)
    if not wahl or "oeffnen" in wahl:
        print(laufe(oeffnen), end="")
    if not wahl or "tempo" in wahl:          # allein, sonst misst man die anderen mit
        print(laufe(tempo), end="")
finally:
    for p in laufende:
        if p.poll() is None:
            p.kill()                        # nur selbst gestartete Prozesse
    # Eigene Stände nicht liegen lassen
    for d in os.listdir(ORDNER):
        for rest in (ort(f"{ORDNER}/{d}"), ort(f"{ORDNER}/{d}") + ".alt"):
            if os.path.exists(rest):
                os.remove(rest)
print(f"{len(fehler)} Fehler" if fehler else "alles in Ordnung", f"(Ordner {ORDNER})")
sys.exit(bool(fehler))
