#!/usr/bin/env bash
# Writes prompts/refine-issue.md, with the issue number, repo and repo owner filled in, to GITHUB_OUTPUT as `prompt`.
set -euo pipefail

root="$(dirname "${BASH_SOURCE[0]}")/../.."
prompt=$(bash "$root/lib/render-prompt.sh" "$root/prompts/refine-issue.md")
delimiter="PROMPT_$RANDOM$RANDOM"
printf 'prompt<<%s\n%s\n%s\n' "$delimiter" "$prompt" "$delimiter" >>"$GITHUB_OUTPUT"
