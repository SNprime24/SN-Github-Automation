#!/usr/bin/env bash
# Runs the board-sweep scripts against the fake gh.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
action="$here/../../actions/board-sweep"
# shellcheck source=tests/lib/harness.sh
source "$here/../lib/harness.sh"

# A board with the given Sprint iterations; {} stands for a text field, as the API returns it
board() {
  cat <<EOF
{ "data": { "user": { "projectV2": {
  "id": "PROJ",
  "fields": { "nodes": [
    {},
    { "id": "F_PRIO", "name": "Priority", "options": [
      { "id": "O_HIGH", "name": "High" }, { "id": "O_NORMAL", "name": "Normal" } ] },
    { "id": "F_SIZE", "name": "Size", "options": [
      { "id": "O_S", "name": "S" }, { "id": "O_M", "name": "M" } ] },
    { "id": "F_STATUS", "name": "Status", "options": [
      { "id": "O_BACKLOG", "name": "Backlog" }, { "id": "O_TODO", "name": "Todo" },
      { "id": "O_PROG", "name": "In progress" }, { "id": "O_DONE", "name": "Done" } ] },
    { "id": "F_SPRINT", "name": "Sprint", "configuration": { "iterations": $1 } }
  ] }
} } } }
EOF
}

# One page of board items with the given nodes.
items_page() {
  echo "{ \"data\": { \"user\": { \"projectV2\": { \"items\": {
    \"pageInfo\": { \"hasNextPage\": false, \"endCursor\": null }, \"nodes\": [ $1 ] } } } } }"
}

# Iterations deliberately out of order. 2999 is always in the future and 2000 in the past.
two_upcoming='[
  { "id": "I_LATER", "title": "Sprint 3", "startDate": "2999-01-15", "duration": 14 },
  { "id": "I_PAST",  "title": "Sprint 1", "startDate": "2000-01-01", "duration": 14 },
  { "id": "I_NEXT",  "title": "Sprint 2", "startDate": "2999-01-01", "duration": 14 }
]'
one_short_upcoming='[
  { "id": "I_PAST", "title": "Sprint 1", "startDate": "2000-01-01", "duration": 14 },
  { "id": "I_NEXT", "title": "Sprint 2", "startDate": "2999-01-01", "duration": 7 }
]'
none_upcoming='[ { "id": "I_PAST", "title": "Sprint 1", "startDate": "2000-01-01", "duration": 14 } ]'

fill_env=(DEFAULTS="Priority=Normal Size=M Status=Backlog" SPRINT_TZ=UTC SPRINT_FILL_DAYS=3 SPRINT_LENGTH_DAYS=14)

# Cards for the fill step. A card added in 2999 counts as recent, one added in 2000 doesn't.
empty_recent='{ "id": "A", "isArchived": false, "type": "ISSUE", "content": { "__typename": "Issue" }, "createdAt": "2999-01-01T00:00:00Z", "fieldValues": { "nodes": [ {} ] } }'
empty_old='{ "id": "B", "isArchived": false, "type": "ISSUE", "content": { "__typename": "Issue" }, "createdAt": "2000-01-01T00:00:00Z", "fieldValues": { "nodes": [] } }'
done_recent='{ "id": "C", "isArchived": false, "type": "ISSUE", "content": { "__typename": "Issue" }, "createdAt": "2999-01-01T00:00:00Z", "fieldValues": { "nodes": [
  { "name": "Done", "field": { "name": "Status" } } ] } }'
archived='{ "id": "D", "isArchived": true, "type": "ISSUE", "content": { "__typename": "Issue" }, "createdAt": "2999-01-01T00:00:00Z", "fieldValues": { "nodes": [] } }'
all_set='{ "id": "E", "isArchived": false, "type": "ISSUE", "content": { "__typename": "Issue" }, "createdAt": "2999-01-01T00:00:00Z", "fieldValues": { "nodes": [
  { "name": "High", "field": { "name": "Priority" } }, { "name": "S", "field": { "name": "Size" } },
  { "name": "Todo", "field": { "name": "Status" } }, { "field": { "name": "Sprint" } } ] } }'
