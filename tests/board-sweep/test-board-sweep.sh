#!/usr/bin/env bash
# Runs the board-sweep scripts against the fake gh.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
action="$here/../../actions/board-sweep"
# shellcheck source=tests/lib/harness.sh
source "$here/../lib/harness.sh"

# A board with the given Sprint iterations and completed iterations; {} stands for a text field, as the API returns it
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
    { "id": "F_SPRINT", "name": "Sprint", "configuration": { "iterations": $1, "completedIterations": ${2:-[]} } }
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

### set-moved-sprint.sh

# NUMBER STATUS SPRINT_ID SPRINT_TITLE SPRINT_CHANGED [ARCHIVED] [CARD_CHANGED]: an issue card; SPRINT_ID - for no Sprint.
# Cards changed in 2999 count as recent, ones changed in 2000 don't.
moved_card() {
  local sprint=null
  if [[ $3 != - ]]; then
    sprint="{ \"iterationId\": \"$3\", \"title\": \"$4\", \"createdAt\": \"2998-01-01T00:00:00Z\", \"updatedAt\": \"$5\" }"
  fi
  echo "{ \"id\": \"ITEM_$1\", \"isArchived\": ${6:-false}, \"updatedAt\": \"${7:-2999-01-20T00:00:00Z}\",
    \"content\": { \"id\": \"ISSUE_$1\", \"url\": \"https://github.com/someone/app/issues/$1\" },
    \"status\": { \"name\": \"$2\" }, \"sprint\": $sprint }"
}

# DATE PREVIOUS_STATUS [PROJECT]: one status change of the card
status_event() {
  echo "{ \"createdAt\": \"$1\", \"previousStatus\": \"$2\", \"project\": { \"id\": \"${3:-PROJ}\" } }"
}

# NUMBER EVENTS: the status changes of issue NUMBER
timeline() {
  echo "{ \"data\": { \"node\": { \"timelineItems\": { \"nodes\": [ $2 ] } } } }" >"$data/timeline/ISSUE_$1.json"
}

old_sprint='2998-01-01T00:00:00Z'
left_backlog=$(status_event 2999-01-03T00:00:00Z Backlog)
completed='[ { "id": "I_ZERO", "title": "Sprint 0", "startDate": "2998-12-18", "duration": 14 } ]'

reset_data
board "$two_upcoming" "$completed" >"$data/project.json"
items_page "$(moved_card 1 Todo I_LATER 'Sprint 3' "$old_sprint"),
  $(moved_card 2 'In progress' I_LATER 'Sprint 3' 2999-01-05T00:00:00Z),
  $(moved_card 3 Done -),
  $(moved_card 4 Backlog I_LATER 'Sprint 3' "$old_sprint"),
  $(moved_card 5 Todo I_NEXT 'Sprint 2' "$old_sprint"),
  $(moved_card 6 Todo I_LATER 'Sprint 3' "$old_sprint"),
  $(moved_card 7 Todo I_LATER 'Sprint 3' "$old_sprint"),
  $(moved_card 8 Todo I_LATER 'Sprint 3' "$old_sprint"),
  $(moved_card 9 Todo I_LATER 'Sprint 3' "$old_sprint"),
  $(moved_card 10 Todo I_LATER 'Sprint 3' "$old_sprint"),
  $(moved_card 11 Todo I_LATER 'Sprint 3' "$old_sprint" false 2000-01-05T00:00:00Z),
  $(moved_card 12 Todo I_LATER 'Sprint 3' "$old_sprint" true),
  { \"id\": \"ITEM_13\", \"isArchived\": false, \"updatedAt\": \"2999-01-20T00:00:00Z\", \"content\": {},
    \"status\": { \"name\": \"Todo\" }, \"sprint\": null },
  { \"id\": \"ITEM_14\", \"isArchived\": false, \"updatedAt\": \"2999-01-20T00:00:00Z\",
    \"content\": { \"id\": \"ISSUE_14\", \"url\": \"https://github.com/someone/app/issues/14\" },
    \"status\": null, \"sprint\": null }" >"$data/moved.json"
# 1: an earlier move out of Backlog, back in, then the move that counts
timeline 1 "$(status_event 2998-06-01T00:00:00Z Backlog), $(status_event 2998-06-02T00:00:00Z Todo), $left_backlog"
timeline 2 "$left_backlog"
# 3: 20:00 UTC on 14 January is 15 January in Asia/Kolkata, the first day of Sprint 3
timeline 3 "$(status_event 2999-01-14T20:00:00Z Backlog)"
# 4: the rollover moved it back into Backlog
timeline 4 "$left_backlog, $(status_event 2999-01-15T00:00:00Z Todo)"
timeline 5 "$left_backlog"
timeline 6 "$(status_event 2999-01-03T00:00:00Z Todo)"
timeline 7 "$(status_event 2999-01-03T00:00:00Z Backlog OTHER)"
timeline 8 "$(status_event 2998-12-20T00:00:00Z Backlog)"
timeline 9 "$(status_event 3000-06-01T00:00:00Z Backlog)"
timeline 10 "$(status_event 2000-01-05T00:00:00Z Backlog)"
for n in 11 12 14; do timeline "$n" "$left_backlog"; done
run_case "sets the sprint of the day of the move, once, only on cards that recently left Backlog" \
  "$action/set-moved-sprint.sh" 0 \
  "set project=PROJ item=ITEM_1 field=F_SPRINT iteration=I_NEXT
set project=PROJ item=ITEM_3 field=F_SPRINT iteration=I_LATER
set project=PROJ item=ITEM_8 field=F_SPRINT iteration=I_ZERO" \
  "Set https://github.com/someone/app/issues/1 to Sprint 2 (was Sprint 3): it left Backlog on 2999-01-03 and is in Todo
Left https://github.com/someone/app/issues/2 in Sprint 3: its Sprint changed after it left Backlog
Set https://github.com/someone/app/issues/3 to Sprint 3 (was no sprint): it left Backlog on 2999-01-15 and is in Done
Set https://github.com/someone/app/issues/8 to Sprint 0 (was Sprint 3): it left Backlog on 2998-12-20 and is in Todo
::warning::No sprint ran on 3000-06-01, when https://github.com/someone/app/issues/9 left Backlog, so its Sprint stays Sprint 3
Set the Sprint on 3 cards that left Backlog" \
  SPRINT_TZ=Asia/Kolkata SPRINT_FILL_DAYS=3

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

finish
