#!/bin/sh
# Records what this Kindle has, so the dashboard can be tuned to it (probe.txt), plus
# 12 seconds of raw touch events while the Kindle UI is paused (touch-event*.bin).
# Run it once before the first Start, then plug the Kindle into the Mac and read probe.txt.
DIR=/mnt/us/extensions/dashboard
URL="https://api.open-meteo.com/v1/forecast?latitude=48.2&longitude=16.37&current=temperature_2m&format=csv"
eips 0 38 "Probe running (about 30 s). Don't tap yet."
{
    echo "--- time"; date; date -u
    echo "--- system"; uname -a; id; cat /etc/prettyversion.txt 2>/dev/null
    echo "--- tools"
    # "type", not "command -v": the shell of firmware 5.9 has no "command".
    for c in curl eips awk dd od hexdump xxd tr cut head cat cmp grep sed nohup setsid ps pidof killall mntroot openssl lua lipc-set-prop lipc-get-prop lipc-wait-event; do
        type "$c" 2>&1
    done
    echo "--- busybox"; busybox 2>&1
    echo "--- curl"; curl --version 2>&1 | head -3
    echo "--- wifi"; lipc-get-prop com.lab126.wifid cmState; lipc-get-prop com.lab126.cmd wirelessEnable
    # The dashboard needs this to print weather lines, then "exit 0". 60 = this Kindle doesn't
    # trust the server's certificate (put a current cacert.pem in this folder), 35 = its TLS
    # is too old, 6 or 7 = no network.
    echo "--- curl https"; curl -sS -f -m 15 "$URL" 2>&1 | head -6
    echo "--- curl https exit code"; curl -s -f -m 15 -o /dev/null "$URL"; echo "exit $?"
    echo "--- front light"; lipc-get-prop com.lab126.powerd flIntensity
    echo "--- battery"; lipc-get-prop com.lab126.powerd battLevel
    echo "--- /tmp (should be on tmpfs, i.e. RAM)"; df /tmp 2>&1; ls -ld /tmp; grep tmpfs /proc/mounts
    echo "--- awk"; echo 'a,bc' | awk -F, '{ s = sprintf("[%2d]", 4); print $2, length($2), s }'
    # How loop.sh can read touch events: each of the first two should end in "3 53 16961 0",
    # the third should print 65. One of the three is enough.
    echo "--- touch decoder: od"; printf 'ABCDEFGH\003\000\065\000AB\000\000' | od -An -t d2
    echo "--- touch decoder: hexdump"; printf 'ABCDEFGH\003\000\065\000AB\000\000' | hexdump -v -e '8/2 "%d " "\n"'
    echo "--- touch decoder: shell"; c=$(printf 'A' | dd bs=1 count=1 2> /dev/null); printf '%d\n' "'$c"
    # How stop.sh can find the running loop: one of these should show this script's name.
    echo "--- command line by read"; line=""; read -r line < "/proc/$$/cmdline"; echo "$line"
    echo "--- command line by tr"; tr '\000' ' ' < "/proc/$$/cmdline"; echo
    echo "--- ps"; ps | head -4
    echo "--- dashboard state"; ls -l /tmp/dashboard "$DIR/saved" "$DIR/autostart" /etc/upstart/dashboard.conf
    echo "--- upstart"; ls /etc/upstart
    echo "--- input"; cat /proc/bus/input/devices
    echo "--- ui process"; pidof cvm || ps | grep -i cvm
    echo "--- cpu"; grep '^Hardware' /proc/cpuinfo
    echo "--- screen"; eips -i 2>&1 | head -40
    echo "--- fbink"; "$DIR/bin/fbink" -e
    echo "--- fonts"; ls /usr/java/lib/fonts
} > "$DIR/probe.txt" 2>&1

# Touch test: the UI is paused so taps only reach us.
echo "--- pause ui" >> "$DIR/probe.txt"
killall -STOP cvm >> "$DIR/probe.txt" 2>&1
eips -c
eips 0 10 "TOUCH TEST (12 seconds)"
eips 0 12 "1. Tap the TOP-LEFT corner"
eips 0 13 "2. Tap the BOTTOM-RIGHT corner"
eips 0 14 "3. Tap the middle of the BOTTOM edge"
pids=""
for e in /dev/input/event*; do
    cat "$e" > "$DIR/touch-${e##*/}.bin" &
    pids="$pids $!"
done
sleep 12
kill $pids 2>/dev/null
echo "--- resume ui" >> "$DIR/probe.txt"
killall -CONT cvm >> "$DIR/probe.txt" 2>&1
ls -l "$DIR"/touch-*.bin >> "$DIR/probe.txt" 2>&1
lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home
sleep 3
eips 0 38 "Probe done. Plug the Kindle into the Mac."
