#!/usr/bin/env bash
# Writes ready=true to GITHUB_OUTPUT only for a new issue from the repo owner, with no marker, when both tokens are set.

set -euo pipefail

skip() {
  echo "::notice::$1, so the issue was not refined."
  echo "ready=false" >>"$GITHUB_OUTPUT"
  exit 0
}

if [[ $EVENT_NAME != issues || $EVENT_ACTION != opened ]]; then
  skip "The event is $EVENT_NAME $EVENT_ACTION, not issues opened"
fi
if [[ $ISSUE_AUTHOR != "$REPO_OWNER" ]]; then
  skip "$ISSUE_AUTHOR wrote the issue, not the repo owner $REPO_OWNER"
fi
if [[ $ISSUE_BODY == *"<!-- issue-workflow: refined"* ]]; then
  skip "The issue has the issue-workflow marker already"
fi
if [[ -z $CLAUDE_TOKEN || -z $MCP_TOKEN ]]; then
  skip "No claude-token or mcp-token was given (are the CLAUDE_CODE_OAUTH_TOKEN and REFINE_MCP_TOKEN secrets set in this repo?)"
fi
echo "ready=true" >>"$GITHUB_OUTPUT"
