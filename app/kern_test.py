#!/usr/bin/env python3
"""Prüft Marken, Notizen und Passwörter des Kerns. Aufruf: python3 kern_test.py [blatt-kern]

Braucht pdftoppm und swiftc (PDFKit verschlüsselt die Testdatei und rendert gegen)."""

import json, os, re, shutil, subprocess, sys, tempfile

HIER = os.path.dirname(os.path.abspath(__file__))
KERN = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else f"{HIER}/kern/target/release/blatt-kern")
PDFTOPPM = shutil.which("pdftoppm") or "/opt/homebrew/bin/pdftoppm"
T = tempfile.mkdtemp(prefix="kern-test-")
PW = "geheim 123"  # ASCII: PDFKit silently writes no protection otherwise

SWIFT = r"""
import PDFKit
let a = CommandLine.arguments
let d = PDFDocument(url: URL(fileURLWithPath: a[2]))!
if a[1] == "lock" {
    let pw = readLine()!
    precondition(d.write(to: URL(fileURLWithPath: a[3]), withOptions: [.userPasswordOption: pw, .ownerPasswordOption: pw + "x"]))
} else {
    // PDFKit rendering of page 1 as PPM, one pixel per point.
    let p = d.page(at: 0)!
    var s = p.bounds(for: .cropBox).size
    if p.rotation % 180 != 0 { s = CGSize(width: s.height, height: s.width) }
    let w = Int(s.width), h = Int(s.height)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    p.draw(with: .cropBox, to: c)
    let px = c.data!.assumingMemoryBound(to: UInt8.self)
    var out = Data("P6\n\(w) \(h)\n255\n".utf8)
    for i in 0..<(w * h) { out.append(contentsOf: [px[i * 4], px[i * 4 + 1], px[i * 4 + 2]]) }
    try! out.write(to: URL(fileURLWithPath: a[3]))
}
"""


def swift(*args, stdin=""):
    subprocess.run([f"{T}/kit", *args], input=stdin, text=True, check=True)


def pdf(path, objects):
    """objects[i] is object i+1; object 1 is the catalog."""
    out, at = bytearray(b"%PDF-1.7\n"), []
    for i, o in enumerate(objects):
        at.append(len(out))
        out += f"{i + 1} 0 obj\n{o}\nendobj\n".encode("latin-1")
    x = len(out)
    out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode()
    out += "".join(f"{a:010} 00000 n \n" for a in at).encode()
    out += f"trailer\n<</Size {len(objects) + 1}/Root 1 0 R>>\nstartxref\n{x}\n%%EOF\n".encode()
    open(path, "wb").write(out)


def stream(s):
    return f"<</Length {len(s)}>>\nstream\n{s}\nendstream"


def kern(*args, pw=None, code=None):
    a = [KERN] + (["--pw"] if pw is not None else []) + list(args)
    r = subprocess.run(a, input=None if pw is None else pw + "\n", capture_output=True, text=True, timeout=20)
    v = json.loads(r.stdout)
    if code:
        assert (v["ok"], v["code"], r.returncode) == (False, code, 1), (args, v)
    else:
        assert v["ok"] and r.returncode == 0, (args, v)
    assert PW not in r.stdout + r.stderr and "falsch-77" not in r.stdout + r.stderr
    return v


def job(name, **j):
    p = f"{T}/{name}.json"
    json.dump(j, open(p, "w"))
    return p


def ppm(path):
    data = open(path, "rb").read()
    _, size, _, px = data.split(b"\n", 3)
    w, h = map(int, size.split())
    return w, h, lambda x, y: tuple(px[(y * w + x) * 3:(y * w + x) * 3 + 3])


def poppler(path):
    subprocess.run([PDFTOPPM, "-r", "72", "-cropbox", "-f", "1", "-l", "1", "-singlefile", path, f"{T}/r"],
                   check=True, capture_output=True)
    return ppm(f"{T}/r.ppm")


def kit(path):
    swift("render", path, f"{T}/k.ppm")
    return ppm(f"{T}/k.ppm")


def count(img, box, test):
    _, _, at = img
    l, t, r, b = box
    return sum(test(*at(x, y)) for x in range(l, r) for y in range(t, b))


