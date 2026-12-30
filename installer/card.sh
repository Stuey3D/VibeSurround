#!/bin/sh
# The sound card, only when it is missing or not this one: an update of the app alone leaves it, and macOS's sound service, in peace.
HERE=$(cd "$(dirname "$0")" && pwd); H=/Library/Audio/Plug-Ins/HAL; D=$H/SteerSurround.driver
card() { T=$H/VibeReceiverTest.driver; new=; [ -d "$T" ] && [ ! -L "$T" ] && { /bin/rm -rf "$T"; new=1; }   # the receiver's test card of 12-30: this one does its work
  [ -z "$new" ] && /usr/bin/cmp -s "$HERE/SteerSurround.driver/Contents/MacOS/SteerSurround" "$D/Contents/MacOS/SteerSurround" && return 0
  /bin/mkdir -p "$H"; /bin/rm -rf "$D"; /usr/bin/ditto "$HERE/SteerSurround.driver" "$D" || return 0; /usr/sbin/chown -R root:wheel "$D"; /bin/chmod -R u+rwX,go+rX,go-w "$D"; finish; /bin/sleep 3; }
