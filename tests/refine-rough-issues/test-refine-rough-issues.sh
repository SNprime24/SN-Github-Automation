#!/usr/bin/env bash
# Runs the refine-rough-issues scripts against the fake gh.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
action="$here/../../actions/refine-rough-issues"
# shellcheck source=tests/lib/harness.sh
source "$here/../lib/harness.sh"

# One page of board items with the given nodes.
items_page() {
  echo "{ \"data\": { \"user\": { \"projectV2\": { \"items\": {
    \"pageInfo\": { \"hasNextPage\": false, \"endCursor\": null }, \"nodes\": [ $1 ] } } } } }"
}

# REPO NUMBER CREATED [AUTHOR STATE STATUS BODY CARD_ARCHIVED REPO_ARCHIVED]: a card for an issue in REPO (owner/name)
issue_card() {
  jq -n --arg repo "$1" --argjson number "$2" --arg created "$3" --arg author "${4:-someone}" \
    --arg state "${5:-OPEN}" --arg status "${6:-Todo}" --arg body "${7:-fix login}" \
    --argjson card_archived "${8:-false}" --argjson repo_archived "${9:-false}" '
    { isArchived: $card_archived, status: { name: $status },
      content: { number: $number, url: "https://github.com/\($repo)/issues/\($number)", state: $state,
        createdAt: $created, body: $body, author: { login: $author },
        repository: { name: ($repo | split("/")[1]), nameWithOwner: $repo, isArchived: $repo_archived,
          isFork: false, owner: { login: ($repo | split("/")[0]) } } } }'
}

# NAME LINE...: checks that GITHUB_OUTPUT has each LINE, and has no LINE that starts with "!".
output_has() {
  local name=$1 line ok=1
  shift
  for line in "$@"; do
    if [[ $line == '!'* ]]; then
      if grep -qF -- "${line#!}" "$work/output"; then
        echo "  GITHUB_OUTPUT contains: ${line#!}"
        ok=0
      fi
    elif ! grep -qF -- "$line" "$work/output"; then
      echo "  GITHUB_OUTPUT doesn't contain: $line"
      ok=0
    fi
  done
  if ((ok)); then
    echo "PASS  $name"
  else
    echo "FAIL  $name"
    while IFS= read -r line; do echo "    $line"; done <"$work/output"
    failures=$((failures + 1))
  fi
}

find_env=(HAS_TOKENS=true BOARD_TOKEN=fake MODEL=some-model MAX_TURNS=5
  CREATED_SINCE=2026-11-01 LIMIT=2 SKIP_REPOS=private-notes GITHUB_OUTPUT="$work/output")

