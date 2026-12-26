#!/bin/bash
# Starts, stops and checks the Docker stacks in homeserver/stacks/ (one folder per stack).
#   bash homeserver/scripts/stack.sh up <stack>        start it (or restart with new settings)
#   bash homeserver/scripts/stack.sh down <stack>      stop it (its data in ~/ServerData stays)
#   bash homeserver/scripts/stack.sh status [<stack>]  what's running
#   bash homeserver/scripts/stack.sh logs <stack>      its recent log
#   bash homeserver/scripts/stack.sh restart <stack> [<service>...]   restart without changing anything
#   bash homeserver/scripts/stack.sh update <stack>    newer images, with automatic roll back (update.sh)
# <stack> can be "all". "boot" starts Colima and then every stack not in NOT_AT_BOOT (the login job runs this).

set -euo pipefail

HS="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
export SERVERDATA="${SERVERDATA:-$HOME/ServerData}"
TS_KEY_FILE="$SERVERDATA/secrets/ts-authkey"

# Turned off in December 2026. "boot" leaves these stopped; "up <stack>" still starts them.
NOT_AT_BOOT="photos paper"
# Scan Notes is retired, but its stack holds the Cloudflare tunnel for labtracker.kieranfehr.com.
# "up scannotes" (also used by the watchdog) starts only this. Empty it to start all of Scan Notes.
SCANNOTES_ONLY="cloudflared"

usage() { sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

all_stacks() {
  local d
  for d in "$HS"/stacks/*/; do [[ -f "$d/compose.yaml" ]] && basename "$d"; done
  return 0
}

# Runs docker compose for one stack. Its optional .env (settings) sits next to its compose.yaml.
compose() {
  local s="$1"; shift
  docker compose --project-directory "$HS/stacks/$s" -f "$HS/stacks/$s/compose.yaml" -p "$s" "$@"
}

# The Docker machine only sees ~/ServerData, so each stack's config/ folder is copied there first.
# The Tailscale key is read from its file into memory, never written into the repo.
prepare() {
  local s="$1"
  [[ -f "$HS/stacks/$s/compose.yaml" ]] || { echo "There's no stack called '$s'. Stacks: $(all_stacks | xargs)"; exit 1; }
  export STACK_CONFIG="$SERVERDATA/stacks/$s/config"
  mkdir -p "$STACK_CONFIG"
  if [[ -d "$HS/stacks/$s/config" ]]; then cp -R "$HS/stacks/$s/config/." "$STACK_CONFIG/"; fi
  if grep -q 'TS_AUTHKEY' "$HS/stacks/$s/compose.yaml"; then
    [[ -s "$TS_KEY_FILE" ]] || { echo "The Tailscale key is missing: ${TS_KEY_FILE/#$HOME/~}. See homeserver/README.md."; exit 1; }
    TS_AUTHKEY="$(tr -d '[:space:]' < "$TS_KEY_FILE")"; export TS_AUTHKEY
  fi
}

docker_ready() { docker info >/dev/null 2>&1; }

# Public websites and the Cloudflare tunnel meet on one shared network, "tunnel_sites". It is
# "internal" (no way out to the internet) and holds only the tunnel and the sites' web servers,
# never an app's own network. Made here so any stack that uses it can start first.
ensure_shared_networks() {
  if grep -q 'tunnel_sites' "$HS/stacks/$1/compose.yaml" && ! docker network inspect tunnel_sites >/dev/null 2>&1; then
    docker network create --internal tunnel_sites >/dev/null && echo "Made the shared network tunnel_sites."
  fi
}

# Starts a stack; one with no services yet (only examples) just has anything left over stopped.
start_stack() {
  if [[ -z "$(compose "$1" config --services 2>/dev/null)" ]]; then
    compose "$1" down --remove-orphans 2>/dev/null || true
    echo "$1 has no services yet."
  elif [[ "$1" == scannotes && -n "$SCANNOTES_ONLY" ]]; then
    compose "$1" up -d --no-deps "$SCANNOTES_ONLY"
  else
    compose "$1" up -d --remove-orphans
  fi
}

need_docker() {
  docker_ready || { echo "Docker isn't running. Start it with: colima start"; exit 1; }
}

# "all" or one stack name -> the list to work on
targets() { if [[ "$1" == all ]]; then all_stacks; else echo "$1"; fi; }

CMD="${1:-}"; STACK="${2:-}"
case "$CMD" in
  up)
    [[ -n "$STACK" ]] || usage; need_docker
    for s in $(targets "$STACK"); do
      echo "Starting $s..."; prepare "$s"; ensure_shared_networks "$s"; start_stack "$s"
    done ;;
  down)
    [[ -n "$STACK" ]] || usage; need_docker
    for s in $(targets "$STACK"); do
      echo "Stopping $s (its data stays in ~/ServerData)..."; prepare "$s"; compose "$s" down
    done ;;
  status)
    if ! docker_ready; then echo "Docker: not running (colima status: $(colima status 2>&1 | tail -n 1))"; exit 1; fi
    echo "Docker: running"
    for s in $(targets "${STACK:-all}"); do
      echo; echo "== $s"; prepare "$s" >/dev/null; compose "$s" ps --format 'table {{.Service}}\t{{.Status}}\t{{.Image}}'
    done ;;
  logs)
    [[ -n "$STACK" ]] || usage; need_docker; prepare "$STACK"; shift 2
    compose "$STACK" logs --tail 200 "$@" ;;
  restart)
    [[ -n "$STACK" ]] || usage; need_docker; prepare "$STACK"; shift 2
    compose "$STACK" restart "$@" ;;
  update)
    [[ -n "$STACK" ]] || usage
    exec bash "$HS/scripts/update.sh" "$STACK" ;;
  boot)
    echo "$(date '+%Y-%m-%d %H:%M:%S')  Starting Docker (Colima)..."
    docker_ready || colima start
    for _ in $(seq 1 60); do docker_ready && break; sleep 2; done
    need_docker
    for s in $(all_stacks); do
      if [[ " $NOT_AT_BOOT " == *" $s "* ]]; then echo "$(date '+%Y-%m-%d %H:%M:%S')  Skipping $s (NOT_AT_BOOT)"; continue; fi
      echo "$(date '+%Y-%m-%d %H:%M:%S')  Starting $s"
      ( prepare "$s" && start_stack "$s" ) || echo "$(date '+%Y-%m-%d %H:%M:%S')  Problem: $s didn't start"
    done
    echo "$(date '+%Y-%m-%d %H:%M:%S')  Done." ;;
  *) usage ;;
esac
