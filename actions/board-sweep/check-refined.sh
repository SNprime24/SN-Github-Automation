#!/usr/bin/env bash
# Reads each issue of ISSUES again ("repo number url" lines) and fails when one has no issue-workflow marker.
set -euo pipefail

marker='<!-- issue-workflow: refined'

refined=0
failed=0
while read -r repo number url; do
  [[ -z $repo ]] && continue
  if body=$(gh issue view "$number" -R "$repo" --json body --jq .body) && [[ $body == *"$marker"* ]]; then
    echo "Refined $url"
    refined=$((refined + 1))
  else
    echo "::warning::Claude did not refine $url. The next sweep tries it again."
    failed=$((failed + 1))
  fi
done <<<"$ISSUES"

echo "Refined $refined of $((refined + failed)) issues in this sweep"
if ((failed)); then
  echo "::error::$failed issues were not refined. Open the log of the 'Refine rough issues' step to see why."
  exit 1
fi
