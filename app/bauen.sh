#!/bin/zsh
# Baut den Rust-Kern und "Blatt.app" in diesen Ordner, mit ZIEL=ordner dorthin. Nur Command Line Tools, kein Xcode.
# SDK 26.5: ab SDK 27 ist @State ein Makro, dessen Plugin den Command Line Tools fehlt.
set -e
ZIEL=${ZIEL:-${0:a:h}}
ZIEL=${ZIEL:a}
cd "${0:a:h}"
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
SDK=$DEVELOPER_DIR/SDKs/MacOSX26.5.sdk
APP="$ZIEL/Blatt.app"
A="$APP/Contents"
[[ -f kern/Cargo.toml ]] && (cd kern && PATH="$HOME/.cargo/bin:$PATH" cargo build --release)
NEU=$(mktemp -d)
trap 'rm -rf "$NEU"' EXIT
swiftc -O -wmo -num-threads 8 -swift-version 5 -default-isolation MainActor -sdk "$SDK" -target arm64-apple-macos26.0 \
  quelle/*.swift quelle/notch/*.swift quelle/Satzmodul/*.swift -o "$NEU/blatt"
mkdir -p "$A/MacOS"
mv -f "$NEU/blatt" "$A/MacOS/blatt"      # ersetzen statt überschreiben: eine laufende App bleibt heil
if [[ -x kern/target/release/blatt-kern ]]; then
  cp kern/target/release/blatt-kern "$NEU/blatt-kern"
  mv -f "$NEU/blatt-kern" "$A/MacOS/blatt-kern"
  codesign -s - -f "$A/MacOS/blatt-kern" 2>/dev/null
else
  echo "Ohne Kern gebaut: Öffnen geht so nicht." >&2
fi
mkdir -p "$A/Resources"
PATH="$HOME/.cargo/bin:$PATH" python3 lizenzen.py "$A/Resources/THIRD_PARTY_LICENSES.txt"   # AGPL, FreeType und IJG verlangen, dass die Texte mitreisen
mkdir -p "$A/Resources/Schriften" && cp -f schriften/*.ttf "$A/Resources/Schriften/"
SYMBOL=
if [[ -e symbol/Blatt.icns ]]; then
  mkdir -p "$A/Resources"
  cp -f symbol/Blatt.icns "$A/Resources/"
  SYMBOL='<key>CFBundleIconFile</key><string>Blatt</string>'
fi
# Ohne die Ordner bietet macOS die Sprachen nicht an.
mkdir -p "$A/Resources/de.lproj" "$A/Resources/en.lproj"
echo '"Image" = "Bild";' > "$A/Resources/de.lproj/InfoPlist.strings"
cat > "$A/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.blatt.app</string>
<key>CFBundleName</key><string>Blatt</string>
$SYMBOL
<key>CFBundleExecutable</key><string>blatt</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.5.1</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>de</string><string>en</string></array>
<key>ATSApplicationFontsPath</key><string>Schriften</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
  <key>CFBundleTypeName</key><string>PDF</string>
  <key>CFBundleTypeRole</key><string>Editor</string>
  <key>LSHandlerRank</key><string>Alternate</string>
  <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string></array>
</dict><dict>
  <key>CFBundleTypeName</key><string>Image</string>
  <key>CFBundleTypeRole</key><string>Editor</string>
  <key>LSHandlerRank</key><string>Alternate</string>
  <key>LSItemContentTypes</key><array><string>public.png</string><string>public.jpeg</string><string>public.heic</string><string>public.heif</string><string>public.tiff</string><string>com.compuserve.gif</string><string>org.webmproject.webp</string><string>com.microsoft.bmp</string></array>
</dict></array>
</dict></plist>
P
codesign -s - -f "$APP" 2>/dev/null
# Die Arbeitskopie nicht beim System anmelden, sonst öffnet ein Doppelklick sie statt /Applications/Blatt.app.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" 2>/dev/null || true
echo "gebaut: $APP"
if [[ $1 == installieren ]]; then
  pgrep -x blatt >/dev/null && { echo "Blatt läuft noch, bitte zuerst beenden"; exit 1; }
  rm -rf /Applications/Blatt.app; ditto "$APP" /Applications/Blatt.app; echo "liegt in /Applications"
fi
