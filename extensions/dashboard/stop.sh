#!/bin/sh
# Stops the dashboard and hands the screen back to the Kindle home screen.
DIR=${DASH_DIR:-/mnt/us/extensions/dashboard}
. "$DIR/common.sh"

# Two lines for the log, the first one put on flash at once. Every start runs this script
# first, so a start that never gets as far as the loop's own "starting" still leaves a
# trace: on 2026-11-22 two tryouts took no taps and left none at all.
note() { [ -n "$LOG" ] && echo "$(date) stop.sh: $*" >> "$LOG" 2>/dev/null; return 0; }
note "begins${DASH_TRY:+ (before a tryout)}"; sync

# How to read /proc/PID/cmdline, whose words are separated by NUL bytes: an old busybox
# grep stops at the first one. The shell's read drops them on most Kindles; tr can turn
# them into spaces. Tried on this script's own command line. If neither works, the pid
# files the loop wrote are all there is to go by.
line=""; read -r line 2> /dev/null < "/proc/$$/cmdline"
case "$line" in
*stop.sh*) how=read ;;
*)  case "$(tr '\000' ' ' 2> /dev/null < "/proc/$$/cmdline")" in *stop.sh*) how=tr ;; *) how=pidfile ;; esac ;;
esac

# Pids of every running copy of loop.sh and its touch watcher, not just the one in the pid
# file: an older copy left running would keep drawing over the screen.
running() {
    if [ "$how" = pidfile ]; then
        for f in "$RUN/pid" "$RUN/touch.pid"; do
            p=$(cat "$f" 2> /dev/null)
            case "$p" in ''|*[!0-9]*) ;; *) [ -d "/proc/$p" ] && echo "$p" ;; esac
        done
        return
    fi
    for p in /proc/[0-9]*; do
        line=""
        if [ "$how" = read ]; then read -r line 2> /dev/null < "$p/cmdline"
        else line=$(tr '\000' ' ' 2> /dev/null < "$p/cmdline"); fi
        case "$line" in *dashboard/loop.sh*) echo "${p#/proc/}" ;; esac
    done
}

pids=$(running)
was=$(echo $pids)  # on one line, for the log
[ -n "$pids" ] && kill $pids 2> /dev/null
# The loop restores the Kindle itself when it gets the signal, after the drawing command it
# is in. Wait for that, so it can't draw over the home screen, then make sure.
n=0
while [ -n "$(running)" ] && [ "$n" -lt 5 ]; do sleep 1; n=$((n + 1)); done
pids=$(running)
[ -n "$pids" ] && kill -9 $pids 2> /dev/null
rm -f "$RUN/pid" "$RUN/touch.pid" "$RUN"/tap.* "$RUN/zones" "$RUN/screen.key" "$RUN/ev"
rm -rf "$RUN/lock"  # the next start is the only one again
restore
go_home
if [ -n "$was" ]; then note "done: ended the dashboard (pids $was)${pids:+, some of it only by force}"
else note "done: nothing was running"; fi
