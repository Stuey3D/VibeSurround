#!/bin/sh
U=$(/usr/bin/stat -f %Su /dev/console); [ -n "$U" ] && [ "$U" != root ] && chown -R "$U":staff /Applications/VibeSurround.app
exit 0
