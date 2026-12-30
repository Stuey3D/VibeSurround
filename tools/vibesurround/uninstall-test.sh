#!/bin/bash
# Tests the uninstaller on made-up folders. Touches nothing outside a temporary folder and two throwaway preference names.
# Usage: uninstall-test.sh <VibeSurround.app>
set -u; APP=$1; T=$(mktemp -d "${TMPDIR:-/tmp}/vs un.XXXX"); bad=0
ok() { if eval "$2"; then echo "ok $1"; else echo "BAD $1"; bad=1; fi; }
HERE=$(cd "$(dirname "$0")" && pwd); H=Library/Audio/Plug-Ins/HAL; A=Applications/VibeSurround.app; T=$(cd "$T" && pwd -P)   # the remover itself, built to see only a made-up disk
b() { mkdir -p "$1/Contents/MacOS"; /usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string $2" "$1/Contents/Info.plist" >/dev/null; }
new() { R="$T/$1"; mkdir -p "$R"; b "$R/$A" net.vibesdr.vibesurround; b "$R/Applications/VibeSDR.app" com.vibesdr.app; b "$R/$H/SteerSurround.driver" net.vibesdr.steersurround; b "$R/$H/BlackHole2ch.driver" audio.existential.BlackHole2ch
  clang -DROOT="\"$R\"" "$HERE/remover.c" -framework CoreFoundation -o "$R/$A/Contents/MacOS/VibeSurround Remover"; X="$R/$A/Contents/MacOS/VibeSurround Remover"; }
id() { /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier a.b" "$1/Contents/Info.plist"; }
new a; "$X" >/dev/null; r=$?; ok "removes the app and the card" '[ $r = 0 ] && [ ! -e "$R/$A" ] && [ ! -e "$R/$H/SteerSurround.driver" ]'; ok "other apps and sound cards stay" '[ -e "$R/Applications/VibeSDR.app/Contents/Info.plist" ] && [ -e "$R/$H/BlackHole2ch.driver/Contents/Info.plist" ]'
new b; rm -r "$R/$H/SteerSurround.driver"; "$X" >/dev/null; r=$?; ok "no card there: the app still goes" '[ $r = 0 ] && [ ! -e "$R/$A" ]'
no() { n=$(find "$R" | wc -l); "$X" >/dev/null; r=$?; ok "refuses $1, removes nothing" '[ $r != 0 ] && [ "$n" = "$(find "$R" | wc -l)" ]'; }
new c; id "$R/$A"; no "an app that is not ours"
new d; id "$R/$H/SteerSurround.driver"; no "a card that is not ours"
new e; mv "$R/$H/SteerSurround.driver" "$R/real"; ln -s "$R/real" "$R/$H/SteerSurround.driver"; no "a link in place of the card"
new f; mv "$X" "$R/Applications/VibeSDR.app/Contents/MacOS/x"; X="$R/Applications/VibeSDR.app/Contents/MacOS/x"; no "to run from another app"
new g; mkdir "$R/p"; mv "$X" "$R/p/x"; X="$R/p/x"; no "to run from a plain folder"
home() { U="$T/$1"; I=net.vibesdr.chk.un$$; J=${I}b; S="$U/Library/Application Support/VibeSurround"; mkdir -p "$S/Rooms" "$U/Library/Preferences" "$U/Library/Caches/$I" "$U/Library/Application Support/VibeSDR" "$U/Library/Caches/other"
  touch "$S/log.txt" "$S/Room.vibesurround" "$S/Unsaved.vibesurround" "$S/Rooms/My room.vibesurround" "$U/Library/Preferences/$I.plist" "$U/Library/Preferences/$J.plist" "$U/Library/Preferences/com.vibesdr.app.plist" "$U/Library/Application Support/VibeSDR/keep"; defaults write $I on -bool true; }
mine='[ ! -e "$U/Library/Preferences/$I.plist" ] && [ ! -e "$U/Library/Preferences/$J.plist" ] && [ ! -e "$U/Library/Caches/$I" ] && ! defaults read $I on >/dev/null 2>&1'; others='[ -e "$U/Library/Preferences/com.vibesdr.app.plist" ] && [ -e "$U/Library/Application Support/VibeSDR/keep" ] && [ -e "$U/Library/Caches/other" ]'
home k; VS_CLEAN=$U VS_IDS=$I,$J VS_KEEP=1 "$APP/Contents/MacOS/VibeSurround"; ok "rooms kept when asked" '[ -e "$S/Rooms/My room.vibesurround" ] && [ -e "$S/Unsaved.vibesurround" ]'; ok "log and room in use go" '[ ! -e "$S/log.txt" ] && [ ! -e "$S/Room.vibesurround" ]'; ok "settings go (rooms kept)" "$mine"; ok "other people's files stay (rooms kept)" "$others"
home l; VS_CLEAN=$U VS_IDS=$I,$J "$APP/Contents/MacOS/VibeSurround"; ok "everything goes when asked" '[ ! -e "$S" ]'; ok "settings go" "$mine"; ok "other people's files stay" "$others"
rm -rf "$T"; rm -f "$HOME/Library/Preferences/$I.plist" "$HOME/Library/Preferences/$J.plist"; exit $bad
