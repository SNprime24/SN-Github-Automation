#!/usr/bin/env bash
# Prints prompt.md with the issue number, repo and repo owner filled in.
set -euo pipefail

prompt=$(<"$(dirname "${BASH_SOURCE[0]}")/prompt.md")
prompt=${prompt//\{\{ISSUE_NUMBER\}\}/$ISSUE_NUMBER}
prompt=${prompt//\{\{REPOSITORY\}\}/$REPOSITORY}
prompt=${prompt//\{\{REPO_OWNER\}\}/$REPO_OWNER}
printf '%s\n' "$prompt"
