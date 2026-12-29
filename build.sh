#!/bin/bash
# Builds VibeSurround into build/: the card, its installer, the app with Settings inside, and the app's installer. Installs nothing.
# Usage: build.sh [prebuilt SteerSurround.driver]   (without one the card is built from source; needs the network)
set -euo pipefail
cd "$(dirname "$0")"; HERE=$PWD; read -r VER BUILD < VERSION; CARDVER=2.1
O=$HERE/build/$VER; [ ! -e "$O" ] || { echo "$O is already there: move it away first"; exit 1; }; mkdir -p "$O/tmp"; T=$O/tmp
ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/{print $2;exit}'); [ -n "$ID" ] || { echo "no Developer ID to sign with"; exit 1; }
plist() { pkgbuild --analyze --root "$1" "$2" >/dev/null; python3 -I - "$2" <<'P'
import plistlib,sys
p=plistlib.load(open(sys.argv[1],'rb'))
for b in p: b.update(BundleIsRelocatable=False,BundleIsVersionChecked=False,BundleHasStrictIdentifier=False,BundleOverwriteAction='upgrade')
plistlib.dump(p,open(sys.argv[1],'wb'))
P
}
# the card and its installer
if [ $# -ge 1 ]; then ditto "$1" "$O/SteerSurround.driver"; else tools/vibesurround/card/build.sh "$T/card"; ditto "$T/card/SteerSurround.driver" "$O/SteerSurround.driver"; fi
codesign --verify --strict "$O/SteerSurround.driver"
H=Library/Audio/Plug-Ins/HAL; mkdir -p "$T/croot/$H" "$T/cscr"; ditto "$O/SteerSurround.driver" "$T/croot/$H/SteerSurround.driver"
{ printf '#!/bin/sh\nD=/%s/SteerSurround.driver\n' "$H"; cat tools/vibesurround/card/restart-rule.sh; echo 'chown -R root:wheel "$D"; chmod -R u+rwX,go+rX,go-w "$D"'; echo 'finish; exit 0'; } > "$T/cscr/postinstall"; chmod +x "$T/cscr/postinstall"; sh -n "$T/cscr/postinstall"
plist "$T/croot" "$T/c.plist"; pkgbuild --quiet --root "$T/croot" --scripts "$T/cscr" --component-plist "$T/c.plist" --identifier net.vibesdr.steersurround.pkg --version $CARDVER --install-location / "$O/card.pkg"
# the two programs
( cd tools/steer; swiftc -O -wmo -suppress-warnings -parse-as-library Core.swift Solid.swift Upmix.swift ../vibesurround/RoomPic.swift ../vibesurround/RoomWindow.swift ../vibesurround/App.swift -o "$T/VS" ) & a=$!
( cd tools/steer; swiftc -O -wmo -suppress-warnings Steer.swift Core.swift Solid.swift Upmix.swift Live.swift ../vibesurround/RoomPic.swift -parse-as-library -o "$T/Steer" ) & b=$!
wait $a; wait $b
# the app, with Settings inside. ONE card installer, in the app: Settings uses that one (a second copy once went stale)
A=$O/VibeSurround.app; S="$A/Contents/Resources/VibeSurround Settings.app"; mkdir -p "$A/Contents/MacOS" "$S/Contents/MacOS" "$S/Contents/Resources"
cp "$T/VS" "$A/Contents/MacOS/VibeSurround"; cp "$T/Steer" "$S/Contents/MacOS/VibeSurround Settings"
cp resources/app/*.vibesurround resources/app/SevenSpeakers.icns "$A/Contents/Resources/"; cp "$O/card.pkg" "$A/Contents/Resources/Install VibeSurround sound card.pkg"
cp resources/settings/*.bin resources/settings/Default.plist resources/app/SevenSpeakers.icns "$S/Contents/Resources/"
cp resources/app/Info.plist "$A/Contents/"; cp resources/settings/Info.plist "$S/Contents/"
for x in "$S" "$A"; do /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VER" -c "Set :CFBundleVersion $BUILD" "$x/Contents/Info.plist"
  codesign -f --options runtime --entitlements resources/VibeSurround.entitlements --timestamp=none -s "$ID" "$x" 2>/dev/null; done
codesign --verify --deep --strict "$A"
# the app's installer: the app only
mkdir -p "$T/aroot/Applications" "$T/ascr"; ditto "$A" "$T/aroot/Applications/VibeSurround.app"
cp installer/quit-app.sh "$T/ascr/preinstall"; cp installer/own-app.sh "$T/ascr/postinstall"; chmod +x "$T/ascr/"*; sh -n "$T/ascr/preinstall"; sh -n "$T/ascr/postinstall"
plist "$T/aroot" "$T/a.plist"; pkgbuild --quiet --root "$T/aroot" --scripts "$T/ascr" --component-plist "$T/a.plist" --identifier net.vibesdr.vibesurround.app --version "$VER" --install-location / "$O/Install VibeSurround $VER.pkg"
echo "built $VER ($BUILD) in $O"
