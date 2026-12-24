"""Schreibt die Lizenztexte aller gelinkten Rust-Pakete und der C-Bibliotheken in MuPDF in eine Datei: python3 lizenzen.py <ziel.txt>
Pakete ohne eigene Lizenzdatei: Angabe aus Cargo.toml, Text dazu aus einem anderen Paket mit derselben Lizenz."""
import collections, json, os, subprocess, sys

KERN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "kern")
ZIEL = "aarch64-apple-darwin"
def cargo(*a): return subprocess.run(["cargo", *a, "--offline", "--manifest-path", f"{KERN}/Cargo.toml"], check=True, capture_output=True, text=True).stdout

pakete = {(p["name"], p["version"]): p for p in json.loads(cargo("metadata", "--format-version", "1", "--filter-platform", ZIEL))["packages"]}
gelinkt = sorted({tuple(z.split()[:2]) for z in cargo("tree", "--target", ZIEL, "-e", "normal", "--prefix", "none", "-f", "{p}").splitlines() if z.strip()})
texte, ohne = collections.defaultdict(list), []
for name, v in gelinkt:
    p = pakete[(name, v[1:])]
    if p["source"] is None: continue   # blatt-kern selbst
    d = os.path.dirname(p["manifest_path"])
    dateien = sorted(f for f in os.listdir(d) if f.upper().startswith(("LICEN", "COPYING", "NOTICE", "UNLICENSE", "COPYRIGHT")) and os.path.isfile(f"{d}/{f}"))
    lizenz = p["license"] or (f"siehe {p['license_file']}" if p["license_file"] else None)
    if not lizenz and not dateien: sys.exit(f"{name} {v}: keine Lizenzangabe")
    zeile = f"{name} {v[1:]} ({lizenz or 'see text'}) {p['repository'] or ''}".rstrip()
    if not dateien: ohne.append(zeile + (f", {', '.join(p['authors'])}" if p["authors"] else ""))
    for f in dateien: texte[open(f"{d}/{f}", encoding="utf-8", errors="replace").read().strip()].append(zeile)

apache = next(t for t in texte if "Apache License" in t[:300] and "END OF TERMS" in t)
mit = "\n".join(["Permission is hereby granted, free of charge" + next(t for t in texte if "Permission is hereby granted, free of charge" in t and "MIT" in t[:40]).split("Permission is hereby granted, free of charge", 1)[1]])
with open(sys.argv[1], "w", encoding="utf-8") as o:
    o.write("Rust crates linked into blatt-kern, with their licence texts.\n\n")
    for t, z in sorted(texte.items(), key=lambda x: -len(x[1])): o.write("=" * 78 + "\n" + "\n".join(sorted(set(z))) + "\n" + "-" * 78 + "\n" + t + "\n\n")
    o.write("=" * 78 + "\nCrates that ship no licence file; licence as declared by their authors:\n\n" + "\n".join(ohne) + "\n\n" + "-" * 78 + "\nApache-2.0\n\n" + apache + "\n\n" + "-" * 78 + "\nMIT\n\n" + mit + "\n")
    # MuPDF bringt C-Bibliotheken als Quelltext mit. Gebaut werden ohne weitere Features genau diese.
    c = next(os.path.dirname(p["manifest_path"]) for (n, _), p in pakete.items() if n == "mupdf-sys") + "/mupdf/thirdparty"
    o.write("\n" + "=" * 78 + "\nC libraries that MuPDF compiles in.\n\n"
            "Portions of this software are copyright The FreeType Project (www.freetype.org). All rights reserved.\n"
            "This software is based in part on the work of the Independent JPEG Group.\n"
            "The base 14 fonts are by URW++ and ship with MuPDF.\n")
    o.write("\n" + "-" * 78 + "\nMuPDF, and with it Blatt\n\n" + open(f"{c}/../COPYING", encoding="utf-8").read().strip("\n") + "\n")
    for name, datei in (("freetype", "LICENSE.TXT"), ("jbig2dec", "LICENSE"), ("lcms2", "LICENSE"), ("openjpeg", "LICENSE"), ("zlib", "LICENSE")):
        o.write("\n" + "-" * 78 + f"\n{name}\n\n" + open(f"{c}/{name}/{datei}", encoding="utf-8", errors="replace").read().strip() + "\n")
    o.write("\n" + "=" * 78 + "\nFira Sans, the typeface of the interface\n\n" + open(f"{KERN}/../schriften/FiraSans-OFL.txt", encoding="utf-8").read().strip() + "\n")
print(len(gelinkt) - 1, "Pakete,", len(ohne), "ohne eigene Lizenzdatei")
print("\n".join(ohne))
