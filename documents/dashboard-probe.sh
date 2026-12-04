#!/bin/sh
# Name: Dashboard - Probe
# Author: Dashboard
# DontUseFBInk
# Launcher for the weather dashboard in /mnt/us/extensions/dashboard (see CLAUDE.md).
nohup sh /mnt/us/extensions/dashboard/probe.sh > /dev/null 2>&1 &
