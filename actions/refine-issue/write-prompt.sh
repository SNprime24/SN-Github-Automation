#!/usr/bin/env bash
# Writes prompt.md, with the issue number, repo and repo owner filled in, to GITHUB_OUTPUT as `prompt`.
set -euo pipefail

prompt=$(<"$(dirname "${BASH_SOURCE[0]}")/prompt.md")
prompt=${prompt//\{\{ISSUE_NUMBER\}\}/$ISSUE_NUMBER}
prompt=${prompt//\{\{REPOSITORY\}\}/$REPOSITORY}
prompt=${prompt//\{\{REPO_OWNER\}\}/$REPO_OWNER}
delimiter="PROMPT_$RANDOM$RANDOM"
printf 'prompt<<%s\n%s\n%s\n' "$delimiter" "$prompt" "$delimiter" >>"$GITHUB_OUTPUT"
