#!/bin/bash
# Monthly disk cleanup for the Mac mini server (1st of the month, 4:30 am; turned on by enable-cleanup.sh).
# It only removes things that are rebuilt or re-downloaded on demand, plus old copies:
#   - Docker build cache older than a week, and dangling (untagged, unused) images
#   - app images: keeps the 2 newest versions of scan-notes / scan-notes-nasmount (and any in use)
#   - trims the Colima disk so freed space goes back to the Mac
#   - Homebrew downloads older than 30 days, Go build cache, unused pnpm store entries
#   - Scan Notes "before…" safety zips: keeps the newest 2 (PocketBase keeps its own nightly ones: 7)
# It never touches app data, photos, secrets, restic backups or images that are running.
# Run by hand:  bash homeserver/scripts/cleanup.sh

set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

free_gb() { df -g /System/Volumes/Data | awk 'NR==2{print $4}'; }
echo "=== $(date '+%Y-%m-%d %H:%M') cleanup start, free: $(free_gb) GB"

if docker info >/dev/null 2>&1; then
  docker builder prune -af --filter until=168h 2>&1 | tail -1 | sed 's/^/  build cache: /'
  docker image prune -f 2>&1 | tail -1 | sed 's/^/  dangling images: /'
  for repo in scan-notes scan-notes-nasmount; do
    # newest first; skip the 2 newest; docker refuses to remove an image a container uses
    docker images "$repo" --format '{{.CreatedAt}}\t{{.Repository}}:{{.Tag}}' | sort -r | tail -n +3 | cut -f2 |
      while read -r img; do docker rmi "$img" >/dev/null 2>&1 && echo "  removed image $img"; done
  done
  command -v colima >/dev/null && colima ssh -- sudo fstrim -a >/dev/null 2>&1 && echo "  trimmed the Colima disk"
else
  echo "  Docker isn't running; skipped the Docker part"
fi

brew cleanup --prune=30 >/dev/null 2>&1 && echo "  brew cleanup done"
command -v go >/dev/null && go clean -cache >/dev/null 2>&1 && echo "  Go build cache cleared"
command -v pnpm >/dev/null && pnpm store prune >/dev/null 2>&1 && echo "  pnpm store pruned"

B="$HOME/ServerData/scannotes/data/backups"
if [[ -d "$B" ]]; then
  ls -t "$B"/before*.zip 2>/dev/null | tail -n +3 | while read -r z; do
    rm -f "$z" "$z.attrs" && echo "  removed old safety zip $(basename "$z")"
  done
fi

echo "=== $(date '+%Y-%m-%d %H:%M') cleanup done, free: $(free_gb) GB"
