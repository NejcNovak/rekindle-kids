#!/bin/sh
# "on": start the dashboard by itself after every boot. "off": don't, and remove the boot job.
# The boot job lives in /etc/upstart and only acts while the autostart flag file exists.
DIR=/mnt/us/extensions/dashboard
JOB=/etc/upstart/dashboard.conf
if [ "$1" = on ]; then
    if ! cmp -s "$DIR/dashboard.conf" "$JOB"; then
        mntroot rw && cp "$DIR/dashboard.conf" "$JOB"
        mntroot ro
    fi
    if [ -f "$JOB" ]; then
        touch "$DIR/autostart"
        msg="Autostart on: dashboard starts 90 s after each boot."
    else
        msg="Autostart FAILED: could not install the boot job."
    fi
else
    rm -f "$DIR/autostart"
    if [ -f "$JOB" ]; then
        mntroot rw && rm -f "$JOB"
        mntroot ro
    fi
    msg="Autostart off."
fi
eips 0 38 "$msg"
