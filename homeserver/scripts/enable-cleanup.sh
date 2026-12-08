#!/bin/bash
# Turns on the monthly disk cleanup (1st of the month, 4:30 am). Run once on the Mac mini:
#   bash homeserver/scripts/enable-cleanup.sh
# Status and last run: --status     Turn it off: --off
# What it removes: see the top of homeserver/scripts/cleanup.sh

set -euo pipefail

AGENT="ca.fehrgrownfarms.cleanup"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
PLIST="$HOME/Library/LaunchAgents/$AGENT.plist"
source "$REPO/scripts/mac/apps.sh"
LOG="$HUB_DIR/logs/cleanup.log"

case "${1:-}" in
  --off)
    launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
    rm -f "$PLIST"
    echo "The monthly cleanup is off. Run it by hand with: bash homeserver/scripts/cleanup.sh"
    exit 0 ;;
  --status)
    if launchctl print "gui/$(id -u)/$AGENT" >/dev/null 2>&1; then echo "Monthly cleanup: on (1st, 4:30 am)"; else echo "Monthly cleanup: off"; fi
    tail -n 15 "$LOG" 2>/dev/null | sed 's/^/  /' || echo "  no runs yet"
    exit 0 ;;
esac

mkdir -p "$HOME/Library/LaunchAgents" "$HUB_DIR/logs"
cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$AGENT</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$REPO/homeserver/scripts/cleanup.sh</string></array>
  <key>StartCalendarInterval</key>
  <dict><key>Day</key><integer>1</integer><key>Hour</key><integer>4</integer><key>Minute</key><integer>30</integer></dict>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLISTEOF
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo "The monthly cleanup is on: the 1st of every month at 4:30 am."
echo "History: ${LOG/#$HOME/~}    Check on it: bash homeserver/scripts/enable-cleanup.sh --status"
