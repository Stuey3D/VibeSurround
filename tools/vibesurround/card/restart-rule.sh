# ★ 12-29: every restart of macOS's sound service DOUBLES its AirPlay entries until the Mac reboots (512 → 4096 locked Stuart's Mac up).
# So it is restarted only if it has not been since the Mac started; otherwise the Mac itself has to be restarted, and we say so.
fresh() { P=$(/usr/bin/pgrep -x coreaudiod | head -1); [ -n "$P" ] || return 1
  B=$(/usr/sbin/sysctl -n kern.boottime | /usr/bin/sed -E 's/^[^0-9]*([0-9]+).*/\1/'); T=$(LC_ALL=C /bin/ps -o lstart= -p "$P" | /usr/bin/sed -E 's/ +$//'); S=$(LC_ALL=C /bin/date -j -f "%a %b %e %T %Y" "$T" +%s 2>/dev/null)
  [ -n "$B" ] && [ -n "$S" ] && [ $((S - B)) -ge 0 ] && [ $((S - B)) -lt 180 ]; }
finish() { if fresh; then /usr/bin/killall coreaudiod; return 0; fi
  [ -n "$COMMAND_LINE_INSTALL" ] && return 0   # VibeSurround's own button says it in its window
  U=$(/usr/bin/stat -f %u /dev/console); [ -n "$U" ] && [ "$U" != 0 ] && /bin/launchctl asuser "$U" /usr/bin/osascript -e 'display dialog "Restart your Mac to finish." with title "VibeSurround" buttons {"OK"} default button 1 giving up after 600' >/dev/null 2>&1 &
  return 0; }