# The card of a deleted issue: the API still lists it, with no content and no readable fields
deleted='{ "id": "F", "isArchived": false, "type": "REDACTED", "content": null, "createdAt": "2999-01-01T00:00:00Z", "fieldValues": { "nodes": [] } }'

### add-missing.sh

reset_data
board "$two_upcoming" >"$data/project.json"
cat >"$data/repos.json" <<'EOF'
[ { "name": "app", "hasIssuesEnabled": true },
  { "name": "private-notes", "hasIssuesEnabled": true } ]
EOF
echo '[ { "id": "ISSUE_1" }, { "id": "ISSUE_2" } ]' >"$data/issues/app.json"
echo '[ { "id": "ISSUE_SKIPPED" } ]' >"$data/issues/private-notes.json"
cat >"$data/search.json" <<'EOF'
[ { "id": "ISSUE_3", "repository": { "nameWithOwner": "friend/their-repo" } },
  { "id": "ISSUE_1", "repository": { "nameWithOwner": "someone/app" } } ]
EOF
run_case "adds open issues from own repos, except skipped ones, and assigned issues elsewhere" \
  "$action/add-missing.sh" 0 \
  "add project=PROJ content=ISSUE_1
add project=PROJ content=ISSUE_2
add project=PROJ content=ISSUE_3" \
  "Skipping private-notes
Checked 2 open issues across 2 repos
Checked 1 open issues assigned to someone in repos owned by others" \
  SKIP_REPOS="other private-notes"

### fill-defaults.sh

reset_data
board "$two_upcoming" >"$data/project.json"
items_page "$empty_recent, $empty_old, $done_recent, $archived, $all_set, $deleted" >"$data/items.json"
run_case "fills empty fields everywhere and Sprint only on recent cards that aren't Done, and skips deleted issues" \
  "$action/fill-defaults.sh" 0 \
  "set project=PROJ item=A field=F_PRIO option=O_NORMAL
set project=PROJ item=A field=F_SIZE option=O_M
set project=PROJ item=A field=F_STATUS option=O_BACKLOG
set project=PROJ item=A field=F_SPRINT iteration=I_NEXT
set project=PROJ item=B field=F_PRIO option=O_NORMAL
set project=PROJ item=B field=F_SIZE option=O_M
set project=PROJ item=B field=F_STATUS option=O_BACKLOG
set project=PROJ item=C field=F_PRIO option=O_NORMAL
set project=PROJ item=C field=F_SIZE option=O_M" \
  "Filled 8 empty Priority/Size/Status values and 1 empty Sprints" \
  "${fill_env[@]}"

items_page "$empty_recent" >"$data/items.json"
run_case "unknown field or option warns and carries on" \
  "$action/fill-defaults.sh" 0 \
  "set project=PROJ item=A field=F_STATUS option=O_BACKLOG
set project=PROJ item=A field=F_SPRINT iteration=I_NEXT" \
  "::warning::Field 'Priority' or option 'Urgent' not found on the board
::warning::Field 'Effort' or option 'High' not found on the board" \
  "${fill_env[@]}" DEFAULTS="Priority=Urgent Effort=High Status=Backlog"

board "$one_short_upcoming" >"$data/project.json"
items_page "$all_set" >"$data/items.json"
run_case "warns about a sprint of the wrong length and when only one is left" \
  "$action/fill-defaults.sh" 0 \
  "" \
  "Filled 0 empty Priority/Size/Status values and 0 empty Sprints
::warning::Sprint 2 is 7 days long, not 14
::warning::Only one upcoming sprint is left" \
  "${fill_env[@]}"

board "$none_upcoming" >"$data/project.json"
items_page "$empty_recent" >"$data/items.json"
run_case "fills the defaults, then fails when no sprint is left" \
  "$action/fill-defaults.sh" 1 \
  "set project=PROJ item=A field=F_PRIO option=O_NORMAL
