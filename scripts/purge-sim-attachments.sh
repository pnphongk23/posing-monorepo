#!/usr/bin/env bash
# Usage: purge-sim-attachments.sh <simulator-udid>
# Deletes XCTest attachment files older than 10 minutes from ONE simulator. Only files below
# `<device>/data/Containers/Data/InternalDaemon/*/Attachments` are candidates: never Media, Photos, app data,
# another simulator, and never an erase. Files younger than 10 minutes are left alone (a run may still be writing).
# SIM_DEVICES_DIR overrides the CoreSimulator devices directory (tests only). Never fails the caller.
set -u
udid=${1:-}
case "$udid" in ""|*/*|*..*) echo "purge-sim-attachments: refusing udid '$udid'" >&2; exit 0 ;; esac
devices=${SIM_DEVICES_DIR:-$HOME/Library/Developer/CoreSimulator/Devices}
for dir in "$devices/$udid/data/Containers/Data/InternalDaemon/"*/Attachments; do
  [ -d "$dir" ] && [ "$(basename "$dir")" = Attachments ] || continue
  find "$dir" -type f -mmin +10 -delete 2>/dev/null || true
done
exit 0