reset_data
items_page "$(issue_card someone/app 11 2026-11-03T00:00:00Z SomeOne),
  $(issue_card someone/app 1 2026-11-02T00:00:00Z),
  $(issue_card someone/lib 12 2026-11-04T00:00:00Z),
  $(issue_card someone/app 2 2026-11-02T00:00:00Z stranger),
  $(issue_card someone/app 3 2026-11-02T00:00:00Z someone CLOSED),
  $(issue_card someone/app 4 2026-11-02T00:00:00Z someone OPEN Done),
  $(issue_card someone/app 5 2026-11-02T00:00:00Z someone OPEN Todo 'fix login' true),
  $(issue_card someone/old 6 2026-11-02T00:00:00Z someone OPEN Todo 'fix login' false true),
  $(issue_card someone/app 7 2026-11-02T00:00:00Z someone OPEN Todo '## Summary
<!-- issue-workflow: refined 2026-11-02T00:00:00Z -->'),
  $(issue_card someone/app 8 2026-10-31T00:00:00Z),
  $(issue_card friend/theirs 9 2026-11-02T00:00:00Z),
  $(issue_card someone/private-notes 10 2026-11-02T00:00:00Z),
  $(issue_card someone/app 13 2999-01-01T00:00:00Z),
  { \"isArchived\": false, \"status\": null, \"content\": {} },
  { \"isArchived\": false, \"status\": null, \"content\": null }" >"$data/rough.json"

: >"$work/output"
run_case "finds only the oldest rough issues of the owner, up to the limit" \
  "$action/find-rough.sh" 0 \
  "" \
  "Found 3 rough issues. This run refines 2 of them:
someone/app 1 https://github.com/someone/app/issues/1
someone/app 11 https://github.com/someone/app/issues/11" \
  "${find_env[@]}"
output_has "writes the issues and the turns for all of them" \
  "ready=true" \
  "max-turns=10" \
  "someone/app 1 https://github.com/someone/app/issues/1" \
  "someone/app 11 https://github.com/someone/app/issues/11" \
  "!someone/lib 12"

: >"$work/output"
run_case "writes the prompt without errors" \
  "$action/write-prompt.sh" 0 \
  "" \
  "" \
  GITHUB_OUTPUT="$work/output" REPO_OWNER=someone \
  ISSUES="someone/app 1 https://github.com/someone/app/issues/1
someone/app 11 https://github.com/someone/app/issues/11"
output_has "writes one prompt for all the issues" \
  "prompt<<PROMPT_" \
  "- #1 in someone/app" \
  "- #11 in someone/app" \
  "Use the issue-workflow:refine-issue skill on issue #<number> in <repo>." \
  "The owner is the repo owner, someone." \
  "use get_file_contents." \
  "!{{"

: >"$work/output"
run_case "finds no rough issues after a later start date" \
  "$action/find-rough.sh" 0 \
  "" \
  "Found no rough issues created since 2026-12-01" \
  "${find_env[@]}" CREATED_SINCE=2026-12-01
output_has "skips the refine when no issue is rough" "ready=false" "!prompt"

: >"$work/output"
# HAS_TOKENS is false when claude-token or mcp-token is empty.
run_case "skips with a notice without both tokens" \
  "$action/find-rough.sh" 0 \
  "" \
  "::notice::No claude-token or mcp-token was given" \
  "${find_env[@]}" HAS_TOKENS=false
output_has "skips the refine without both tokens" "ready=false"

run_case "fails with both tokens and a missing input" \
  "$action/find-rough.sh" 1 \
  "" \
  "::error::The model input is required" \
  "${find_env[@]}" MODEL=

run_case "fails with a start date that is not a date" \
  "$action/find-rough.sh" 1 \
  "" \
  "::error::The created-since input must be a date like 2026-12-31, not 'last week'" \
  "${find_env[@]}" CREATED_SINCE="last week"

run_case "fails with a limit that is not a number" \
  "$action/find-rough.sh" 1 \
  "" \
  "::error::The limit input must be a number of 1 or more, not '0'" \
  "${find_env[@]}" LIMIT=0

run_case "fails with max turns that is not a number" \
  "$action/find-rough.sh" 1 \
  "" \
  "::error::The max-turns input must be a number of 1 or more, not 'many'" \
  "${find_env[@]}" MAX_TURNS=many

# The fake gh gives the marker to an issue with a refined/<repo>-<number> file.
mkdir -p "$data/refined"
touch "$data/refined/app-1" "$data/refined/app-11"
two_issues="someone/app 1 https://github.com/someone/app/issues/1
someone/app 11 https://github.com/someone/app/issues/11"
run_case "passes when all issues have the marker" \
  "$action/check-refined.sh" 0 \
  "" \
  "Refined https://github.com/someone/app/issues/1
Refined https://github.com/someone/app/issues/11
Refined 2 of 2 issues in this run" \
  ISSUES="$two_issues"

rm "$data/refined/app-1"
run_case "warns about an issue with no marker, and does not fail" \
  "$action/check-refined.sh" 0 \
  "" \
  "::warning::Claude did not refine https://github.com/someone/app/issues/1. The next run tries it again.
Refined https://github.com/someone/app/issues/11
Refined 1 of 2 issues in this run" \
  ISSUES="$two_issues"

finish