set project=PROJ item=A field=F_SIZE option=O_M
set project=PROJ item=A field=F_STATUS option=O_BACKLOG" \
  "::error::No sprint starts after" \
  "${fill_env[@]}"

### reopen-moved.sh

# ITEM ISSUE STATE CAN_REOPEN STATUS OPTION [ARCHIVED]: a card whose issue closed on 2026-01-01
closed_card() {
  echo "{ \"id\": \"$1\", \"isArchived\": ${7:-false},
    \"content\": { \"id\": \"$2\", \"url\": \"https://github.com/someone/app/issues/${2#ISSUE_}\",
      \"state\": \"$3\", \"closedAt\": \"2026-01-01T00:00:00Z\", \"viewerCanReopen\": $4 },
    \"fieldValueByName\": { \"name\": \"$5\", \"optionId\": \"$6\", \"field\": { \"id\": \"F_STATUS\" } } }"
}

# status_changes PROJECT DATE: the card was moved out of Done on that board on DATE.
status_changes() {
  echo "{ \"data\": { \"node\": { \"timelineItems\": { \"nodes\": [
    { \"createdAt\": \"2025-12-30T00:00:00Z\", \"previousStatus\": \"Todo\", \"project\": { \"id\": \"PROJ\" } },
    { \"createdAt\": \"$2\", \"previousStatus\": \"Done\", \"project\": { \"id\": \"$1\" } } ] } } } }"
}

reset_data
board "$two_upcoming" >"$data/project.json"
items_page "$(closed_card ITEM_1 ISSUE_1 CLOSED true 'In progress' O_PROG),
  $(closed_card ITEM_2 ISSUE_2 CLOSED true Todo O_TODO),
  $(closed_card ITEM_3 ISSUE_3 CLOSED false Todo O_TODO),
  $(closed_card ITEM_4 ISSUE_4 CLOSED true Done O_DONE),
  $(closed_card ITEM_5 ISSUE_5 OPEN true Todo O_TODO),
  $(closed_card ITEM_6 ISSUE_6 CLOSED true Todo O_TODO),
  $(closed_card ITEM_7 ISSUE_7 CLOSED true Todo O_TODO true),
  { \"id\": \"ITEM_8\", \"isArchived\": false, \"fieldValueByName\": null,
    \"content\": { \"id\": \"ISSUE_8\", \"url\": \"https://github.com/someone/app/issues/8\",
      \"state\": \"CLOSED\", \"closedAt\": \"2026-01-01T00:00:00Z\", \"viewerCanReopen\": true } }" >"$data/closed.json"
status_changes PROJ 2026-01-02T00:00:00Z >"$data/timeline/ISSUE_1.json"
status_changes PROJ 2025-12-31T00:00:00Z >"$data/timeline/ISSUE_2.json"
status_changes PROJ 2026-01-02T00:00:00Z >"$data/timeline/ISSUE_3.json"
status_changes OTHER 2026-01-02T00:00:00Z >"$data/timeline/ISSUE_6.json"
status_changes PROJ 2026-01-02T00:00:00Z >"$data/timeline/ISSUE_7.json"
status_changes PROJ 2026-01-02T00:00:00Z >"$data/timeline/ISSUE_8.json"
run_case "reopens only issues moved out of Done after closing, and restores their column" \
  "$action/reopen-moved.sh" 0 \
  "reopen issue=ISSUE_1
reopen issue=ISSUE_8
set project=PROJ item=ITEM_1 field=F_STATUS option=O_PROG" \
  "Reopened https://github.com/someone/app/issues/1 (card is in 'In progress')
Left closed: https://github.com/someone/app/issues/2 is in 'Todo'
::warning::Can't reopen https://github.com/someone/app/issues/3
Left closed: https://github.com/someone/app/issues/6 is in 'Todo'
Reopened https://github.com/someone/app/issues/8 (card is in 'no status')
Reopened 2 issues" \
  REOPEN_SETTLE_SECONDS=0

### find-rough.sh and check-refined.sh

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

find_env=(CLAUDE_TOKEN=oauth-secret MCP_TOKEN=mcp-secret REFINE_MODEL=some-model REFINE_MAX_TURNS=5
  REFINE_SINCE=2026-11-01 REFINE_LIMIT=2 SKIP_REPOS=private-notes MCP_CONFIG="$work/mcp.json"
  GITHUB_OUTPUT="$work/output")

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
  "Found 3 rough issues. This sweep refines 2 of them:
someone/app 1 https://github.com/someone/app/issues/1
someone/app 11 https://github.com/someone/app/issues/11" \
  "${find_env[@]}"
output_has "writes the issues, the prompt for all of them and the turns for all of them" \
  "ready=true" \
  "max-turns=10" \
  "someone/app 1 https://github.com/someone/app/issues/1" \
  "someone/app 11 https://github.com/someone/app/issues/11" \
  "- #1 in someone/app" \
  "- #11 in someone/app" \
  "Use the issue-workflow:refine-issue skill on issue #<number> in <repo>." \
  "The owner is the repo owner, someone." \
  "use get_file_contents." \
  "!#12" \
  "!{{"
mcp_headers=$(jq -r '.mcpServers.github.headers | "\(.Authorization) \(.["X-MCP-Toolsets"])"' "$work/mcp.json")
if [[ $mcp_headers == "Bearer mcp-secret context,issues,labels,repos" ]]; then
  echo "PASS  writes the MCP config with the MCP token and the repos toolset"
else
  echo "FAIL  writes the MCP config with the MCP token and the repos toolset: $mcp_headers"
  failures=$((failures + 1))
fi

: >"$work/output"
run_case "finds no rough issues after a later start date" \
  "$action/find-rough.sh" 0 \
  "" \
  "Found no rough issues created since 2026-12-01" \
  "${find_env[@]}" REFINE_SINCE=2026-12-01
output_has "skips the refine when no issue is rough" "ready=false" "!prompt"

: >"$work/output"
run_case "skips with a notice without the Claude token" \
  "$action/find-rough.sh" 0 \
  "" \
  "::notice::No claude-token or mcp-token was given" \
  "${find_env[@]}" CLAUDE_TOKEN=
output_has "skips the refine without the Claude token" "ready=false"

: >"$work/output"
run_case "skips with a notice without the MCP token" \
  "$action/find-rough.sh" 0 \
  "" \
  "::notice::No claude-token or mcp-token was given" \
  "${find_env[@]}" MCP_TOKEN=
output_has "skips the refine without the MCP token" "ready=false"

run_case "fails with both tokens and a missing input" \
  "$action/find-rough.sh" 1 \
  "" \
  "::error::The refine-model input is required" \
  "${find_env[@]}" REFINE_MODEL=

run_case "fails with a start date that is not a date" \
  "$action/find-rough.sh" 1 \
  "" \
  "::error::The refine-since input must be a date like 2026-12-31, not 'last week'" \
  "${find_env[@]}" REFINE_SINCE="last week"

run_case "fails with a limit that is not a number" \
  "$action/find-rough.sh" 1 \
  "" \
  "::error::The refine-limit input must be a number of 1 or more, not '0'" \
  "${find_env[@]}" REFINE_LIMIT=0

run_case "fails with max turns that is not a number" \
  "$action/find-rough.sh" 1 \
  "" \
  "::error::The refine-max-turns input must be a number of 1 or more, not 'many'" \
  "${find_env[@]}" REFINE_MAX_TURNS=many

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
Refined 2 of 2 issues in this sweep" \
  ISSUES="$two_issues"

rm "$data/refined/app-1"
run_case "warns about an issue with no marker and fails" \
  "$action/check-refined.sh" 1 \
  "" \
  "::warning::Claude did not refine https://github.com/someone/app/issues/1. The next sweep tries it again.
Refined https://github.com/someone/app/issues/11
Refined 1 of 2 issues in this sweep
::error::1 issues were not refined" \
  ISSUES="$two_issues"

finish
