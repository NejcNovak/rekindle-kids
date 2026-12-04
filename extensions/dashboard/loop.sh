#!/bin/sh
# Fetches the weather over Wi-Fi and draws the dashboard with FBInk, forever.
# Pauses the Kindle's own UI (cvm) so nothing draws over it; tapping the place name at the
# top left runs stop.sh, which resumes the UI and goes to the home screen.
# To save battery, between refreshes Wi-Fi is off and the Kindle is suspended (the e-ink
# keeps showing the dashboard); an RTC alarm wakes it for the next refresh. Taps don't
# work while it sleeps: the power button wakes it for IDLE seconds of tabs/Home.
# In the MORNING window the home screen is the children's checklist instead of the forecast,
# and the Kindle stays awake so that every tap works.
# Settings are in config.sh. This file knows nothing about the layout: render.awk says what
# to draw and which screen areas react to a tap.

DIR=${DASH_DIR:-/mnt/us/extensions/dashboard}
. "$DIR/common.sh"

POWER_STATE=${POWER_STATE:-/sys/power/state}  # these three are overridable for a rehearsal on a Mac
RTC=${RTC:-/sys/class/rtc}
FBINK=${FBINK:-$DIR/bin/fbink}
# New fields must go at the end of their list: render.awk reads the CSV columns by position.
URL="https://api.open-meteo.com/v1/forecast?latitude=$LAT&longitude=$LON&timezone=auto&forecast_days=10&format=csv&current=temperature_2m,weather_code,relative_humidity_2m,is_day,apparent_temperature,wind_speed_10m&hourly=temperature_2m,weather_code,precipitation_probability,is_day&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,sunrise,sunset"

# A line for the log file. If the file can't be written just then (it is on the Kindle's
# USB drive, which goes away while a computer has it), the line waits in RAM and is added,
# marked, with the next one that can be.
log() {
    [ -n "$LOG" ] || return 0
    line="$(date) $*"
    if [ -s "$RUN/unlogged" ] && cat "$RUN/unlogged" >> "$LOG" 2>/dev/null; then rm -f "$RUN/unlogged"; fi
    echo "$line" >> "$LOG" 2>/dev/null || echo "$line (written late: the log file was out of reach)" >> "$RUN/unlogged"
}

# One https request with the certificate verified: never add -k. If this Kindle's own CA
# list is too old for the server, put a current cacert.pem next to this file.
# Leaves curl's exit code in err.
fetch() {
    if [ -f "$DIR/cacert.pem" ]; then curl -s -f -m 20 --cacert "$DIR/cacert.pem" -o "$1" "$URL"
    else curl -s -f -m 20 -o "$1" "$URL"; fi
    err=$?
    return $err
}

# An Open-Meteo CSV: a whole number of seconds as UTC offset on line 2, and a "time" header.
# (No grep -E: this Kindle's busybox grep doesn't have it.)
valid() {
    grep -q '^time' "$1" 2>/dev/null || return 1
    case "$(sed -n 2p "$1" | cut -d, -f4)" in ''|-|*[!0-9-]*|?*-*) return 1 ;; esac
}

pick_font() {  # first /usr/java/lib/fonts TTF matching one of the patterns, in order
    for want in "$@"; do
        f=$(ls /usr/java/lib/fonts 2>/dev/null | grep -i '\.ttf$' | grep -vi italic | grep -i -e "$want" | head -1)
        [ -n "$f" ] && { echo "/usr/java/lib/fonts/$f"; return; }
    done
}

# Runs render.awk's commands (see the top of render.awk) through FBInk. Everything is drawn
# into the framebuffer without touching the panel (-b); one flashing refresh at the end
# shows it. Every text goes after "--" so a leading "-" (like -4°) isn't read as an option.
# FBInk gets /dev/null as stdin: the commands being read here are on stdin.
draw_fbink() {
    "$FBINK" -q -b -k < /dev/null
    while IFS='|' read -r kind a b c d e f text; do
        case "$kind" in
        R)  case "$e" in B) bg=BLACK ;; W) bg=WHITE ;; *) bg=$e ;; esac
            "$FBINK" -q -b -B "$bg" -k "top=$b,left=$a,width=$c,height=$d" < /dev/null ;;
        I)  "$FBINK" -q -b -g "file=$DIR/icons/$a.png,x=$b,y=$c" < /dev/null ;;
        T)  font=$FONT; [ "$a" = B ] && font=$FONT_BOLD
            set -- -q -b -O
            case "$f" in *c*) set -- "$@" -m ;; esac
            case "$f" in *i*) set -- "$@" -h ;; esac
            case "$f" in *g*) set -- "$@" -C "$GREY" ;; esac
            "$FBINK" "$@" -t "regular=$font,px=$b,top=$e,left=$c,right=$d" -- "$text" < /dev/null ;;
        esac
    done
    # Wait (-w) until the panel has finished: suspending mid-update would leave a
    # half-drawn screen until the next refresh.
    "$FBINK" -q -f -s -w
}

draw_eips() {  # fallback when FBInk can't run: plain text
    eips -c
    eips 1 2 "FBInk failed to start" >/dev/null  # eips has plain letters only, so these stay English
    eips 1 4 "$(sed -n 5p "$RUN/weather.csv" 2>/dev/null | cut -d, -f1,2)" >/dev/null
    eips 1 6 "Tap the top-left corner for the Kindle Home" >/dev/null
}

