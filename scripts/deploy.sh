#!/usr/bin/env bash
# Deploy the working tree to Fly. Builds on Fly's builders, so no local Docker.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v fly >/dev/null || { echo "fly CLI not found: brew install flyctl" >&2; exit 1; }
fly auth whoami >/dev/null 2>&1 || { echo "Not signed in: fly auth login" >&2; exit 1; }
sha="$(git rev-parse --short HEAD)"
if ! git diff --quiet || ! git diff --cached --quiet; then
  echo "Uncommitted changes: deploying the working tree anyway."
  sha="$sha-dirty"
fi
echo "Deploying $(cat VERSION) ($sha)"
fly deploy --remote-only --build-arg GIT_SHA="$sha" "$@"
