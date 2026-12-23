#!/bin/sh
#
# Sarvkrit's update check, and deliberately not part of the app.
#
# The app itself talks to the network only for the AI actions, with a service you set up. This
# launchd job is the one other thing that does: it is described in Contents/Library/LaunchAgents/,
# and you can switch it off in System Settings -> General -> Login Items -> Allow in the Background.
#
# It makes one request a day, to sarvkrit.com, asking what the newest release is, and drops the
# answer in a file. If you allow the anonymous count, the same request also says: Sarvkrit's version,
# the macOS version, Apple silicon or Intel, and whether it is this Mac's first count this month.
# That is all of it: no account, no token, no identifier of any kind. If sarvkrit.com can't answer,
# it asks GitHub instead, and tells GitHub none of that.
#
# Nothing here parses JSON. `jq` only ships from macOS 15 and this app supports 14.4, and
# /usr/bin/python3 on a stock Mac is a shim that can prompt to install Xcode. So the response is
# written to disk verbatim and Swift's JSONDecoder does the reading.
#
#   check-for-update.sh [--force]
#
set -eu

DIR="${SARVKRIT_UPDATE_DIR:-$HOME/Library/Application Support/Sarvkrit}"
if [ -n "${SARVKRIT_UPDATE_URL:-}" ]; then   # tests, which must never reach the real ones
  URL="$SARVKRIT_UPDATE_URL"
  FALLBACK="${SARVKRIT_UPDATE_FALLBACK_URL:-}"
else
  URL="https://sarvkrit.com/latest-release"
  FALLBACK="https://api.github.com/repos/sadana-psylief/Sarvkrit/releases/latest"
fi
OUT="$DIR/latest-release.json"
FAIL="$DIR/update-check-failed"

## The app keeps COUNT there only while you allow the count, and refreshes it hourly while it is
## open. DAY is the last day this Mac was counted (UTC). It stays here and is never sent.
COUNT="$DIR/usage-count"
DAY="$DIR/usage-count-day"
COUNT_AGE=86400 # 1 day: older means Sarvkrit hasn't been open, so this Mac isn't using it

## Two clocks on purpose. A good answer is worth 20 hours, but a *failure* is only worth one:
## otherwise a laptop that happened to be shut when the job fired would wait almost a full day
## after coming back online. launchd fires this every 6 hours; these are what make it fetch once.
MIN_AGE=72000   # 20h
FAIL_AGE=3600   # 1h

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

log() { logger -t sarvkrit-update "$1"; }

## BSD stat, not GNU: `stat -c` does not exist here. A missing file reads as ancient so the
## callers below don't each need their own existence check.
age() {
  [ -f "$1" ] || { echo 999999999; return; }
  echo $(( $(date +%s) - $(stat -f %m "$1") ))
}

mkdir -p "$DIR"

if [ "$FORCE" -eq 0 ]; then
  [ "$(age "$OUT")"  -lt "$MIN_AGE"  ] && { log "skipped: checked recently"; exit 0; }
  [ "$(age "$FAIL")" -lt "$FAIL_AGE" ] && { log "skipped: failed recently"; exit 0; }
fi

## mktemp inside the destination directory, so the mv below is a rename within one filesystem and
## therefore atomic. The app reads this file on every menu bar open; it must never see a partial one.
TMP="$(mktemp "$DIR/.latest-release.XXXXXX")"
trap 'rm -f "$TMP"' EXIT INT TERM

## Once a day at most, "Check Now" included.
TODAY="$(date -u +%Y-%m-%d)"
LAST="$(head -c 10 "$DAY" 2>/dev/null || true)"
FIELDS=""
if [ "$(age "$COUNT")" -lt "$COUNT_AGE" ] && [ "$LAST" != "$TODAY" ]; then
  FIRST=yes
  [ "${LAST%-*}" = "${TODAY%-*}" ] && FIRST=no
  FIELDS="$(head -c 200 "$COUNT")&first_this_month=$FIRST"
fi

## --max-filesize refuses an oversized response rather than truncating it. Truncating would leave
## invalid JSON that every later read logs a decode failure for, forever; refusing leaves the last
## good answer in place. 403/429 from the unauthenticated rate limit lands in the same failure
## path, which is right — one call a day only ever hits that behind a shared NAT.
##
## The only validation is: did we get JSON at all? Enough to reject a captive portal's login page or
## a proxy interstitial, so those never replace a good answer.
fetch() {
  curl -fsSL \
      --max-time 20 --connect-timeout 10 --max-filesize 262144 \
      -A Sarvkrit -o "$TMP" "$@" \
    && [ -s "$TMP" ] && [ "$(head -c 1 "$TMP")" = "{" ]
}

## No --retry on the first: a count that arrived but whose answer got lost would be sent twice.
## --data-raw, because --data would read a file if the value began with an @.
if fetch ${FIELDS:+--data-raw "$FIELDS"} "$URL"; then
  [ -z "$FIELDS" ] || echo "$TODAY" > "$DAY"
elif [ -n "$FALLBACK" ] && fetch --retry 2 --retry-max-time 30 \
      -H "Accept: application/vnd.github+json" \
      -H "X-GitHub-Api-Version: 2022-11-28" "$FALLBACK"; then
  log "sarvkrit.com did not answer; asked GitHub"
else
  log "check failed: could not fetch the release feed"
  : > "$FAIL"          # never touch a good OUT — a stale answer beats no answer
  exit 0               # exit 0 so launchd doesn't back the job off and eventually stop it
fi

mv -f "$TMP" "$OUT"
trap - EXIT INT TERM
rm -f "$FAIL"
log "wrote $OUT"
