#!/usr/bin/env bash
# Writes prompt.md, with the issue number, repo and repo owner filled in, to GITHUB_OUTPUT as `prompt`.
set -euo pipefail

prompt=$(bash "$(dirname "${BASH_SOURCE[0]}")/render-prompt.sh")
delimiter="PROMPT_$RANDOM$RANDOM"
printf 'prompt<<%s\n%s\n%s\n' "$delimiter" "$prompt" "$delimiter" >>"$GITHUB_OUTPUT"
