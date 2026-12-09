#!/bin/bash
# Saves the Film Lab Tracker site's read-only GitHub token for the labtracker stack.
# Run on the Mac mini:  bash ~/Farm-event-tracker/homeserver/scripts/save-labtracker-token.sh
# The token is not shown while you paste it, and the file is readable only by you.
set -euo pipefail
DIR="$HOME/ServerData/secrets/labtracker-site"
mkdir -p "$DIR"; chmod 700 "$DIR"
umask 077
read -rsp "Paste the token, then press Return: " T; echo
[[ -n "$T" ]] || { echo "Nothing pasted, nothing saved."; exit 1; }
printf 'LABTRACKER_SITE_TOKEN=%s\n' "$T" > "$DIR/token.env"
unset T
echo "Saved to ~/ServerData/secrets/labtracker-site/token.env"