yellow = lambda r, g, b: r > 220 and g > 180 and b < 80
black = lambda r, g, b: max(r, g, b) < 70
red = lambda r, g, b: r > 180 and g < 90 and b < 90
blue = lambda r, g, b: b > 180 and r < 90 and g < 90
ink = lambda r, g, b: min(r, g, b) < 200

# Page 1: CropBox shifted and /Rotate 90, so the page shows 440 x 300 with px = y - 80, py = x - 50.
# The boxes below are meant as seen on screen: (left, top, right, bottom).
HIGH, UNDER, STRIKE, NOTE = (40, 60, 200, 90), (40, 120, 200, 150), (40, 180, 200, 210), (300, 60, 320, 80)


def user(box):
    l, t, r, b = box
    return [t + 50, l + 80, b + 50, r + 80]


def quad(box):  # top left, top right, bottom left, bottom right as seen
    l, t, r, b = box
    return [t + 50, l + 80, t + 50, r + 80, b + 50, l + 80, b + 50, r + 80]


def mark(nm, kind, box, color, text="", page=0):
    p = {"nm": nm, "page": page, "rect": user(box), "kind": kind, "color": color, "text": text,
         "source": json.dumps({"v": 1, "nm": nm})}
    if kind != "note":
        p["quads"] = [quad(box)]
    return p


def base(path):
    """A page with a black bar in two of the lines (standing for text), a real word for the index,
    foreign marks and broken ones. Returns the numbers of the annotation objects."""
    content = "0 g " + " ".join(f"{t + 62} {l + 90} 6 100 re f" for l, t, r, b in (HIGH, UNDER))
    content += " BT /F 14 Tf 0 1 -1 0 290 120 Tm (Lesbar) Tj ET"
    foreign = [
        "/Subtype/Highlight/NM(fremd)/Rect[260 300 290 400]/QuadPoints[260 300 260 400 290 300 290 400]"
        "/C[0 1 0]/Contents(Von anderswo)/T(Wer)/F 4",
        "/Subtype/Squiggly/Rect[300 300 320 400]/QuadPoints[300 300 300 400 320 300 320 400]/C[0.5]",
        "/Subtype/Text/Rect[330 480 350 500]/Contents(Fremde Notiz)",
        "/Subtype/Highlight/F 2/Rect[0 0 9 9]/QuadPoints[0 0 1 0 0 1 1 1]",  # hidden
    ]
    broken = [
        "/Subtype/Highlight/Rect[0 0 9 9]/QuadPoints[1 2 3 4 5 6 7]",  # wrong length
        "/Subtype/Highlight/Rect[0 0 9 9]",                            # no QuadPoints
        "/Subtype/Highlight/QuadPoints[0 0 1 0 0 1 1 1]",              # no Rect
        "/Subtype/Underline/Rect[0 0]/QuadPoints[0 0 1 0 0 1 1 1]",
        "/Subtype/StrikeOut/Rect[0 0 9 9]/QuadPoints[0 0 1 0 0 1 1 (x)]",
        "/Subtype/Highlight/Rect[0 0 9 nan]/QuadPoints[0 0 1 0 0 1 1 nan]",
        "/Subtype/Text/Rect/kaputt",
        "/Rect[0 0 9 9]",                                              # no Subtype
        "/Subtype 7/Rect[0 0 9 9]",
    ]
    annots = [f"<</Type/Annot{a}>>" for a in foreign + broken]
    numbers = range(7, 7 + len(annots))
    refs = " ".join(f"{n} 0 R" for n in numbers)
    pdf(path, [
        "<</Type/Catalog/Pages 2 0 R>>",
        "<</Type/Pages/Kids[3 0 R 6 0 R]/Count 2>>",
        "<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 600]/CropBox[50 80 350 520]/Rotate 90"
        f"/Resources<</Font<</F 5 0 R>>>>/Contents 4 0 R/Annots[{refs} 999 0 R 42 null]>>",
        stream(content),
        "<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>",
        "<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 600]>>",
        *annots,
    ])
    return numbers


