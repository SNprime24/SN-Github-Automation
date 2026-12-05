#!/usr/bin/env bash
# Checks that actions/refine-issue/check-issue.sh lets only a new issue from the owner, with no marker and both tokens, through.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../actions/refine-issue/check-issue.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

# NAME EXPECTED_READY EXPECTED_NOTICE [VAR=value...] (the VAR values change the good case)
check() {
  local name=$1 expected_ready=$2 expected_notice=$3 output ready
  shift 3
  : >"$work/output"
  output=$(env EVENT_NAME=issues EVENT_ACTION=opened ISSUE_AUTHOR=someone REPO_OWNER=someone \
    ISSUE_BODY="Fix the login" CLAUDE_TOKEN=fake MCP_TOKEN=fake GITHUB_OUTPUT="$work/output" \
    "$@" bash "$script" 2>&1)
  ready=$(cat "$work/output")
  if [[ $ready == "ready=$expected_ready" && $output == *"$expected_notice"* ]]; then
    echo "PASS  $name"
  else
    echo "FAIL  $name: $ready, output: $output"
    failures=$((failures + 1))
  fi
}

check "new issue from the owner" true ""
check "reopened issue" false "not issues opened" EVENT_ACTION=reopened
check "other event" false "not issues opened" EVENT_NAME=workflow_dispatch EVENT_ACTION=
check "issue from another user" false "not the repo owner" ISSUE_AUTHOR=stranger
check "issue with the marker" false "marker already" \
  ISSUE_BODY="## Done when
<!-- issue-workflow: refined 2026-12-05T06:12:59Z -->"
check "empty body" true "" ISSUE_BODY=
check "no claude token" false "No claude-token or mcp-token" CLAUDE_TOKEN=
check "no mcp token" false "No claude-token or mcp-token" MCP_TOKEN=

if ((failures)); then
  echo "$failures case(s) failed"
  exit 1
fi
echo "All cases passed"
