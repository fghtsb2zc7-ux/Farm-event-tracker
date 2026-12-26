#!/bin/bash
# A second copy of the newest backups, on another drive, in case the ServerBackup drive fails.
# backup.sh runs this last, every night. It's encrypted with the same password as the main backup.
#   bash homeserver/backup/second-copy.sh           copy now
#
# The drive is smaller, so it gets tonight's backups and keeps 7 daily, 4 weekly and 3 monthly,
# plus the one-off archives listed below. Older history is only on ServerBackup.
set -uo pipefail

SERVER_DATA="${SERVER_DATA:-$HOME/ServerData}"
SECOND="${SECOND_DRIVE:-/Volumes/SecondBackup}"; FULL_PERCENT=85
export RESTIC_FROM_REPOSITORY="${RESTIC_REPOSITORY:-${BACKUP_DRIVE:-/Volumes/ServerBackup}/restic}"
export RESTIC_FROM_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-$SERVER_DATA/secrets/restic-password}"
export RESTIC_PASSWORD_FILE="$RESTIC_FROM_PASSWORD_FILE" RESTIC_REPOSITORY="$SECOND/restic"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
ONE_OFFS="from-time-machine-2026-12-11 old-windows-drive"
PROBLEMS=0
problem() { echo "PROBLEM: $*"; PROBLEMS=1; }

mount | grep -q " on $SECOND (" || { echo "PROBLEM: the SecondBackup drive isn't plugged in"; exit 1; }
if [[ ! -f "$RESTIC_REPOSITORY/config" ]]; then
  restic init --quiet --copy-chunker-params || { echo "PROBLEM: couldn't set up the second backup"; exit 1; }
fi

for TAG in nightly vault mac $ONE_OFFS; do
  OUT="$(restic copy --quiet --retry-lock 10m --tag "$TAG" latest 2>&1)" || { echo "$OUT"; problem "couldn't copy the newest '$TAG' backup"; }
done

restic forget --quiet --retry-lock 10m --tag nightly --tag vault --tag mac --group-by host,tags \
  --keep-daily 7 --keep-weekly 4 --keep-monthly 3 --prune || problem "couldn't clear out old copies"

if [[ "$(date +%u)" == 7 || "${BACKUP_CHECK:-}" == 1 ]]; then
  if OUT="$(restic check --read-data-subset=5% 2>&1)"; then echo "Weekly check of the second copy: OK"
  else echo "$OUT"; problem "the weekly check of the second copy failed"; fi
fi

USED="$(df -P "$SECOND" | awk 'NR==2 {gsub("%","",$5); print $5}')"
(( ${USED:-0} > FULL_PERCENT )) && problem "the SecondBackup drive is ${USED}% full"
[[ $PROBLEMS == 0 ]] && echo "Second copy done. SecondBackup drive is ${USED:-?}% full."
exit $PROBLEMS
