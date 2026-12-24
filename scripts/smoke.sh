#!/usr/bin/env bash
# Check a running site: smoke.sh [build]. With a build, waits for that one to be live. Only reads: no player or race is made.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

site="${SITE:-https://circvs.openshark.com}"
old="${OLD_SITE-https://circvs.fly.dev}"
build="${1:-}"
failed=0

ok() { echo "  ok    $1"; }
bad() { echo "  FAIL  $1" >&2; failed=1; }
get() { curl -sS --max-time 15 "$@" 2>&1; }

want="ok $(cat VERSION)"
[[ -n "$build" ]] && want="$want ($build)"
echo "Checking $site"
for try in {1..12}; do
  health="$(get "$site/health")"
  [[ "$health" == "$want"* ]] && break
  [[ "$try" == 12 ]] || sleep "${WAIT:-5}"
done
if [[ "$health" == "$want"* ]]; then ok "/health: $health"; else bad "/health says '$health', expected '$want'"; fi

for path in /lobby /rules /about /news /screenshots /feedback /colophon /js/main.js /css/style.css /api/version /api/health /api/tracks /api/lobby /api/seasons; do
  code="$(get -o /dev/null -w '%{http_code}' "$site$path")"
  if [[ "$code" == 200 ]]; then ok "$path"; else bad "$path answered $code"; fi
done

headers="$(get -o /dev/null -D - "$site/lobby" | tr -d '\r' | tr '[:upper:]' '[:lower:]')"
for header in content-security-policy strict-transport-security x-frame-options x-content-type-options; do
  if grep -q "^$header: ." <<<"$headers"; then ok "$header"; else bad "no $header header"; fi
done

if [[ -n "$old" ]]; then
  moved="$(get -o /dev/null -w '%{http_code} %{redirect_url}' "$old/lobby")"
  if [[ "$moved" == "301 $site/lobby" ]]; then ok "$old moves to $site"; else bad "$old/lobby answered '$moved'"; fi
fi

if [[ "$failed" == 0 ]]; then echo "All good."; else echo "Something is wrong with $site." >&2; fi
exit "$failed"