def look(img, what):
    l, t, r, b = HIGH
    area = (r - l) * (b - t)
    assert count(img, HIGH, yellow) > area * 0.6, (what, "Marker fehlt", count(img, HIGH, yellow))
    assert count(img, HIGH, black) >= 500, (what, "Text unter dem Marker ist weg", count(img, HIGH, black))
    assert count(img, (l, t - 12, r, t - 2), ink) == 0, (what, "Marker liegt daneben")
    # Underline near the bottom of its quad, strike in the middle.
    l, t, r, b = UNDER
    assert count(img, (l, b - 6, r, b), red) > (r - l), (what, "Unterstreichung fehlt")
    assert count(img, (l, t, r, b - 8), red) == 0, (what, "Unterstreichung liegt falsch")
    l, t, r, b = STRIKE
    assert count(img, (l, b - 16, r, b - 9), blue) > (r - l), (what, "Durchstreichung fehlt")
    assert count(img, (l, b - 7, r, b), blue) + count(img, (l, t, r, t + 10), blue) == 0, (what, "Strich liegt falsch")


def upright_note(img, what):
    assert count(img, NOTE, yellow) > 100 and count(img, NOTE, ink) > 40, (what, "Notizzeichen fehlt", count(img, NOTE, yellow))
    # The folded corner is top right, so that corner is empty and the others are not.
    l, t, r, b = NOTE
    corners = [count(img, (x, y, x + 4, y + 4), ink) for x, y in ((l, t), (r - 4, t), (l, b - 4), (r - 4, b - 4))]
    assert corners[1] < min(corners[0], corners[2], corners[3]), (what, "Notizzeichen gedreht", corners)


