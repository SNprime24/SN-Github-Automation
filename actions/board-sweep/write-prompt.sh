#!/usr/bin/env bash
# Writes prompts/refine-rough-issues.md for all the issues in ISSUES ("repo number url" lines) to GITHUB_OUTPUT as `prompt`.
# The prompt lists the issues, then gives prompts/refine-issue.md for any one of them.
set -euo pipefail

root="$(dirname "${BASH_SOURCE[0]}")/../.."

list=""
while read -r repo number _url; do
  [[ -z $repo ]] && continue
  list+="- #$number in $repo"$'\n'
done <<<"$ISSUES"

instructions=$(ISSUE_NUMBER='<number>' REPOSITORY='<repo>' bash "$root/lib/render-prompt.sh" "$root/prompts/refine-issue.md")
prompt=$(ISSUE_LIST=${list%$'\n'} INSTRUCTIONS=$instructions \
  bash "$root/lib/render-prompt.sh" "$root/prompts/refine-rough-issues.md")

delimiter="PROMPT_$RANDOM$RANDOM"
printf 'prompt<<%s\n%s\n%s\n' "$delimiter" "$prompt" "$delimiter" >>"$GITHUB_OUTPUT"
