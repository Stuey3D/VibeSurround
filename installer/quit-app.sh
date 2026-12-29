#!/bin/sh
# only the app: the sound card and macOS's sound service are left alone
/usr/bin/pkill -x VibeSurround; /usr/bin/pkill -f "VibeSurround Settings.app/Contents/MacOS/"; sleep 1
exit 0
