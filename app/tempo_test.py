#!/usr/bin/env python3
"""Misst, wie flüssig Blatt ist: ausgefallene Bilder, Arbeit des Hauptthreads je Durchlauf (ms), leere Seiten.

  ./tempo_test.py PDF [NAME ...]      auf dem Testbildschirm (60 Hz)
  BLATT_SCHIRM=haupt ./tempo_test.py  auf dem eingebauten Bildschirm (120 Hz), Fenster nicht verdecken
"""
import json, os, subprocess, sys, time
HIER = os.path.dirname(os.path.abspath(__file__))
PDF = os.path.abspath(sys.argv[1]); NUR = sys.argv[2:]
APP = os.environ.get("BLATT_APP", f"{HIER}/Blatt.app") + "/Contents/MacOS/blatt"
t0 = time.time()
p = subprocess.Popen([APP, "-AppleLanguages", "(de)"], env=dict(os.environ, BLATT_TEST="1"), stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
def tu(b):
    p.stdin.write(b + "\n")
    for z in p.stdout:
        if z.startswith("STAND "): return json.loads(z[6:])
    raise SystemExit(f"ABGESTÜRZT bei: {b} (Code {p.poll()})")
aus = {}
def messe(name, sek, befehl):
    if NUR and name not in NUR:      # nur den Zustand herstellen, ohne zu messen
        if not befehl.startswith(("rolle", "zoomfahrt")): tu(befehl); time.sleep(0.4)
        return
    tu(f"messe {sek} {befehl}")
    time.sleep(max(0, sek - 0.2))
    while (a := tu("gemessen")["antwort"]) == "läuft": time.sleep(0.1)
    aus[name] = a
    print(f"{name:14} {a['hz']:4.0f} Hz  verpasst {a['verpasst']:4d}/{a['takte'] + a['verpasst']:<4d} längste {a['laengste']:6.1f}  ms p50 {a['p50']:5.2f} p95 {a['p95']:5.2f} p99 {a['p99']:6.2f} max {a['max']:6.1f}  >8,3: {a['ueber8']:3d}  leer {a['leer']:4d}  da {a['da']:5.0f} fertig {a['scharf']:5.0f}", flush=True)
try:
    tu("stand"); print(f"Start bis erste Antwort: {(time.time() - t0 - 0.3) * 1000:.0f} ms")
    time.sleep(1.2)
    messe("oeffnen", 2.5, f"oeffne {PDF}"); time.sleep(0.8)
    n = len(tu("stand")["blaetter"])
    messe("ruhe", 1, "stand")
    messe("lesen", 2.5, "rolle 600")
    messe("schnell", 2.5, "rolle 4000")
    messe("rasend", 2.5, "rolle 15000")
    messe("sprung", 1.2, f"seite {n // 2}")
    messe("sprungweit", 1.2, "seite 0")
    messe("zoomrein", 2, "zoomfahrt 3")
    messe("lesennah", 2, "rolle 600")
    messe("zoomraus", 2, "zoomfahrt 1.2")
    messe("raster", 1.5, "raster an"); messe("rasterzu", 1.5, "raster aus")
    messe("notizen", 1.2, "notizen an"); messe("inhalt", 1.2, "notizen aus")
    messe("doppelt", 1.5, "doppelt an"); messe("einzeln", 1.5, "doppelt aus")
    messe("suchauf", 1.2, "suche "); messe("suche", 1.5, "suche the"); messe("suchzu", 1.2, "taste esc")
    messe("nacht", 1.8, "nacht 600 700"); messe("tag", 1.8, "nacht 600 700")
    messe("regal", 1.5, "regal an"); messe("zurueck", 1.5, "regal aus")
    if d := os.environ.get("NACH"): json.dump(aus, open(d, "w"))
finally:
    try: p.stdin.write("ende\n"); p.wait(timeout=4)
    except Exception: p.kill()