# Decoders for one raw touch event (16 bytes on a 32-bit Kindle) on stdin. Each prints it as
# eight 16-bit numbers: sec sec usec usec type code value value. Which tools a Kindle has
# depends on its firmware (5.9 has no od), so pick_decoder takes the first one that decodes
# a known event correctly. ev_sh needs only dd and the shell, but it is slow and only fills
# in what watch_touch reads: the type, the code's low byte and the value's low 16 bits.
ev_od() { od -An -t d2; }
ev_hexdump() { hexdump -v -e '8/2 "%d " "\n"'; }
ev_sh() {
    cat > "$RUN/ev"
    [ -s "$RUN/ev" ] || return
    echo "0 0 0 0 $(ev_byte 8) $(ev_byte 10) $(($(ev_byte 12) + 256 * $(ev_byte 13))) 0"
}
ev_byte() {  # byte number $1 of $RUN/ev; a 0 and a 10 (newline) both come out as 0
    c=$(dd bs=1 skip="$1" count=1 2>/dev/null < "$RUN/ev")
    if [ -z "$c" ]; then echo 0; else printf '%d\n' "'$c"; fi
}
pick_decoder() {  # the sample is an EV_ABS (3) event, code 53, value 16961
    for d in ev_od ev_hexdump ev_sh; do
        set -- $(printf 'ABCDEFGH\003\000\065\000AB\000\000' | $d 2>/dev/null)
        [ "$5" = 3 ] && [ "$6" = 53 ] && [ "$7" = 16961 ] && { echo "$d"; return; }
    done
}

# Reads raw touch events and acts once per touch, on the first complete report after the
# finger lands: looks the position up in $RUN/zones (written from render.awk's Z lines, so
# always the zones of the screen being shown) and hands the zone's action to the main loop
# in a file $RUN/tap.<number>, or "-" for a touch outside every zone, which still counts as
# activity. "home" runs stop.sh. It never draws. The device stays open on fd 3: evdev only
# queues events for an open reader.
watch_touch() {
    trap - EXIT TERM INT HUP
    x=-1; y=-1; down=0; taps=0
    while :; do
        set -- $(dd bs=16 count=1 2>/dev/null <&3 | $decode)
        [ $# -ge 7 ] || { sleep 1; continue; }
        if [ "$5" = 3 ]; then  # EV_ABS (check the type first: type 0 code 0 is SYN_REPORT)
            case "$6" in
            53|0) x=$7 ;;
            54|1) y=$7 ;;
            57)   case "$7" in -1|65535) ;; *) down=1 ;; esac ;;  # a new tracking id: finger down
            esac
        elif [ "$5" = 1 ] && [ "$6" = 330 ] && [ "$7" = 1 ]; then down=1  # BTN_TOUCH
        elif [ "$5" = 0 ] && [ "$6" = 0 ] && [ "$down" = 1 ] && [ "$x" -ge 0 ] && [ "$y" -ge 0 ]; then
            down=0; act=-
            kill -0 $$ 2>/dev/null || exit 0  # the loop is gone and this was left behind: nobody to tell
            if [ -r "$RUN/zones" ]; then
                while IFS='|' read -r k x1 y1 x2 y2 a; do
                    [ "$k" = Z ] && [ "$x" -ge "$x1" ] && [ "$x" -lt "$x2" ] \
                        && [ "$y" -ge "$y1" ] && [ "$y" -lt "$y2" ] && { act=$a; break; }
                done < "$RUN/zones"
            fi
            log "touch x=$x y=$y -> $act"
            [ "$act" = home ] && { sh "$DIR/stop.sh"; exit 0; }
            # One file per touch, so two children tapping at once both count. Written then
            # renamed, so the main loop never picks up a half-written one.
            taps=$((taps + 1))
            echo "$act" > "$RUN/tap.new" && mv -f "$RUN/tap.new" "$RUN/tap.$taps"
        fi
    done
}

wifi() { lipc-set-prop com.lab126.cmd wirelessEnable "$1" 2>/dev/null; }

# Wi-Fi on, fetch as soon as it works (or give up after WIFI_WAIT), Wi-Fi off.
# Sets stale (1 = no new data), why (the reason, shown on screen) and fetched (epoch).
refresh() {
    wifi 1
    t0=$(date +%s); stale=1
    while :; do
        if fetch "$RUN/weather.new" && valid "$RUN/weather.new"; then
            mv "$RUN/weather.new" "$RUN/weather.csv"
            stale=0; why=""; fetched=$(date +%s)
            echo "$fetched" > "$RUN/fetched"
            # Kept on flash for a start without Wi-Fi; it only changes with the clocks, twice a year.
            o=$(utc_offset)
            [ "$o" = "$(cat "$DIR/utc_offset" 2>/dev/null)" ] || echo "$o" > "$DIR/utc_offset"
            break
        fi
        if [ $(($(date +%s) - t0)) -ge "$WIFI_WAIT" ]; then
            # (why is shown on screen: render.awk puts these into words, in its language)
            if [ "$err" = 0 ]; then why="reply"; else why="curl:$err"; fi
            log "fetch failed for $WIFI_WAIT s ($why)"
            break
        fi
        sleep 5
    done
    wifi 0
    batt=$(lipc-get-prop com.lab126.powerd battLevel 2>/dev/null)
    log "refreshed in $(($(date +%s) - t0)) s, stale=$stale, battery $batt%"
}

# Local time = the Kindle's clock (UTC) + the forecast's UTC offset. Without a forecast (a
# start with Wi-Fi down) it is the offset of the last one, and 0 if there never was one.
utc_offset() {
    o=$(sed -n 2p "$RUN/weather.csv" 2>/dev/null | cut -d, -f4)
    case "$o" in ''|-|*[!0-9-]*) o=$(cat "$DIR/utc_offset" 2>/dev/null) ;; esac
    case "$o" in ''|-|*[!0-9-]*) o=0 ;; esac
    echo "$o"
}

