# Scan Notes 0.9.0: start one transfer worker (stock rclone, "rclone rcd"). POSIX sh.
# Used by transfer-pro, transfer-regular and transfer-lan in docker-compose.prod.yml, mounted
# read-only at /rcd.sh. Each worker is a small web server that runs rclone commands when Scan
# Notes asks. It listens only on its own private Docker network (RC_ADDR).
# - /rc/pass: a random password, made on the first start (64 hex characters, readable only by
#   this user). Scan Notes reads the same file (mounted read-only) to call the worker.
# - /config/rclone.conf: written only by rclone's config/create, when an admin saves the R2 key
#   or a station in Admin -> Transfers.
# The password goes to rclone through its environment, not the command line.
# --rc-job-expire-duration 24h: rclone forgets a finished job after 1 minute by default. Scan
# Notes checks its jobs once a minute and a busy minute can run late, so a finished upload,
# zip or check would look lost and be done again from the start. 24 hours keeps them.
# RC_PASS_FILE, RCLONE_CONFIG and RCLONE_BIN can be changed for the test bench only.
set -eu
umask 077
: "${RC_ADDR:?RC_ADDR must be set, for example 172.30.90.11:5572}"
RC_PASS_FILE="${RC_PASS_FILE:-/rc/pass}"
RCLONE_CONFIG="${RCLONE_CONFIG:-/config/rclone.conf}"
[ -s "$RC_PASS_FILE" ] || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$RC_PASS_FILE"
RCLONE_RC_PASS="$(cat "$RC_PASS_FILE")"
case "$RCLONE_RC_PASS" in
  *[!0-9a-f]* | "") echo "rcd.sh: $RC_PASS_FILE is not a password this script made. Delete it and restart." >&2; exit 1 ;;
esac
[ "${#RCLONE_RC_PASS}" -eq 64 ] || { echo "rcd.sh: $RC_PASS_FILE has the wrong length. Delete it and restart." >&2; exit 1; }
export RCLONE_RC_PASS RCLONE_CONFIG
exec "${RCLONE_BIN:-rclone}" rcd --rc-addr "$RC_ADDR" --rc-user sn \
  --config "$RCLONE_CONFIG" --transfers 1 --checkers 4 --retries 1 --low-level-retries 20 \
  --contimeout 30s --timeout 5m --stats 10s --s3-no-check-bucket --s3-chunk-size 32M --s3-upload-concurrency 2 \
  --rc-job-expire-duration 24h
