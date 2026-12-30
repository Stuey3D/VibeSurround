#!/bin/sh
# the app belongs to whoever is at the Mac, and opens: with only a menu bar icon, nothing would seem to have happened
U=$(/usr/bin/stat -f %Su /dev/console); [ -n "$U" ] && [ "$U" != root ] && [ "$U" != _mbsetupuser ] || exit 0
chown -R "$U":staff /Applications/VibeSurround.app
/bin/launchctl asuser "$(/usr/bin/id -u "$U")" /usr/bin/sudo -u "$U" /usr/bin/open /Applications/VibeSurround.app
exit 0