# Epoch of the next weather refresh: $2 seconds after epoch $1, moved to the end of the
# quiet window if it lands in one (QUIET_DAILY every day, QUIET_WEEKDAYS Monday to Friday,
# by the local day the hour falls on). "22-6" wraps past midnight.
next_refresh() {
    awk -v n="$(($1 + $2))" -v off="$(utc_offset)" -v daily="$QUIET_DAILY" -v wk="$QUIET_WEEKDAYS" 'BEGIN {
        for (pass = 0; pass < 8; pass++) {  # the end of one window can be inside another
            l = n + off; day = int(l / 86400); h = int((l % 86400) / 3600)
            list = daily
            if ((day + 3) % 7 < 5) list = list " " wk  # 0 = Monday: 1 Jan 1970 was a Thursday
            m = split(list, win, " "); moved = 0
            for (i = 1; i <= m && !moved; i++) {
                if (split(win[i], ab, "-") != 2) continue
                a = ab[1] + 0; b = ab[2] + 0
                if (a < b) quiet = h >= a && h < b
                else quiet = h >= a || h < b
                if (quiet) {
                    t = day * 86400 + b * 3600
                    if (t <= l) t += 86400
                    n = t - off; moved = 1
                }
            }
            if (!moved) break
        }
        printf "%d\n", n }'
}

# Epoch just after the next local midnight after epoch $1, when the date on screen changes.
next_midnight() {
    o=$(utc_offset)
    echo $(($1 - ($1 + o) % 86400 + 86400 + 5))
}

# Start and end (epochs) of the morning checklist's window that epoch $1 is in, or else of
# the next one: MORNING ("6:30-8:00", local time) on the weekdays listed in MORNING_DAYS
# (1 = Monday), and WEEKEND on those in WEEKEND_DAYS, where the list is the short one.
# Without one, a start that never comes.
morning_window() {
    awk -v n="$1" -v off="$(utc_offset)" -v win="$MORNING" -v days="$MORNING_DAYS" \
        -v win2="$WEEKEND" -v days2="$WEEKEND_DAYS" 'BEGIN {
        l = n + off; day = int(l / 86400)
        for (i = 0; i < 8; i++) {
            t = (day + i) * 86400
            wd = (day + i + 3) % 7 + 1  # 1 Jan 1970 was a Thursday
            w = ""
            if (index(days, wd)) w = win
            else if (index(days2, wd)) w = win2
            if (split(w, ab, "-") != 2) continue
            split(ab[1], p, ":"); a = p[1] * 3600 + p[2] * 60
            split(ab[2], q, ":"); b = q[1] * 3600 + q[2] * 60
            if (a < b && t + b > l) { printf "%d %d\n", t + a - off, t + b - off; exit }
        }
        print "2147483647 2147483647" }'
}

# A tryout (see window below) shows the checklist as of `view`: the start of a morning it
# really shows on. view_at sets view and viewend to the morning epoch $1 is in, or else the
# next one. (With no MORNING set there are none: then it goes by days from $1.)
view_at() {
    v=$1; set -- $(morning_window "$v")
    if [ "$1" -lt 2147483647 ]; then view=$1; viewend=$2; else view=$v; viewend=$((v + 86400)); fi
}

# Whether child $1 has everything ticked: every tick zone of theirs on the screen.
complete() {
    cn=0
    for cz in $(sed -n "s/.*|check:\($1[0-9]*\)\$/\1/p" "$RUN/zones" 2>/dev/null); do
        case " $ticks " in *" $cz "*) cn=$((cn + 1)) ;; *) return 1 ;; esac
    done
    [ "$cn" -gt 0 ]
}

# Notes whether each child's list is finished just now: won1 and won2, "1" or empty. The
# forecast shows a child's reward for the rest of the day when it is, and the face alone
# when it isn't. Kept in $RUN/won with the day's number, so that a Stop/Start later the
# same day still knows; a tryout's is not kept. Called with the checklist on screen only
# (see complete).
wins() {
    won1=""; complete 1 && won1=1
    won2=""; complete 2 && won2=1
    [ "$trial" -gt 0 ] && return 0
    o=$(utc_offset)
    echo "$(( ($(date +%s) + o) / 86400 ))|$won1|$won2" > "$RUN/won"
}

# Sets mstart and mend to the checklist's window at epoch $1. The library's "Try the
# checklist" launcher sets DASH_TRY: then it is the 15 minutes from Start, whatever the
# time and the day, so the checklist can be tried without waiting for a morning. A tryout
# is for looking at everything: its checklist has a "next day" button (see view_at), and a
# list finished a second time on the same day gets another reward (see rewards). After the
# 15 minutes the dashboard stops.
started=$(date +%s); trial=0; [ -n "$DASH_TRY" ] && trial=$((started + 900))
window() {
    if [ "$1" -lt "$trial" ]; then mstart=$started; mend=$trial
    else set -- $(morning_window "$1"); mstart=$1; mend=$2; fi
}

