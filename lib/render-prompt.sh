#!/usr/bin/env bash
# TEMPLATE: prints a prompt from prompts/ with each {{NAME}} filled in from the env var NAME.
# Fails with an error when a NAME is not set, so a prompt never goes to Claude with a placeholder.
set -euo pipefail
# Keep "&" in a value as it is. Bash 5.2 otherwise puts the matched text there.
shopt -u patsub_replacement 2>/dev/null || true

prompt=$(<"$1")
placeholders=$(grep -o '{{[A-Z_]*}}' <<<"$prompt" | sort -u || true)
for placeholder in $placeholders; do
  name=${placeholder:2:-2}
  if [[ -z ${!name+set} ]]; then
    echo "::error::$1 needs $name, but it is not set" >&2
    exit 1
  fi
  prompt=${prompt//"$placeholder"/"${!name}"}
done
printf '%s\n' "$prompt"
