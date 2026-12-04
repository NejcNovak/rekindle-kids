# Shared by loop.sh and stop.sh: settings, where files live, and how to hand the Kindle back.
DIR=${DASH_DIR:-/mnt/us/extensions/dashboard}
. "$DIR/config.sh"
# The household's own settings, if there are any: they replace the examples in config.sh.
[ -f "$DIR/config.local.sh" ] && . "$DIR/config.local.sh"

# Everything written while running (forecast, screen, taps, pids) goes to RAM, not to the
# Kindle's flash. It survives suspend and is gone after a reboot.
RUN=${DASH_RUN:-/tmp/dashboard}
mkdir -p "$RUN" 2>/dev/null || { RUN="$DIR/run"; mkdir -p "$RUN"; }

# The Wi-Fi and front-light state from before the dashboard started. On flash on purpose:
# after a reboot in mid-run it still holds the real originals. And a copy in RAM, for a stop
# while a computer has the Kindle's USB drive and the flash can't be read.
SAVED="$DIR/saved"

save_state() {
    if [ ! -f "$SAVED" ]; then  # one left by a run that was cut short holds the originals: kept
        {
            echo "wifi=$(lipc-get-prop com.lab126.cmd wirelessEnable 2>/dev/null)"
            [ -n "$FRONTLIGHT" ] && echo "light=$(lipc-get-prop com.lab126.powerd flIntensity 2>/dev/null)"
        } > "$SAVED"
    fi
    cp "$SAVED" "$RUN/saved" 2>/dev/null
    rm -f "$RUN/restored"
}

# Undoes everything the dashboard changes on the Kindle. Safe to run twice, and when
# nothing was changed: without a saved state it leaves Wi-Fi and the light alone.
restore() {
    killall -CONT cvm 2>/dev/null
    for a in /sys/class/rtc/rtc*/wakealarm; do echo 0 > "$a"; done 2>/dev/null
    lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
    # Already put back from the copy in RAM, when the one on flash couldn't be reached to be
    # removed: it is stale now, not to be applied again.
    [ -f "$RUN/restored" ] && { rm -f "$SAVED" "$RUN/restored"; return 0; }
    from=$SAVED; [ -f "$from" ] || from="$RUN/saved"
    [ -f "$from" ] || return 0
    w=$(sed -n 's/^wifi=//p' "$from"); l=$(sed -n 's/^light=//p' "$from")
    [ "$from" = "$SAVED" ] || : > "$RUN/restored"
    rm -f "$SAVED" "$RUN/saved" 2>/dev/null
    case "$w" in 0|1) lipc-set-prop com.lab126.cmd wirelessEnable "$w" 2>/dev/null ;; esac
    case "$l" in ''|*[!0-9]*) ;; *) lipc-set-prop com.lab126.powerd flIntensity "$l" 2>/dev/null ;; esac
    return 0
}

go_home() { lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null; }