# Sets reward1 and reward2: what each child gets for a finished checklist on the local day
# of epoch $1. Nothing is drawn by lot here: tools/make_rewards.py planned every day ahead
# in rewards.txt, one line a day, found by the day's number. Looked up once a day; a day
# without a line has no reward.
# The day's reward stays the day's, however often the list is finished: fin1 and fin2 count
# that, and only a tryout uses them. There a list finished for the second, third... time on
# the day shown gets the first, second... reward after the day's own, out of all the child
# can get (all1, all2), so that every one of them can be looked at.
rday=""; reward1=""; reward2=""; fin1=0; fin2=0; all1=""; all2=""
rewards() {
    o=$(utc_offset)
    d=$(( ($1 + o) / 86400 ))
    [ "$d $fin1 $fin2" = "$rday" ] && return 0
    set -- $(sed -n "s/^$d [^ ]* [^ ]* //p" "$DIR/rewards.txt" 2>/dev/null)
    reward1=$1; reward2=$2
    if [ "$trial" -gt 0 ]; then
        [ "$fin1" -gt 1 ] && reward1=$(further "$reward1" $((fin1 - 1)) $all1)
        [ "$fin2" -gt 1 ] && reward2=$(further "$reward2" $((fin2 - 1)) $all2)
    fi
    case "$reward1$reward2" in *[!a-z0-9-]*) reward1=""; reward2="" ;; esac  # picture names, or nothing
    [ -n "$reward1" ] && rday="$d $fin1 $fin2"
    return 0
}
# The name $2 places after $1 in the list that follows them, going round.
further() {
    fw=$1; fk=$2; shift 2
    [ $# -gt 0 ] || { echo "$fw"; return; }
    fn=0; fp=0
    for fr in "$@"; do fn=$((fn + 1)); [ "$fr" = "$fw" ] && fp=$fn; done
    fn=$(( (fp + fk - 1) % $# ))
    [ "$fn" -gt 0 ] && shift "$fn"
    echo "$1"
}

# What follows a refresh, good or failed: when the next one is, and a redraw. A failed
# fetch is retried sooner than a good one is repeated: RETRY, then twice that, up to
# INTERVAL. Quiet windows apply to retries too.
after_refresh() {
    if [ "$stale" = 0 ]; then delay=$INTERVAL; backoff=$RETRY
    else delay=$backoff; backoff=$((backoff * 2)); [ "$backoff" -gt "$INTERVAL" ] && backoff=$INTERVAL; fi
    due=$(next_refresh "$(date +%s)" "$delay")
    midnight=$(next_midnight "$(date +%s)")  # the UTC offset may be new
    window "$(date +%s)"
    # None while the checklist is up: the next one is when it closes (or when the quiet window it closes in ends).
    [ "$(date +%s)" -ge "$mstart" ] && [ "$due" -lt "$mend" ] && due=$(next_refresh "$mend" 0)
    log "next refresh in $(((due - $(date +%s)) / 60)) min"
    redraw=1
}

# What the Kindle's power manager says it is doing: "Active", "Screen Saver", ... Empty if
# it won't say.
power_state() {
    pw=$(lipc-get-prop com.lab126.powerd status 2>/dev/null | sed -n 's/^Powerd state: *//p' | sed -n 1p)
    [ -n "$pw" ] || pw=$(lipc-get-prop com.lab126.powerd state 2>/dev/null)
    echo "$pw"
}

# Suspends until epoch $1 (RTC alarm) or the power button, whichever comes first.
# After 3 suspends in a row that fail or return at once (it happens while charging), stays
# awake for 10 minutes and then tries again.
suspend_until() {
    left=$(($1 - $(date +%s)))
    [ "$left" -gt 10 ] || { sleep 1; return; }  # too close to bother: don't spin the loop
    for a in "$RTC"/rtc*/wakealarm; do echo 0 > "$a" && echo "+$left" > "$a"; done 2>/dev/null
    sync
    t0=$(date +%s)
    if echo mem > "$POWER_STATE" && [ $(($(date +%s) - t0)) -ge 3 ]; then
        fails=0
        now=$(date +%s)
        log "slept $((now - t0)) of $left s"
        # Woken well before the alarm: the power button. Give the user IDLE seconds.
        [ "$now" -lt $(($1 - 10)) ] && touched=$now
    else
        fails=$((fails + 1))
        log "suspend failed ($fails)"
        [ "$fails" -ge 3 ] && { fails=0; awake_until=$(($(date +%s) + 600)); log "can't suspend: awake for 10 min"; }
    fi
}

# Runs render.awk for the current state into $RUN/screen.new, and its tap zones into
# $RUN/zones.new for show to publish once they are on screen.
# busybox awk aborts mid-screen on syntax it dislikes, and half a screen could be one with
# no way out. So a render that doesn't reach its last line (E) counts as failed, and then
# the whole screen becomes the Home button.
render() {
    [ -f "$RUN/weather.csv" ] || : > "$RUN/weather.csv"  # awk needs it to exist
    morning=""; [ "$home" = morning ] && morning=1
    when=$(date +%s)
    tryout=""; [ "$when" -lt "$trial" ] && tryout=1
    # A tryout's checklist is the one of the day its "next day" button has got to.
    [ -n "$tryout" ] && [ "$tab" = morning ] && when=$view
    rewards "$when"
    # awk's complaints go to a file in RAM, never straight to the log: when the log can't be
    # opened that redirection alone would fail the whole command. Tried twice, 2 s apart:
    # the drive all this runs from has been out of reach for a moment before.
    for try in 1 2; do
        if awk -v W="$SCREEN_W" -v H="$SCREEN_H" -v place="$PLACE" -v stale="$stale" -v why="$why" \
                -v epoch="$when" -v fetched="$fetched" -v tab="$tab" -v card="$card" -v batt="$batt" \
                -v off="$(utc_offset)" -v morning="$morning" -v ticks="$ticks" -v kid1="$KID1" -v kid2="$KID2" \
                -v take1="$KID1_TAKE" -v take2="$KID2_TAKE" -v tryout="$tryout" \
                -v reward1="$reward1" -v reward2="$reward2" -v won1="$won1" -v won2="$won2" \
                -v shortdays="$WEEKEND_DAYS" -v lang="$UI_LANG" \
                -f "$DIR/render.awk" "$RUN/weather.csv" > "$RUN/screen.new" 2> "$RUN/awk.err" \
            && grep -q '^E$' "$RUN/screen.new"; then
            grep '^Z|' "$RUN/screen.new" > "$RUN/zones.new"
            return 0
        fi
        [ "$try" = 1 ] && sleep 2
    done
    if [ -r "$DIR/render.awk" ]; then log "render.awk failed: $(sed -n 1p "$RUN/awk.err" 2>/dev/null)"
    else log "render.awk failed: $DIR can't be read"; fi
    echo "Z|0|0|99999|99999|home" > "$RUN/zones.new" && mv -f "$RUN/zones.new" "$RUN/zones"
    rm -f "$RUN/screen.key"
    eips -c
    eips 1 2 "Dashboard: render.awk failed" >/dev/null
    eips 1 4 "Tap anywhere for the Kindle Home" >/dev/null
    return 1
}

# Compares the screen about to be drawn ($RUN/key.new) with the one showing ($RUN/screen.key).
# Prints the lines that differ, and succeeds if every one of them puts an icon where another
# of the same size is. Drawing just those is then enough.
changed_icons() {
    awk -F'|' '
        NR == FNR { old[FNR] = $0; n = FNR; next }
        { m = FNR }
        $0 != old[FNR] {
            split(old[FNR], o, "|"); a = $2; b = o[2]
            sub(/.*-/, "", a); sub(/.*-/, "", b)  # the size, at the end of the name
            if ($1 != "I" || o[1] != "I" || $3 != o[3] || $4 != o[4] || a != b) bad = 1
            print
        }
        END { exit bad || m != n }' "$RUN/screen.key" "$RUN/key.new"
}

# Draws only the given icons (I lines), each one shown as soon as it is drawn. The flash
# (-f) is over that icon alone: without it a filled picture going back to an outline would
# leave a shadow.
draw_icons() {
    while IFS='|' read -r kind a b c; do
        "$FBINK" -q -f -w -g "file=$DIR/icons/$a.png,x=$b,y=$c" < /dev/null
    done
}

# Renders and draws. A full e-ink redraw costs battery and takes seconds: it is skipped
# when the screen would come out the same (the "Updated" time alone doesn't count), and
# when only icons changed, as with a tick on the checklist, only those are drawn.
show() {
    render || return
    t0=$(date +%s)
    key=$(grep -v '|Updated ' "$RUN/screen.new")
    if [ -f "$RUN/screen.key" ] && [ "$key" = "$(cat "$RUN/screen.key")" ]; then
        log "$tab unchanged, not redrawn"
    else
        printf '%s\n' "$key" > "$RUN/key.new"
        if [ "$draw" = draw_fbink ] && [ -f "$RUN/screen.key" ] && changed_icons > "$RUN/icons.new"; then
            draw_icons < "$RUN/icons.new"
            log "$tab: redrew $(grep -c . "$RUN/icons.new") icons"
        else
            $draw < "$RUN/screen.new"
            log "drew $tab in $(($(date +%s) - t0)) s"
        fi
        mv -f "$RUN/key.new" "$RUN/screen.key"
    fi
    # The tap zones change only now, with the picture: a tap during the redraw was aimed at
    # the old screen, and must not land on whatever the new one has in that place.
    mv -f "$RUN/zones.new" "$RUN/zones"
}

# Hands the Kindle back however this script ends (Stop, the Home tap, a kill, an error):
# UI resumed, Wi-Fi and light as they were, no wake alarm left behind.
cleanup() {
    trap - EXIT TERM INT HUP
    # With how the Kindle's wireless switch stands (0 is what the Kindle calls airplane mode;
    # the dashboard keeps it at 0 between fetches) and what it is about to be put back to.
    log "stopping; wireless is $(lipc-get-prop com.lab126.cmd wirelessEnable 2>/dev/null), was $(sed -n 's/^wifi=//p' "$RUN/saved" 2>/dev/null) before this run"
    date +%s > "$RUN/stopped"
    # Its own watcher, by the pid it started: the pid file may be another loop's. And no
    # tap zones left behind for a watcher that outlives this to act on.
    [ -n "$watcher" ] && kill "$watcher" 2>/dev/null
    # A fetch still running beside the loop would turn Wi-Fi off after restore has put it back.
    [ -n "$fetcher" ] && kill "$fetcher" 2>/dev/null
    rm -f "$RUN/pid" "$RUN/touch.pid" "$RUN"/tap.* "$RUN/zones" "$RUN/refreshed" "$RUN/refreshed.new"
    rm -rf "$RUN/lock"
    restore
    go_home
}

# One dashboard at a time. Two taps on a launcher start two of these in the same second (the
# log of 2026-11-22 has it): both draw, both count every tap, and when they stop one touch
# watcher is left behind, acting on the last screen's tap zones. mkdir either makes the
# directory or fails, so only one gets past this. stop.sh, which every start runs first,
# removes the lock; one that is still there with no loop alive was left by a kill.
watcher=""; fetcher=""
if ! mkdir "$RUN/lock" 2>/dev/null; then
    sleep 2  # the other one may not have written its pid yet
    other=$(cat "$RUN/pid" 2>/dev/null)
    case "$other" in
    ''|*[!0-9]*) ;;
    *) kill -0 "$other" 2>/dev/null && { log "already running (pid $other): not started again"; exit 0; } ;;
    esac
fi
echo $$ > "$RUN/pid"
log "starting"
[ -n "$FONT" ] || FONT=$(pick_font 'ember.*regular' 'helvetica.*55' 'helvetica.*roman' 'futura.*book' 'futura.*medium' 'caecilia.*55' 'caecilia.*roman' '.')
[ -n "$FONT_BOLD" ] || FONT_BOLD=$(pick_font 'ember.*bold' 'helvetica.*75' 'helvetica.*bold' 'futura.*bold' 'caecilia.*75' 'caecilia.*bold')
[ -n "$FONT_BOLD" ] || FONT_BOLD=$FONT
log "fonts: $FONT / $FONT_BOLD"
if "$FBINK" -e > /dev/null 2>&1 && [ -n "$FONT" ]; then draw=draw_fbink; else draw=draw_eips; log "fbink or fonts unavailable, using eips"; fi

# The dashboard pauses the Kindle UI, and the only way back is a tap on the Home zone. So
# without a touchscreen it can read, it doesn't start at all, before anything is changed.
decode=$(pick_decoder)
log "touch decoder: ${decode:-none}"
if [ -z "$decode" ] || [ ! -c "$TOUCH" ] || [ ! -r "$TOUCH" ]; then
    log "can't read touches from $TOUCH: not starting"
    eips 1 2 "Dashboard not started: it can't read the touchscreen." > /dev/null
    eips 1 4 "Run Probe and look at probe.txt." > /dev/null
    rm -f "$RUN/pid"; rm -rf "$RUN/lock"
    exit 1
fi

# Let the launcher close cleanly before the UI is paused.
sleep 5
save_state
# For the log: how the wireless switch stood when this run began, which is what a stop puts
# back; and how long ago the last run ended. A start a few seconds after a stop was not the
# user's doing: see CLAUDE.md on taps that the paused Kindle UI plays back.
ended=$(cat "$RUN/stopped" 2>/dev/null)
case "$ended" in ''|*[!0-9]*) ended="" ;; *) ended="; the last run ended $(($(date +%s) - ended)) s ago" ;; esac
log "wireless was $(sed -n 's/^wifi=//p' "$RUN/saved" 2>/dev/null) before this run$ended; the Kindle has been up for $(cut -d. -f1 /proc/uptime 2>/dev/null) s"
trap cleanup EXIT
trap 'exit 143' TERM INT HUP
# However this loop ends, the Kindle must get its own UI back, and there is an end it can't
# catch: when a computer takes the Kindle's USB drive, the Kindle kills whatever runs from
# that drive, this script included. So a guard runs from RAM, out of that reach, and resumes
# the UI once this process is gone. After a normal stop it only repeats what cleanup did.
cat > "$RUN/guard.sh" << 'GUARD'
while kill -0 "$1" 2>/dev/null; do sleep 2; done
killall -CONT cvm 2>/dev/null
for a in /sys/class/rtc/rtc*/wakealarm; do echo 0 > "$a"; done 2>/dev/null
lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null
GUARD
if type setsid > /dev/null 2>&1; then (cd / && setsid sh "$RUN/guard.sh" $$ > /dev/null 2>&1 < /dev/null &)
else (cd / && sh "$RUN/guard.sh" $$ > /dev/null 2>&1 < /dev/null &); fi
exec 3< "$TOUCH"  # checked above: a failed exec would end this shell
killall -STOP cvm 2>/dev/null
watch_touch &
watcher=$!; echo "$watcher" > "$RUN/touch.pid"
# Keep powerd from blanking the screen or suspending on its own timer while we are awake.
lipc-set-prop com.lab126.powerd preventScreenSaver 1 2>/dev/null
[ -n "$FRONTLIGHT" ] && lipc-set-prop com.lab126.powerd flIntensity "$FRONTLIGHT" 2>/dev/null

