#!/bin/bash
# Builds SteerSurround.driver (the VibeSurround sound card, 3.0). Usage: build.sh <empty output folder>
# Fetches BlackHole at the exact commit ours is based on, puts our two source files in, builds and signs. Installs nothing.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1"; OUT=$(cd "$1" && pwd); SRC="$OUT/BlackHole-src"
BASE=fd80bb03a7e64de91f95698acff67168d28ab195
FACTORY=3968FFF9-FD3E-4436-9B2B-C956CC351257   # our own plug-in id: it must never change
git clone -q "${BLACKHOLE:-https://github.com/ExistentialAudio/BlackHole.git}" "$SRC"; git -C "$SRC" checkout -q $BASE
cp "$HERE/BlackHole.c" "$HERE/SteerShare.h" "$SRC/BlackHole/"
cd "$SRC"
xcodebuild -project BlackHole.xcodeproj -configuration Release -target BlackHole CONFIGURATION_BUILD_DIR="$OUT" PRODUCT_NAME="SteerSurround" PRODUCT_BUNDLE_IDENTIFIER=net.vibesdr.steersurround CODE_SIGNING_ALLOWED=NO 'GCC_PREPROCESSOR_DEFINITIONS=$GCC_PREPROCESSOR_DEFINITIONS kDriver_Name=\"SteerSurround\" kPlugIn_BundleID=\"net.vibesdr.steersurround\" kHas_Driver_Name_Format=false kDevice_Name=\"VibeSurround\" kDevice2_Name=\"VibeSurround\ 2\" kManufacturer_Name=\"VibeSDR\" kNumber_Of_Channels=12 kSampleRates=48000,192000 kDevice_HasInput=false kDevice2_HasInput=false' > "$OUT/build.log" 2>&1 || { grep error: "$OUT/build.log"; exit 1; }
D="$OUT/SteerSurround.driver"; plutil -convert xml1 "$D/Contents/Info.plist"
sed -i '' "s/e395c745-4eea-4d94-bb92-46224221047c/$FACTORY/g" "$D/Contents/Info.plist"; grep -q "$FACTORY" "$D/Contents/Info.plist"
ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/{print $2;exit}'); [ -n "$ID" ] || { echo "built, NOT signed: no Developer ID"; exit 1; }
codesign -f --options runtime --timestamp=none -s "$ID" "$D" 2>/dev/null; codesign --verify --strict "$D"; echo "built and signed: $D"
