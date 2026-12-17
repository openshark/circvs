#!/usr/bin/env bash
# Deploy the checked-out commit to Fly once its GitHub tests pass, then check the live site. Builds on Fly's builders, so no local Docker.
# --skip-ci deploys without them, uncommitted changes included: for emergencies. Other arguments go to fly deploy.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

skip_ci=
args=()
for arg in "$@"; do
  if [[ "$arg" == --skip-ci ]]; then skip_ci=1; else args+=("$arg"); fi
done

command -v fly >/dev/null || { echo "fly CLI not found: brew install flyctl" >&2; exit 1; }
fly auth whoami >/dev/null 2>&1 || { echo "Not signed in: fly auth login" >&2; exit 1; }
sha="$(git rev-parse --short HEAD)"
if [[ -n "$(git status --porcelain)" ]]; then
  [[ -n "$skip_ci" ]] || { echo "Uncommitted changes: the GitHub tests wouldn't cover them. Commit them first, or use --skip-ci." >&2; exit 1; }
  sha="$sha-dirty"
fi

if [[ -n "$skip_ci" ]]; then
  echo "Skipping the GitHub tests."
else
  scripts/ci.sh "$(git rev-parse HEAD)"
fi

echo "Deploying $(cat VERSION) ($sha)"
fly deploy --remote-only --build-arg GIT_SHA="$sha" ${args[@]+"${args[@]}"}

scripts/smoke.sh "$sha" || {
  echo "The deploy went out, but the checks failed. To go back: fly releases --image, then fly deploy --image <the one before>." >&2
  exit 1
}
