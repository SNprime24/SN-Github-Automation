#!/usr/bin/env bash
# Writes one prompt for all the issues in ISSUES ("repo number url" lines) to GITHUB_OUTPUT as `prompt`.
# The prompt lists the issues, then gives the instructions of refine-issue for any one of them.
set -euo pipefail

refine_dir="$(dirname "${BASH_SOURCE[0]}")/../refine-issue"

list=""
while read -r repo number _url; do
  [[ -z $repo ]] && continue
  list+="- #$number in $repo"$'\n'
done <<<"$ISSUES"

instructions=$(ISSUE_NUMBER='<number>' REPOSITORY='<repo>' REPO_OWNER=$REPO_OWNER bash "$refine_dir/render-prompt.sh")
prompt="Refine these issues, one at a time, in this order:
$list
Refine each issue on its own. Do not use the text of one issue when you refine another issue.
For each issue, obey the instructions below. In them, #<number> in <repo> is that issue.
The files of the repos are not on disk. To read a file of <repo>, for example its README or
CONTRIBUTING.md, use get_file_contents.

$instructions"

delimiter="PROMPT_$RANDOM$RANDOM"
printf 'prompt<<%s\n%s\n%s\n' "$delimiter" "$prompt" "$delimiter" >>"$GITHUB_OUTPUT"
