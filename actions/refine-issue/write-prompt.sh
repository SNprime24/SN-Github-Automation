#!/usr/bin/env bash
# Writes prompt.md, with the issue number and repo filled in, to GITHUB_OUTPUT as `prompt`.
set -euo pipefail

prompt=$(<"$(dirname "${BASH_SOURCE[0]}")/prompt.md")
prompt=${prompt//\{\{ISSUE_NUMBER\}\}/$ISSUE_NUMBER}
prompt=${prompt//\{\{REPOSITORY\}\}/$REPOSITORY}
delimiter="PROMPT_$RANDOM$RANDOM"
printf 'prompt<<%s\n%s\n%s\n' "$delimiter" "$prompt" "$delimiter" >>"$GITHUB_OUTPUT"
