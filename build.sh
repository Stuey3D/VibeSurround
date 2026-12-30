#!/bin/bash
# Builds VibeSurround into build/: the card, its installer, the app with Settings inside, and the app's installer. Installs nothing.
# Usage: build.sh [prebuilt SteerSurround.driver]   (without one the card is built from source; needs the network)
# OPENJOC_LIB=<libopenjoc_capi.a>: a decoder already built with tools/receiver/openjoc-build.sh; without it that script runs too (needs Rust)
set -euo pipefail
cd "$(dirname "$0")"; HERE=$PWD; read -r VER BUILD < VERSION; CARDVER=3.0
O=$HERE/build/$VER; [ ! -e "$O" ] || { echo "$O is already there: move it away first"; exit 1; }; mkdir -p "$O/tmp"; T=$O/tmp
ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/{print $2;exit}'); [ -n "$ID" ] || { echo "no Developer ID to sign with"; exit 1; }
INST=$(security find-identity -v | awk '/Developer ID Installer/{print $2;exit}'); [ -n "$INST" ] || { echo "no Developer ID Installer to sign the installers with"; exit 1; }
plist() { pkgbuild --analyze --root "$1" "$2" >/dev/null; python3 -I - "$2" <<'P'
import plistlib,sys
p=plistlib.load(open(sys.argv[1],'rb'))
for b in p: b.update(BundleIsRelocatable=False,BundleIsVersionChecked=False,BundleHasStrictIdentifier=False,BundleOverwriteAction='upgrade')
plistlib.dump(p,open(sys.argv[1],'wb'))
P
}
# the card and its installer
if [ $# -ge 1 ]; then ditto "$1" "$O/SteerSurround.driver"; else tools/vibesurround/card/build.sh "$T/card"; ditto "$T/card/SteerSurround.driver" "$O/SteerSurround.driver"; fi
# Apple wants its timestamp. Signed ONCE: signing again changes the file, and every update would then look like a new card and want a restart
SIG=$(codesign -dvv "$O/SteerSurround.driver" 2>&1 || true); [[ "$SIG" == *Timestamp=* ]] || codesign -f --options runtime --timestamp -s "$ID" "$O/SteerSurround.driver" 2>/dev/null
codesign --verify --strict "$O/SteerSurround.driver"
H=Library/Audio/Plug-Ins/HAL; mkdir -p "$T/croot/$H" "$T/cscr"; ditto "$O/SteerSurround.driver" "$T/croot/$H/SteerSurround.driver"
{ printf '#!/bin/sh\nD=/%s/SteerSurround.driver\n' "$H"; cat tools/vibesurround/card/restart-rule.sh; echo 'chown -R root:wheel "$D"; chmod -R u+rwX,go+rX,go-w "$D"'; echo 'finish; exit 0'; } > "$T/cscr/postinstall"; chmod +x "$T/cscr/postinstall"; sh -n "$T/cscr/postinstall"
plist "$T/croot" "$T/c.plist"; pkgbuild --quiet --root "$T/croot" --scripts "$T/cscr" --component-plist "$T/c.plist" --identifier net.vibesdr.steersurround.pkg --version $CARDVER --install-location / --timestamp --sign "$INST" "$O/card.pkg"
# the Dolby Atmos decoder
if [ -n "${OPENJOC_LIB:-}" ]; then J=$OPENJOC_LIB; else tools/receiver/openjoc-build.sh "$T/openjoc"; J=$T/openjoc/libopenjoc_capi.a; fi; [ -f "$J" ]
# the two programs
( cd tools/steer; swiftc -O -wmo -suppress-warnings -parse-as-library -import-objc-header ../receiver/bridge.h Core.swift Solid.swift Upmix.swift ../receiver/Receiver.swift ../vibesurround/RoomPic.swift ../vibesurround/RoomWindow.swift ../vibesurround/Uninstall.swift ../vibesurround/Extras.swift ../vibesurround/App.swift "$J" -o "$T/VS" ) & a=$!
( cd tools/steer; swiftc -O -wmo -suppress-warnings Steer.swift Core.swift Solid.swift Upmix.swift Live.swift ../vibesurround/RoomPic.swift -parse-as-library -o "$T/Steer" ) & b=$!
clang -O2 -Wall -Werror -arch arm64 -mmacosx-version-min=13.0 tools/vibesurround/remover.c -framework CoreFoundation -o "$T/remover"
wait $a; wait $b
# the app, with Settings inside. ONE card installer, in the app: Settings uses that one (a second copy once went stale)
A=$O/VibeSurround.app; S="$A/Contents/Resources/VibeSurround Settings.app"; mkdir -p "$A/Contents/MacOS" "$S/Contents/MacOS" "$S/Contents/Resources"
cp "$T/VS" "$A/Contents/MacOS/VibeSurround"; cp "$T/remover" "$A/Contents/MacOS/VibeSurround Remover"; codesign -f --options runtime --timestamp -i net.vibesdr.vibesurround.remover -s "$ID" "$A/Contents/MacOS/VibeSurround Remover" 2>/dev/null; cp "$T/Steer" "$S/Contents/MacOS/VibeSurround Settings"
cp resources/app/*.vibesurround LICENSE licences/*.txt resources/app/SevenSpeakers.icns "$A/Contents/Resources/"; cp "$O/card.pkg" "$A/Contents/Resources/VibeSurround sound card.pkg"
cp resources/settings/*.bin resources/settings/Default.plist resources/app/SevenSpeakers.icns "$S/Contents/Resources/"
cp resources/app/Info.plist "$A/Contents/"; cp resources/settings/Info.plist "$S/Contents/"
for x in "$S" "$A"; do /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VER" -c "Set :CFBundleVersion $BUILD" "$x/Contents/Info.plist"
  codesign -f --options runtime --entitlements resources/VibeSurround.entitlements --timestamp -s "$ID" "$x" 2>/dev/null; done
codesign --verify --deep --strict "$A"
# the installer: the app, and the card if the Mac has not got this one
mkdir -p "$T/aroot/Applications" "$T/ascr"; ditto "$A" "$T/aroot/Applications/VibeSurround.app"
cp installer/quit-app.sh "$T/ascr/preinstall"; { cat installer/card.sh tools/vibesurround/card/restart-rule.sh; echo card; tail -n +2 installer/own-app.sh; } > "$T/ascr/postinstall"; ditto "$O/SteerSurround.driver" "$T/ascr/SteerSurround.driver"; chmod +x "$T/ascr/"*; sh -n "$T/ascr/preinstall"; sh -n "$T/ascr/postinstall"
plist "$T/aroot" "$T/a.plist"; pkgbuild --quiet --root "$T/aroot" --scripts "$T/ascr" --component-plist "$T/a.plist" --identifier net.vibesdr.vibesurround.app --version "$VER" --install-location / "$T/VibeSurround.pkg"
# its own title: without one, macOS's Installer shows the file's name, whatever that has become. Apple silicon and macOS 13 on, said before anything is installed
cat > "$T/dist.xml" <<X
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2"><title>VibeSurround</title><options customize="never" require-scripts="false" hostArchitectures="arm64"/><domains enable_localSystem="true" enable_anywhere="false" enable_currentUserHome="false"/>
<allowed-os-versions><os-version min="13.0"/></allowed-os-versions><choices-outline><line choice="all"/></choices-outline><choice id="all" title="VibeSurround"><pkg-ref id="net.vibesdr.vibesurround.app"/></choice>
<pkg-ref id="net.vibesdr.vibesurround.app" version="$VER">VibeSurround.pkg</pkg-ref><product id="net.vibesdr.vibesurround" version="$VER"/></installer-gui-script>
X
productbuild --quiet --distribution "$T/dist.xml" --package-path "$T" --timestamp --sign "$INST" "$O/VibeSurround $VER.pkg"
echo "built $VER ($BUILD) in $O"
