#!/usr/bin/env bash
# Refines open issues from the owner that have no issue-workflow marker, a limited number in each sweep.
# Each refine runs the refine-issue skill with the claude CLI, the prompt and settings of actions/refine-issue,
# and the GitHub MCP server with mcp-token.
# shellcheck disable=SC2016 # the $names inside the query are GraphQL variables

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
refine_dir="$here/../refine-issue"
# The same marketplace and plugin as in actions/refine-issue/action.yml.
marketplace=https://github.com/SNprime24/SN-Github-Automation.git
plugin=issue-workflow@sn-github-automation
marker='<!-- issue-workflow: refined'
# Skip issues that are newer than this, so that a running refine-issue workflow can finish first.
settle_minutes=60

if [[ -z $CLAUDE_TOKEN || -z $MCP_TOKEN ]]; then
  echo "::notice::No claude-token or mcp-token was given, so no rough issues were refined."
  exit 0
fi
bash "$here/../../lib/require-inputs.sh" REFINE_MODEL REFINE_MAX_TURNS REFINE_SINCE REFINE_LIMIT
if ! [[ $REFINE_LIMIT =~ ^[1-9][0-9]*$ ]]; then
  echo "::error::The refine-limit input must be a number of 1 or more, not '$REFINE_LIMIT'"
  exit 1
fi
if ! [[ $REFINE_SINCE =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || ! since=$(date -u -d "$REFINE_SINCE" +%FT%TZ 2>/dev/null); then
  echo "::error::The refine-since input must be a date like 2026-12-31, not '$REFINE_SINCE'"
  exit 1
fi
settled=$(date -u -d "$settle_minutes minutes ago" +%FT%TZ)

cards_query='
  query($login: String!, $number: Int!, $endCursor: String) {
    user(login: $login) { projectV2(number: $number) {
      items(first: 100, after: $endCursor) {
        pageInfo { hasNextPage endCursor }
        nodes {
          isArchived
          status: fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } }
          content { ... on Issue {
            number url state createdAt body author { login }
            repository { name nameWithOwner isArchived isFork owner { login } }
          } }
        }
      }
    } }
  }'

# One line per rough issue: created, repo with owner, repo name, number, URL.
# A rough issue is open, from the owner, in a repo of the owner, not in Done, and has no marker.
rough_filter='
  ($owner | ascii_downcase) as $me
  | .data.user.projectV2.items.nodes[]
  | select(.isArchived | not)
  | .status.name as $status
  | (.content // {}) as $issue
  | select($issue.state == "OPEN" and $status != "Done")
  | select(($issue.author.login // "" | ascii_downcase) == $me)
  | select(($issue.repository.owner.login | ascii_downcase) == $me)
  | select(($issue.repository.isArchived or $issue.repository.isFork) | not)
  | select($issue.createdAt >= $since and $issue.createdAt <= $settled)
  | select($issue.body | contains($marker) | not)
  | [$issue.createdAt, $issue.repository.nameWithOwner, $issue.repository.name, $issue.number, $issue.url]
  | @tsv'

# Oldest first, so the issues are refined in the order they were created.
rough=$(gh api graphql --paginate -f query="$cards_query" -f login="$OWNER" -F number="$PROJECT_NUMBER" \
  | jq -r --arg owner "$OWNER" --arg since "$since" --arg settled "$settled" --arg marker "$marker" "$rough_filter" \
  | sort)

queue=()
while IFS=$'\t' read -r _created repo name number url; do
  [[ -z $repo ]] && continue
  [[ " $SKIP_REPOS " == *" $name "* ]] && continue
  queue+=("$repo $number $url")
done <<<"$rough"

if ((${#queue[@]} == 0)); then
  echo "Found no rough issues created since $REFINE_SINCE"
  exit 0
fi

if ! command -v claude >/dev/null; then
  echo "::group::Install the claude CLI"
  npm install --global --no-audit --no-fund @anthropic-ai/claude-code
  echo "::endgroup::"
fi
echo "::group::Install the $plugin plugin"
claude plugin marketplace add "$marketplace" </dev/null
claude plugin install "$plugin" </dev/null
echo "::endgroup::"

GITHUB_TOKEN=$MCP_TOKEN bash "$refine_dir/write-mcp-config.sh"
# Claude runs in an empty folder, so it cannot read the files of the repo that runs the sweep.
empty_dir=$(mktemp -d)

refined=0
failed=0
for entry in "${queue[@]:0:REFINE_LIMIT}"; do
  read -r repo number url <<<"$entry"
  prompt=$(ISSUE_NUMBER=$number REPOSITORY=$repo REPO_OWNER=$OWNER bash "$refine_dir/render-prompt.sh")

  echo "::group::Refine $url"
  # Claude gets only the Claude token. The board token and the MCP token stay out of its environment.
  (cd "$empty_dir" && env -u GH_TOKEN -u MCP_TOKEN -u CLAUDE_TOKEN CLAUDE_CODE_OAUTH_TOKEN="$CLAUDE_TOKEN" \
    claude -p "$prompt" \
    --model "$REFINE_MODEL" \
    --max-turns "$REFINE_MAX_TURNS" \
    --mcp-config "$MCP_CONFIG" \
    --strict-mcp-config \
    --settings "$refine_dir/settings.json" \
    --no-session-persistence </dev/null) || echo "claude ended with exit status $?"
  echo "::endgroup::"

  if body=$(gh issue view "$number" -R "$repo" --json body --jq .body) && [[ $body == *"$marker"* ]]; then
    echo "Refined $url"
    refined=$((refined + 1))
  else
    echo "::warning::Claude did not refine $url. The next sweep tries it again."
    failed=$((failed + 1))
  fi
done

echo "Refined $refined of ${#queue[@]} rough issues. The limit of each sweep is $REFINE_LIMIT."
if ((failed)); then
  echo "::error::$failed refines failed. Open the 'Refine' groups of this log to see why."
  exit 1
fi