# One loop does all the drawing, so the touch watcher never draws over it.
# Awake, it looks for taps a few times a second; once idle on the home screen it sleeps until
# the next refresh, midnight or the morning checklist, whichever is first. The home screen
# is the tab shown at start and after IDLE seconds without a touch: the checklist ("morning")
# inside its window, when the Kindle doesn't sleep at all, and otherwise the forecast ("today").
card=0; touched=$(date +%s); due=0; stale=0; why=""; fails=0; awake_until=0
delay=$INTERVAL; backoff=$RETRY
watching=1  # someone is looking: right after Start, and after every touch
ticks=""; lastkey=""; lastat=0  # what is ticked on the checklist; the last tick and when it was on screen
won1=""; won2=""                # whose list is finished today (see wins)
power=""; power_at=0            # what the power manager last said it was doing, and when it was asked
again=3  # seconds before a second tap on the same picture counts (see the taps below)
nap="sleep 1"; type usleep > /dev/null 2>&1 && nap="usleep 300000"  # the wait between two looks for a tap
batt=$(lipc-get-prop com.lab126.powerd battLevel 2>/dev/null)
# A forecast kept in RAM from before a Stop/Start is shown at once, then refreshed.
fetched=$(cat "$RUN/fetched" 2>/dev/null)
case "$fetched" in ''|*[!0-9]*) fetched="" ;; esac
window "$(date +%s)"
view=0
if [ "$trial" -gt 0 ]; then
    # A tryout starts on today's checklist, if today is a day it shows on (even with the
    # morning over), or else on the next such day's. Ticking and unticking is what a tryout
    # is for, so the wait before a second tap on the same picture is short.
    day0=$(($(next_midnight "$started") - 86405)); view_at "$day0"; view0=$view
    all1=$(awk '!/^#/ && !seen[$4]++ { printf "%s ", $4 }' "$DIR/rewards.txt" 2>/dev/null)
    all2=$(awk '!/^#/ && !seen[$5]++ { printf "%s ", $5 }' "$DIR/rewards.txt" 2>/dev/null)
    again=1
