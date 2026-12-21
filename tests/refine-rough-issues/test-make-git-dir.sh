#!/usr/bin/env bash
# Runs actions/refine-rough-issues/make-git-dir.sh with the real git.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script="$here/../../actions/refine-rough-issues/make-git-dir.sh"
# shellcheck source=tests/lib/harness.sh
source "$here/../lib/harness.sh"
reset_data

workspace="$work/workspace"
git_env=(GITHUB_WORKSPACE="$workspace" GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=someone/board)

# NAME COMMAND...: fails the test when COMMAND fails in the workspace.
check() {
  local name=$1
  shift
  if (cd "$workspace" && "$@" >/dev/null 2>&1); then
    echo "PASS  $name"
  else
    echo "FAIL  $name"
    failures=$((failures + 1))
  fi
}

mkdir "$workspace"
run_case "makes an empty git repo in an empty workspace" "$script" 0 \
  "" \
  "Made an empty git repo in the workspace" \
  "${git_env[@]}"
# The git commands that claude-code-action runs in agent mode.
check "git config user.name works" git config user.name "claude[bot]"
check "git remote set-url origin works" git remote set-url origin https://x-access-token:fake@github.com/someone/board.git
check "the repo has no files" test -z "$(find "$workspace" -mindepth 1 -maxdepth 1 ! -name .git)"

rm -rf "$workspace"
mkdir "$workspace"
git -C "$workspace" init -q -b main
git -C "$workspace" remote add origin https://github.com/someone/checked-out.git
run_case "keeps a git repo that is there already" "$script" 0 \
  "" \
  "The workspace is a git repo already" \
  "${git_env[@]}"
check "the origin remote is the same" test "$(git -C "$workspace" remote get-url origin)" = https://github.com/someone/checked-out.git

finish
