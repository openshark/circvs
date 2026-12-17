#!/usr/bin/env bash
# Run the GitHub tests on one pushed commit and wait: ci.sh [commit]. A commit that already passed isn't run again.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v gh >/dev/null || { echo "gh CLI not found: brew install gh" >&2; exit 1; }
commit="$(git rev-parse "${1:-HEAD}^{commit}")"
title="test $commit"
gh api "repos/{owner}/{repo}/commits/$commit" --silent 2>/dev/null || { echo "${commit:0:7} isn't on GitHub: push it first." >&2; exit 1; }

runs() {
  gh run list --workflow test.yml --limit 50 --json databaseId,displayTitle,status,conclusion \
    --jq ".[] | select(.displayTitle == \"$title\") | select($1) | .databaseId"
}

if [[ -n "$(runs '.conclusion == "success"')" ]]; then
  echo "The GitHub tests already passed on ${commit:0:7}."
  exit 0
fi

run="$(runs '.status != "completed"' | head -1)"
if [[ -z "$run" ]]; then
  before="$(runs true)"
  gh workflow run test.yml --ref main -f commit="$commit"
  for _ in {1..30}; do
    sleep 2
    run="$(runs true | grep -vxF "${before:-none}" | head -1 || true)"
    [[ -n "$run" ]] && break
  done
  [[ -n "$run" ]] || { echo "GitHub didn't start the tests." >&2; exit 1; }
fi

echo "Waiting for the GitHub tests on ${commit:0:7}: $(gh run view "$run" --json url --jq .url)"
gh run watch "$run" --exit-status --interval 15 >/dev/null || { echo "The GitHub tests failed, so nothing was deployed." >&2; exit 1; }
echo "The GitHub tests passed."
