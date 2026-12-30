#!/bin/bash
# Has Apple check (notarise) a built installer, and staples the answer to it. Publishes nothing. Usage: release.sh, after build.sh
# The key's id and issuer are read from ~/.appstoreconnect/config (KEY_ID, ISSUER)
set -euo pipefail
cd "$(dirname "$0")"; read -r VER _ < VERSION; P="$PWD/build/$VER/VibeSurround $VER.pkg"; . "$HOME/.appstoreconnect/config"
xcrun notarytool submit "$P" --key "$HOME/.appstoreconnect/private_keys/AuthKey_$KEY_ID.p8" --key-id "$KEY_ID" --issuer "$ISSUER" --wait
xcrun stapler staple "$P"; xcrun stapler validate "$P"; spctl --assess --type install --verbose=2 "$P"; shasum -a 256 "$P"
