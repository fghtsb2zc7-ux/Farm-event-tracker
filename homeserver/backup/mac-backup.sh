#!/bin/bash
# The rest of this Mac, into the same encrypted backup: files, settings, apps, and what lives inside Docker.
# backup.sh runs this every night after the apps' data. It replaced Time Machine in December 2026.
#   bash homeserver/backup/mac-backup.sh            back up now
#
# It reads from a snapshot of the disk, so every file, databases included, is from the same moment.
# Not in it: caches, the Trash, files that are only in iCloud (it logs how many), Docker's disk image (its data is
# copied out below; images can be downloaded or built again), and system files only macOS can read.
set -uo pipefail

SERVER_DATA="${SERVER_DATA:-$HOME/ServerData}"
export RESTIC_REPOSITORY="${RESTIC_REPOSITORY:-${BACKUP_DRIVE:-/Volumes/ServerBackup}/restic}"
export RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-$SERVER_DATA/secrets/restic-password}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
DUMPS="$SERVER_DATA/dumps"; SNAP="$HOME/AppHub/mac-snapshot"; STAMP=""; PROBLEMS=0
problem() { echo "PROBLEM: $*"; PROBLEMS=1; }

cleanup() {
  mount | grep -q " on $SNAP " && { umount "$SNAP" || diskutil unmount force "$SNAP"; } >/dev/null 2>&1
  [[ -n "$STAMP" ]] && tmutil deletelocalsnapshots "$STAMP" >/dev/null 2>&1
}
trap cleanup EXIT
umask 077
mkdir -p "$DUMPS" "$SNAP"
cleanup

# ---- Copy data out of Docker ---------------------------------------------------------------------
if docker info >/dev/null 2>&1; then
  if docker ps --format '{{.Names}}' | grep -qx staging-db-1; then
    if docker exec staging-db-1 sh -c 'pg_dumpall --clean --if-exists -U "${POSTGRES_USER:-postgres}"' | gzip > "$DUMPS/staging-db.sql.gz.tmp"; then
      mv "$DUMPS/staging-db.sql.gz.tmp" "$DUMPS/staging-db.sql.gz"
    else rm -f "$DUMPS/staging-db.sql.gz.tmp"; problem "couldn't copy the staging database"; fi
  fi
  # Every other named volume, except caches. staging_db-data is the database copied above.
  VOLS="$(docker volume ls -q | grep -vE '^[0-9a-f]{64}$|cache|^staging_db-data$' | xargs)"
  if [[ -n "$VOLS" ]]; then
    if colima ssh -- sudo tar -C /var/lib/docker/volumes -cf - $VOLS > "$DUMPS/docker-volumes.tar.tmp"; then
      mv "$DUMPS/docker-volumes.tar.tmp" "$DUMPS/docker-volumes.tar"
    else rm -f "$DUMPS/docker-volumes.tar.tmp"; problem "couldn't copy the Docker volumes: $VOLS"; fi
  fi
else problem "Docker isn't running, so its data wasn't copied"; fi

# ---- Back up from a snapshot ---------------------------------------------------------------------
STAMP="$(tmutil localsnapshot 2>&1 | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}' | tail -1)"
[[ -n "$STAMP" ]] || { echo "PROBLEM: couldn't make a snapshot of the disk"; exit 1; }
mount_apfs -o ro,nobrowse -s "com.apple.TimeMachine.$STAMP.local" /System/Volumes/Data "$SNAP" ||
  { echo "PROBLEM: couldn't open the snapshot"; exit 1; }

H="$SNAP$HOME"
OUT="$(restic backup --retry-lock 10m --no-scan --quiet --tag mac --exclude-cloud-files \
  --exclude "$H/.colima" --exclude "$H/.Trash" --exclude "$H/Library/Caches" --exclude "$SNAP/Library/Caches" \
  --exclude "$H/Library/Mobile Documents" --exclude "$H/Library/CloudStorage" --exclude "$H/AppHub/mac-snapshot" \
  "$SNAP/Users" "$SNAP/Applications" "$SNAP/Library" "$SNAP/opt" "$SNAP/usr/local" "$SNAP/private/etc" 2>&1)"
RC=$?
UNREAD="$(echo "$OUT" | grep -E 'operation not permitted|permission denied' | sed "s#$SNAP##g")"
OTHER="$(echo "$OUT" | grep -vE 'operation not permitted|permission denied|^Warning: at least one source file could not be read|^$')"
[[ -n "$UNREAD" ]] && { echo "Only macOS can read these, so they aren't in it:"; echo "$UNREAD" | sed 's/^/    /' | head -40; }
[[ -n "$OTHER" ]] && echo "$OTHER"
# 3 means some files couldn't be read. That's expected for macOS's own files, never for the home folder.
if [[ $RC != 0 && $RC != 3 ]]; then echo "PROBLEM: the backup failed (restic $RC)"; exit 1; fi
CLOUD="$(find "$HOME/Desktop" "$HOME/Documents" "$HOME/Downloads" "$HOME/Pictures" "$HOME/Movies" "$HOME/Music" -type f -flags +dataless 2>/dev/null | wc -l | xargs)"
[[ "$CLOUD" == 0 ]] || echo "$CLOUD files are only in iCloud, not on this Mac, so they aren't in this backup."
echo "$UNREAD" | grep -vE '/FileProvider/|/Group Containers/group\.com\.apple\.' | grep -q "$HOME" && problem "some files in the home folder couldn't be read"
[[ $RC == 3 && -z "$UNREAD" ]] && problem "some files couldn't be read"

restic forget --quiet --retry-lock 10m --tag mac --group-by host,tags --keep-daily 14 --keep-weekly 8 --keep-monthly 12 || problem "couldn't clear out old copies"
[[ $PROBLEMS == 0 ]] && echo "Backed up the rest of this Mac."
exit $PROBLEMS