fi
home=today
if [ "$(date +%s)" -ge "$mstart" ]; then
    home=morning
    # Ticks from before a Stop/Start in the same morning are kept ($RUN/ticks: the window's start, then the keys).
    was=""; kept=""; [ -f "$RUN/ticks" ] && read -r was kept < "$RUN/ticks"
    [ "$was" = "$mstart" ] && ticks=$kept
fi
tab=$home
# Who had finished, from before a Stop/Start on the same day.
if [ "$trial" = 0 ] && [ -f "$RUN/won" ]; then
    IFS='|' read -r wonday w1 w2 < "$RUN/won"
    o=$(utc_offset)
    [ "$wonday" = "$(( ($(date +%s) + o) / 86400 ))" ] && { won1=$w1; won2=$w2; }
fi
rm -f "$RUN"/tap.* "$RUN/zones" "$RUN/screen.key" "$RUN/refreshed"  # no screen.key: the first draw always happens
show
sync  # the log's first lines: without this they are lost if a computer takes the drive within a minute
midnight=$(next_midnight "$(date +%s)")
seen=$(date +%s); kept_awake=0; gone=0
while :; do
    now=$(date +%s); redraw=""
    # Time that passed without this loop running and without it having asked for sleep:
    # the Kindle's own power manager put it to sleep. Worth knowing, above all in the
    # checklist's window, where it must stay awake.
    [ $((now - seen)) -gt 30 ] && log "the Kindle was asleep for $((now - seen)) s, and not put to sleep by the dashboard"
    # A computer has taken the Kindle's USB drive, and with it everything this runs from:
    # nothing can be drawn and even Stop can't be read. Then the dashboard bows out by
    # itself and the Kindle shows its own USB screen. (Seen: it is not killed, it runs blind.)
    if [ -r "$DIR/render.awk" ]; then gone=0; else gone=$((gone + 1)); fi
    [ "$gone" -ge 3 ] && { log "$DIR is out of reach (a computer has the USB drive?): stopping"; exit 0; }
    # A tryout ends by giving the Kindle back, not by carrying on as a dashboard that then
    # goes to sleep and looks frozen.
    [ "$trial" -gt 0 ] && [ "$now" -ge "$trial" ] && { log "the tryout is over"; exit 0; }
    [ "$now" -ge "$mend" ] && window "$now"
    if [ "$now" -ge "$mstart" ]; then want=morning; else want=today; fi
    if [ "$want" != "$home" ]; then  # the checklist's window starts (with nothing ticked) or ends
        home=$want; tab=$want; redraw=1
        # The forecast is fetched as the checklist opens, beside this loop so that taps
        # are taken meanwhile, and not again until it closes (see below): what it shows
        # is the day's weather, which one fetch has.
        [ "$home" = morning ] && { ticks=""; fin1=0; fin2=0; won1=""; won2=""; rm -f "$RUN/ticks" "$RUN/won"; [ "$due" -lt "$mend" ] && due=$now; }
        log "home screen: $home"
    fi
    for f in "$RUN"/tap.[0-9]*; do
        [ -f "$f" ] || continue  # no taps: the pattern itself
        t=""; read -r t < "$f"; rm -f "$f"
        touched=$now; watching=1
        case "$t" in  # anything else, "-" included, only counts as activity
        tab:*[!a-z0-9]*|card:*[!0-9]*|check:*[!0-9]*) ;;
        tab:?*)  [ "${t#tab:}" != "$tab" ] && { tab=${t#tab:}; redraw=1; } ;;
        card:?*) [ "$tab" = today ] && [ "${t#card:}" != "$card" ] && { card=${t#card:}; redraw=1; } ;;
        day:next)
            # The tryout's button: on to the checklist of the next morning it shows on, and
            # after a week of them back to the first. What is ticked stays ticked, so a
            # finished list shows that day's reward straight away.
            if [ "$trial" -gt 0 ] && [ "$tab" = morning ]; then
                view_at "$viewend"
                # (Half a day short of the week: the UTC offset may be new since the start.)
                [ "$view" -ge $((view0 + 561600)) ] && view_at "$day0"
                fin1=0; complete 1 && fin1=1
                fin2=0; complete 2 && fin2=1
                wins
                redraw=1
            fi ;;
        check:?*)
            # A tick, or with a second tap its undoing. E-ink is slow: another tap on the same
            # picture before the first has had 3 s on screen ("again"; 1 s in a tryout) is
            # impatience, not a change of mind.
            k=${t#check:}
            if [ "$tab" = morning ] && { [ "$k" != "$lastkey" ] || [ $((now - lastat)) -ge "$again" ]; }; then
                case "$k" in 1*) c=1 ;; *) c=2 ;; esac
                before=""; complete "$c" && before=1
                case " $ticks " in
                *" $k "*) kept=""; for i in $ticks; do [ "$i" = "$k" ] || kept="$kept $i"; done; ticks=$kept ;;
                *) ticks="$ticks $k" ;;
                esac
                echo "$mstart$ticks" > "$RUN/ticks"
                # The tick that finishes a list is counted: see rewards.
                if [ -z "$before" ] && complete "$c"; then
                    if [ "$c" = 1 ]; then fin1=$((fin1 + 1)); else fin2=$((fin2 + 1)); fi
                fi
                wins
                lastkey=$k; lastat=$now; redraw=1
            fi ;;
        esac
    done
    if [ "$tab" != "$home" ] && [ $((now - touched)) -ge "$IDLE" ]; then tab=$home; redraw=1; fi
    # The power button (or a cover) sends the Kindle to its own sleep screen even while the
    # dashboard is up: it then takes no taps, and when it is woken again its lock picture
    # is left on the screen, with this loop none the wiser. (Most likely what the user met
    # on 2026-11-27 as a frozen checklist: the checklist stayed on the screen, and the log
    # had taps answered to the last.) So the power manager is asked every 5 s what it is
    # doing, and every change goes in the log. Back to active, the screen is drawn afresh.
    # While a checklist is up the Kindle is meant to stay on, so there it is asked to wake
    # up again, and asked every 2 s: after the button the Kindle is only a few seconds
    # from sleeping for good, when this loop sleeps with it.
    every=5; [ "$home" = morning ] && every=2
    if [ $((now - power_at)) -ge "$every" ]; then
        power_at=$now; pw=$(power_state)
        if [ "$pw" != "$power" ]; then
            log "power: ${power:-not asked yet} -> ${pw:-no answer}"
            case "$pw" in
            '') ;;
            [Aa]ctive*) [ -n "$power" ] && { rm -f "$RUN/screen.key"; redraw=1; } ;;
            *)  if [ "$home" = morning ]; then
                    lipc-set-prop com.lab126.powerd wakeUp 1 2>/dev/null
                    log "a checklist is up: asked the Kindle to wake up"
                fi ;;
            esac
            power=$pw
        fi
    fi
    # Time for the forecast. Fetching takes as long as Wi-Fi takes to come up: 10 to 20 s
    # as a rule, a minute when it doesn't, and this loop takes no taps while it waits. On
    # the forecast nobody is waiting. With the checklist up somebody is (seen: a tryout that
    # took no taps for its first minute), so there the fetch runs beside the loop, which
    # picks its result up from $RUN/refreshed when it is there.
    if [ "$now" -ge "$due" ] && [ -z "$fetcher" ]; then
        if [ "$home" = morning ]; then
            rm -f "$RUN/refreshed"
            (
                trap - EXIT TERM INT HUP
                refresh
                echo "$stale|$fetched|$batt|$why" > "$RUN/refreshed.new" && mv -f "$RUN/refreshed.new" "$RUN/refreshed"
            ) &
            fetcher=$!; fetch_at=$now
        else
            refresh
            after_refresh
        fi
    fi
    if [ -n "$fetcher" ]; then
        alive=1; kill -0 "$fetcher" 2>/dev/null || alive=""  # asked first: a result written just now still counts
        if [ -f "$RUN/refreshed" ]; then
            IFS='|' read -r stale fetched batt why < "$RUN/refreshed"
            rm -f "$RUN/refreshed"; fetcher=""
            after_refresh
        elif [ -z "$alive" ] || [ $((now - fetch_at)) -gt $((WIFI_WAIT + 90)) ]; then  # gone, or hanging, without a result
            kill "$fetcher" 2>/dev/null
            stale=1; why="broke"; fetcher=""
            after_refresh
        fi
    fi
    # A new date, no Wi-Fi needed. And nobody has finished anything on the new day.
    if [ "$now" -ge "$midnight" ]; then midnight=$(next_midnight "$now"); won1=""; won2=""; rm -f "$RUN/won"; redraw=1; fi
    [ -n "$redraw" ] && show
    now=$(date +%s); seen=$now
    [ "$lastat" -gt 0 ] && [ -n "$redraw" ] && lastat=$now  # the 3 s count from when the tick is on screen
    # Awake for the whole window: told to the power manager again every 5 minutes, in case
    # it forgets over the night's sleeps what it was told at Start.
    if [ "$home" = morning ] && [ $((now - kept_awake)) -ge 300 ]; then
        lipc-set-prop com.lab126.powerd preventScreenSaver 1 2>/dev/null; kept_awake=$now
        # And a line on how the Kindle is doing, put on flash at once: on 2026-11-27 it
        # restarted in mid-checklist, half a minute after a tap that was still answered,
        # and the log had nothing to say about the minutes before.
        log "awake: load $(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null), $(sed -n 's/^MemFree: *//p' /proc/meminfo 2>/dev/null) free, $(ls /proc 2>/dev/null | grep -c '^[0-9]') processes"
        sync
    fi
    # The IDLE seconds count from when the screen someone asked for is up, not from the tap
    # or from Start: fetching and drawing take longer than IDLE on the device.
    if [ -n "$watching" ]; then touched=$now; watching=""; fi
    if [ "$SLEEP" = 1 ] && [ "$home" != morning ] && [ -z "$fetcher" ] && [ "$now" -ge "$awake_until" ] && [ "$tab" = "$home" ] && [ $((now - touched)) -ge "$IDLE" ]; then
        wake=$due; [ "$midnight" -lt "$wake" ] && wake=$midnight
        [ "$mstart" -lt "$wake" ] && wake=$mstart
        suspend_until "$wake"
        seen=$(date +%s)
    else
        $nap
    fi
done
