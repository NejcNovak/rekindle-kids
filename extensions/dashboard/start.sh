#!/bin/sh
DIR=/mnt/us/extensions/dashboard
# A start within a few seconds of the dashboard's stop is not the user's doing. The Kindle's
# own screen is only paused while the dashboard runs, and plays back every tap made
# meanwhile the moment it is resumed: a tick on a tile becomes a tap on whatever the library
# has in that place, and that can be one of these launchers. (The log of 2026-11-26: Home
# tapped, and one second later the dashboard was started again.) Such a start does nothing.
# The loop notes the time of its stop in RAM; a real Stop and Start are further apart.
ended=$(cat /tmp/dashboard/stopped 2>/dev/null)
case "$ended" in
''|*[!0-9]*) ;;
*)  ago=$(($(date +%s) - ended))
    if [ "$ago" -ge 0 ] && [ "$ago" -lt 8 ]; then
        . "$DIR/config.sh" 2>/dev/null
        [ -f "$DIR/config.local.sh" ] && . "$DIR/config.local.sh" 2>/dev/null
        [ -n "$LOG" ] && echo "$(date) start.sh: $ago s after the last stop: a tap played back, not a start" >> "$LOG" 2>/dev/null
        exit 0
    fi ;;
esac
sh "$DIR/stop.sh"
# Detached from whatever launched this (a library scriptlet or KUAL), so the loop keeps
# running after the launcher is done. To debug, set LOG in config.sh.
if type setsid > /dev/null 2>&1; then  # not "command -v": this Kindle's shell lacks it
    setsid nohup sh "$DIR/loop.sh" > /dev/null 2>&1 < /dev/null &
else
    nohup sh "$DIR/loop.sh" > /dev/null 2>&1 < /dev/null &
fi