def main():
    open(f"{T}/kit.swift", "w").write(SWIFT)
    subprocess.run(["swiftc", "-o", f"{T}/kit", f"{T}/kit.swift"], check=True, capture_output=True)
    src = f"{T}/a.pdf"
    numbers = base(src)
    original = open(src, "rb").read()

    before = kern("open", src)
    assert before["annots"] == []
    assert [(m["kind"], m["text"]) for m in before["marks"]] == \
        [("highlight", "Von anderswo"), ("underline", ""), ("note", "Fremde Notiz")], before["marks"]
    assert before["marks"][0]["color"] == [0, 1, 0] and len(before["marks"][0]["quads"][0]) == 8
    assert before["marks"][1]["color"] == [0.5, 0.5, 0.5] and before["marks"][2]["color"] is None
    print("ok  fremde Marken, kaputte übersprungen")

    # 1: write all four kinds.
    note = "Grüße (1) \\ 🙂\nzweite Zeile"
    put = [mark("blatt-h", "highlight", HIGH, [1, 0.85, 0]), mark("blatt-u", "underline", UNDER, [1, 0, 0]),
           mark("blatt-s", "strike", STRIKE, [0, 0, 1]), mark("blatt-n", "note", NOTE, [1, 0.85, 0], note)]
    kern("save", src, job("eins", put=put))
    now = open(src, "rb").read()
    assert now.startswith(original)
    added = now[len(original):]
    for word in (b"/Highlight", b"/Underline", b"/StrikeOut", b"/Text", b"/QuadPoints", b"/C[", b"/Contents",
                 b"/AP", b"/Multiply", b"/Resources", b"/Comment", b"/BlattSource"):
        assert word in added or word.replace(b"[", b" [") in added, word
    assert b"/T(" not in added and b"/T " not in added
    got = kern("open", src)
    assert {a["nm"]: a["source"] for a in got["annots"]} == {p["nm"]: p["source"] for p in put}
    assert got["marks"] == before["marks"]
    # The foreign objects are not written again.
    assert not any(f"\n{n} 0 obj".encode() in added for n in numbers)
    print("ok  highlight, underline, strike, note geschrieben; Original ist Präfix; fremde unberührt")

    # 3: where they are on the rotated, cropped page.
    for name, render in (("poppler", poppler), ("PDFKit", kit)):
        img = render(src)
        assert img[:2] == (440, 300), img[:2]
        look(img, name)
        print(f"ok  Lage und Lesbarkeit ({name})")

    # 2: change and remove, a stamp as before.
    ap = f"{T}/ap.pdf"
    pdf(ap, ["<</Type/Catalog/Pages 2 0 R>>", "<</Type/Pages/Kids[3 0 R]/Count 1>>",
             "<</Type/Page/Parent 2 0 R/MediaBox[0 0 60 20]/Contents 4 0 R>>", stream("0 g 0 0 60 20 re f")])
    where = (300, 200, 360, 220)
    stamp = {"nm": "blatt-t", "page": 0, "rect": user(where), "ap": ap,
             "source": json.dumps({"v": 1, "kasten": {"text": "Stempel"}})}
    changed = mark("blatt-n", "note", NOTE, [1, 0.85, 0], "neuer Text")
    kern("save", src, job("zwei", put=[changed, stamp], remove=["blatt-u"]))
    got = kern("open", src)
    assert sorted(a["nm"] for a in got["annots"]) == ["blatt-h", "blatt-n", "blatt-s", "blatt-t"]
    assert got["marks"] == before["marks"]
    tail = open(src, "rb").read()[len(now):]
    assert b"(neuer Text)" in tail and b"(Stempel)" in tail and b"/Stamp" in tail
    assert count(poppler(src), where, black) > 1000
    assert count(poppler(src), UNDER, red) == 0
    print("ok  ändern, entfernen, Stamp wie bisher")

    # A note on the rotated page is upright in PDFKit by its /Matrix. poppler is left out here: it treats
    # every Text annotation as NoRotate (as the PDF spec says) and so shows this one sideways.
    upright_note(kit(src), "PDFKit")
    print("ok  Notiz auf gedrehter Seite aufrecht (PDFKit)")

    # Bad jobs leave the file alone.
    keep = open(src, "rb").read()
    for bad in ({**put[0], "quads": []}, {**put[0], "color": [2, 0, 0]}, {**put[0], "kind": "wavy"},
                {k: v for k, v in stamp.items() if k != "ap"}):
        kern("save", src, job("schlecht", put=[bad]), code="other")
    assert open(src, "rb").read() == keep

    # 5: export burns everything in.
    kern("save", src, job("drei", put=[put[1]]))
    out = f"{T}/fest.pdf"
    kern("export", src, job("leer"), out)
    got = kern("open", out)
    assert got["annots"] == [] and got["marks"] == []
    data = open(out, "rb").read()
    assert b"/QuadPoints" not in data and not re.search(rb"/Type ?/Annot\b", data) and b"Fremde Notiz" not in data
    for name, render in (("poppler", poppler), ("PDFKit", kit)):
        img = render(out)
        look(img, "export " + name)
        upright_note(img, "export " + name)
    print("ok  export brennt ein, keine Annotation übrig")

    # 6: password.
    locked = f"{T}/zu.pdf"
    swift("lock", src, locked, stdin=PW + "\n")
    for call in (["open", locked], ["index", locked], ["save", locked, job("leer")],
                 ["export", locked, job("leer"), f"{T}/x.pdf"]):
        kern(*call, code="password")
        kern(*call, pw="falsch-77", code="password_wrong")
    got = kern("open", locked, pw=PW)
    assert got["encrypted"] and not got["incremental_ok"]
    assert "Lesbar" in kern("index", locked, pw=PW)["index"]["pages"][0]["text"]
    add = job("vier", put=[mark("blatt-p", "note", (380, 60, 400, 80), [1, 0, 0], "im Tresor")])
    kern("save", locked, add, pw=PW, code="no_incremental")
    copy, flat = f"{T}/kopie.pdf", f"{T}/zu-fest.pdf"
    kern("save", locked, add, "--out", copy, pw=PW)
    kern("export", locked, add, flat, pw=PW)
    for path in (copy, flat):
        kern("open", path, code="password")
        kern("open", path, pw=PW)
    assert "blatt-p" in [a["nm"] for a in kern("open", copy, pw=PW)["annots"]]
    assert kern("open", flat, pw=PW)["annots"] == []
    assert "Lesbar" in kern("index", flat, pw=PW)["index"]["pages"][0]["text"]
    # Blatt's own protected copy may be saved in place, and stays protected.
    kern("save", copy, job("weg", remove=["blatt-p"]), pw=PW)
    kern("open", copy, code="password")
    assert "blatt-p" not in [a["nm"] for a in kern("open", copy, pw=PW)["annots"]]
    assert not [f for f in os.listdir(T) if f.startswith(".blatt-")]
    # In memory only: the same index from stdin.
    with open(src, "rb") as f:
        assert json.loads(subprocess.run([KERN, "index", "-"], stdin=f, capture_output=True).stdout) == kern("index", src)
    print("ok  Passwort")


try:
    main()
    print("alles grün")
finally:
    shutil.rmtree(T)
