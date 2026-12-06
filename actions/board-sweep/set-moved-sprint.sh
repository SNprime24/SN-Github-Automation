#!/usr/bin/env bash
# Gives each card that recently moved out of Backlog the sprint that ran on the day of the move, once.
# shellcheck disable=SC2016 # the $names inside the queries and filters are GraphQL and jq variables

set -euo pipefail
# shellcheck source=lib/board.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/board.sh"

project=$(board_project "$OWNER" "$PROJECT_NUMBER")
project_id=$(jq -r .id <<<"$project")
sprint_field=$(board_field_id "$project" Sprint)
since=$(date -u -d "$SPRINT_FILL_DAYS days ago" +%FT%TZ)

cards_query='
  query($login: String!, $number: Int!, $endCursor: String) {
    user(login: $login) { projectV2(number: $number) {
      items(first: 100, after: $endCursor) {
        pageInfo { hasNextPage endCursor }
        nodes {
          id isArchived updatedAt
          content { ... on Issue { id url } }
          status: fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } }
          sprint: fieldValueByName(name: "Sprint") {
            ... on ProjectV2ItemFieldIterationValue { iterationId title createdAt updatedAt }
          }
        }
      }
    } }
  }'

# One line per issue card that changed since $since and isn't in Backlog:
# item, issue, url, status, sprint ID, sprint title, when the Sprint value last changed (- if empty)
cards_filter='
  .data.user.projectV2.items.nodes[]
  | select((.isArchived | not) and .content.id and .updatedAt >= $since)
  | select(.status.name and .status.name != "Backlog")
  | [.id, .content.id, .content.url, .status.name,
     (.sprint.iterationId // "-"), (.sprint.title // "no sprint"),
     ([.sprint.createdAt, .sprint.updatedAt] | map(select(.)) | max // "-")]
  | @tsv'

# ISSUE_ID -> when its card on this board last moved out of Backlog, or nothing
last_move_out_of_backlog() {
  gh api graphql -f query='
    query($id: ID!) {
      node(id: $id) { ... on Issue {
        timelineItems(last: 50, itemTypes: [PROJECT_V2_ITEM_STATUS_CHANGED_EVENT]) { nodes {
          ... on ProjectV2ItemStatusChangedEvent { createdAt previousStatus project { id } }
        } }
      } }
    }' -f id="$1" --jq '.data.node.timelineItems.nodes' \
    | jq -r --arg project "$project_id" \
      '[.[] | select(.project.id == $project and .previousStatus == "Backlog") | .createdAt] | max // empty'
}

cards=$(gh api graphql --paginate -f query="$cards_query" -f login="$OWNER" -F number="$PROJECT_NUMBER" \
  | jq -r --arg since "$since" "$cards_filter")

changed=0
while IFS=$'\t' read -r item issue url status sprint sprint_title sprint_changed; do
  [[ -z $item ]] && continue
  moved_at=$(last_move_out_of_backlog "$issue")
  # A move older than the look-back was handled by an earlier sweep, or came before this step existed.
  [[ -z $moved_at || $moved_at < "$since" ]] && continue
  # A Sprint set after the move was set by hand or by an earlier sweep, so it stays.
  if [[ $sprint_changed != - && $sprint_changed > "$moved_at" ]]; then
    echo "Left $url in $sprint_title: its Sprint changed after it left Backlog"
    continue
  fi
  day=$(TZ="$SPRINT_TZ" date -d "$moved_at" +%F)
  target=$(board_sprint_on "$project" "$day")
  if [[ -z $target ]]; then
    echo "::warning::No sprint ran on $day, when $url left Backlog, so its Sprint stays $sprint_title"
    continue
  fi
  target_id=$(jq -r .id <<<"$target")
  [[ $target_id == "$sprint" ]] && continue
  board_set_iteration "$project_id" "$item" "$sprint_field" "$target_id"
  echo "Set $url to $(jq -r .title <<<"$target") (was $sprint_title): it left Backlog on $day and is in $status"
  changed=$((changed + 1))
done <<<"$cards"
echo "Set the Sprint on $changed cards that left Backlog"
