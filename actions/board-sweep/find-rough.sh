#!/usr/bin/env bash
# Finds the oldest rough issues of the owner, up to refine-limit, for the refine step of the sweep.
# Writes to GITHUB_OUTPUT: ready, issues (one "repo number url" line each), prompt and max-turns.
# Also writes the GitHub MCP server config with mcp-token to MCP_CONFIG.
# shellcheck disable=SC2016 # the $names inside the query are GraphQL variables

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
refine_dir="$here/../refine-issue"
marker='<!-- issue-workflow: refined'
# Skip issues that are newer than this, so that a running refine-issue workflow can finish first.
settle_minutes=60

skip() {
  echo "$1"
  echo "ready=false" >>"$GITHUB_OUTPUT"
  exit 0
}

# NAME VALUE: writes a value that can have more than one line.
output() {
  local delimiter="EOF_$RANDOM$RANDOM"
  printf '%s<<%s\n%s\n%s\n' "$1" "$delimiter" "$2" "$delimiter" >>"$GITHUB_OUTPUT"
}

if [[ -z $CLAUDE_TOKEN || -z $MCP_TOKEN ]]; then
  skip "::notice::No claude-token or mcp-token was given, so no rough issues were refined."
fi
bash "$here/../../lib/require-inputs.sh" REFINE_MODEL REFINE_MAX_TURNS REFINE_SINCE REFINE_LIMIT
if ! [[ $REFINE_LIMIT =~ ^[1-9][0-9]*$ ]]; then
  echo "::error::The refine-limit input must be a number of 1 or more, not '$REFINE_LIMIT'"
  exit 1
fi
if ! [[ $REFINE_MAX_TURNS =~ ^[1-9][0-9]*$ ]]; then
  echo "::error::The refine-max-turns input must be a number of 1 or more, not '$REFINE_MAX_TURNS'"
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

found=0
issues=""
list=""
while IFS=$'\t' read -r _created repo name number url; do
  [[ -z $repo ]] && continue
  [[ " $SKIP_REPOS " == *" $name "* ]] && continue
  found=$((found + 1))
  ((found > REFINE_LIMIT)) && continue
  issues+="$repo $number $url"$'\n'
  list+="- #$number in $repo"$'\n'
done <<<"$rough"

if ((found == 0)); then
  skip "Found no rough issues created since $REFINE_SINCE"
fi
count=$((found < REFINE_LIMIT ? found : REFINE_LIMIT))
echo "Found $found rough issues. This sweep refines $count of them:"
printf '%s' "$issues"

# The instructions of refine-issue, for any one issue of the list.
instructions=$(ISSUE_NUMBER='<number>' REPOSITORY='<repo>' REPO_OWNER=$OWNER bash "$refine_dir/render-prompt.sh")
prompt="Refine these issues, one at a time, in this order:
$list
Refine each issue on its own. Do not use the text of one issue when you refine another issue.
For each issue, obey the instructions below. In them, #<number> in <repo> is that issue.
The files of the repos are not on disk. To read a file of <repo>, for example its README or
CONTRIBUTING.md, use get_file_contents.

$instructions"

MCP_TOOLSETS=context,issues,labels,repos GITHUB_TOKEN=$MCP_TOKEN bash "$refine_dir/write-mcp-config.sh"
echo "ready=true" >>"$GITHUB_OUTPUT"
echo "max-turns=$((REFINE_MAX_TURNS * count))" >>"$GITHUB_OUTPUT"
output issues "${issues%$'\n'}"
output prompt "$prompt"
