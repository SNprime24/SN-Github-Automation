#!/usr/bin/env bash
# Makes an empty git repo with an origin remote in GITHUB_WORKSPACE, because claude-code-action
# sets up git there. Keeps a git repo that is there already.
set -euo pipefail

cd "$GITHUB_WORKSPACE"
if git rev-parse --git-dir >/dev/null 2>&1; then
  echo "The workspace is a git repo already"
  exit 0
fi
git init -q -b main
git remote add origin "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY.git"
echo "Made an empty git repo in the workspace"
