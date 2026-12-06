#!/usr/bin/env bash
# Fills an empty Start date and Due date on each card with the day of its status change, from the issue's timeline.
# shellcheck disable=SC2016 # the $names inside the query and filter are GraphQL and jq variables

set -euo pipefail
# shellcheck source=lib/board.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/board.sh"

START_DATE_FIELD=${START_DATE_FIELD-}
DUE_DATE_FIELD=${DUE_DATE_FIELD-}
if [[ -z $START_DATE_FIELD && -z $DUE_DATE_FIELD ]]; then
  echo "start-date-field and due-date-field are empty, so no dates are filled"
  exit 0
fi

project=$(board_project "$OWNER" "$PROJECT_NUMBER")
project_id=$(jq -r .id <<<"$project")

# NAME -> the ID of the board's date field with that name, or nothing (with a warning)
date_field_id() {
  local id
  [[ -z $1 ]] && return 0
  id=$(jq -r --arg n "$1" '.fields.nodes[] | select(.name == $n and .dataType == "DATE") | .id' <<<"$project")
  if [[ -z $id ]]; then
    echo "::warning::The board has no date field named '$1', so it stays empty" >&2
  fi
  echo "$id"
}
start_field=$(date_field_id "$START_DATE_FIELD")
due_field=$(date_field_id "$DUE_DATE_FIELD")
[[ -z $start_field && -z $due_field ]] && exit 0

cards_query='
  query($login: String!, $number: Int!, $start: String!, $due: String!, $endCursor: String) {
    user(login: $login) { projectV2(number: $number) {
      items(first: 100, after: $endCursor) {
        pageInfo { hasNextPage endCursor }
        nodes {
          id isArchived
          content { ... on Issue { id url state closedAt } }
          status: fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } }
          start: fieldValueByName(name: $start) { ... on ProjectV2ItemFieldDateValue { date } }
          due: fieldValueByName(name: $due) { ... on ProjectV2ItemFieldDateValue { date } }
        }
      }
    } }
  }'

# One line per issue card that needs a date:
# item, issue, url, status, issue state, closed at (- if open), needs Start date, needs Due date.
# Work starts when the card first leaves Backlog and Todo, and ends when it is in Done.
cards_filter='
  .data.user.projectV2.items.nodes[]
  | select((.isArchived | not) and .content.id and .status.name)
  | ($want_start and .status.name != "Backlog" and .status.name != "Todo" and (.start.date | not)) as $needs_start
  | ($want_due and .status.name == "Done" and (.due.date | not)) as $needs_due
  | select($needs_start or $needs_due)
  | [.id, .content.id, .content.url, .status.name, .content.state, (.content.closedAt // "-"), $needs_start, $needs_due]
  | @tsv'

# TIMESTAMP -> its day in the board's timezone
day_of() {
  TZ="$SPRINT_TZ" date -d "$1" +%F
}

# ITEM FIELD_ID LABEL URL TIMESTAMP -> sets the date field to the day of TIMESTAMP
set_date() {
  local day
  day=$(day_of "$5")
  board_set_date "$project_id" "$1" "$2" "$day"
  echo "Set the $3 of $4 to $day"
}

cards=$(gh api graphql --paginate -f query="$cards_query" -f login="$OWNER" -F number="$PROJECT_NUMBER" \
  -f start="${START_DATE_FIELD:--}" -f due="${DUE_DATE_FIELD:--}" \
  | jq -r --argjson want_start "$([[ -n $start_field ]] && echo true || echo false)" \
    --argjson want_due "$([[ -n $due_field ]] && echo true || echo false)" "$cards_filter")

starts=0
dues=0
while IFS=$'\t' read -r item issue url status state closed_at needs_start needs_due; do
  [[ -z $item ]] && continue
  changes=$(board_status_changes "$issue" "$project_id")
  # A closed issue in Done with no matching status change, for example one added to the board in Done, uses its close time.
  fallback=-
  [[ $status == Done && $state == CLOSED ]] && fallback=$closed_at

  if [[ $needs_start == true ]]; then
    started_at=$(jq -r '[.[] | select(.status and .status != "Backlog" and .status != "Todo") | .createdAt] | min // empty' \
      <<<"$changes")
    started_at=${started_at:-$fallback}
    if [[ $started_at != - ]]; then
      set_date "$item" "$start_field" "Start date" "$url" "$started_at"
      starts=$((starts + 1))
    else
      echo "Left the Start date of $url empty: its timeline has no move out of Backlog or Todo"
    fi
  fi

  if [[ $needs_due == true ]]; then
    done_at=$(jq -r '[.[] | select(.status == "Done") | .createdAt] | max // empty' <<<"$changes")
    done_at=${done_at:-$fallback}
    if [[ $done_at != - ]]; then
      set_date "$item" "$due_field" "Due date" "$url" "$done_at"
      dues=$((dues + 1))
    else
      echo "Left the Due date of $url empty: its timeline has no move to Done and the issue is open"
    fi
  fi
done <<<"$cards"
echo "Filled $starts Start dates and $dues Due dates"
