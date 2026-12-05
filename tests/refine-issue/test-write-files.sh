#!/usr/bin/env bash
# Checks that write-prompt.sh fills in the issue, repo and owner, and that write-mcp-config.sh writes the token and toolsets headers.
set -euo pipefail

action_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../actions/refine-issue"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

result() {
  if [[ $2 == ok ]]; then
    echo "PASS  $1"
  else
    echo "FAIL  $1: $3"
    failures=$((failures + 1))
  fi
}

: >"$work/output"
ISSUE_NUMBER=42 REPOSITORY=someone/repo REPO_OWNER=someone GITHUB_OUTPUT="$work/output" \
  bash "$action_dir/write-prompt.sh"
output=$(<"$work/output")
first=$(sed -n 1p "$work/output")
last=$(tail -n 1 "$work/output")
if [[ $first == "prompt<<${last}" && $output == *"on issue #42 in someone/repo."* &&
  $output == *"The owner is the repo owner, someone."* && $output != *"{{"* ]]; then
  result "prompt has the issue, repo and owner" ok
else
  result "prompt has the issue, repo and owner" fail "$output"
fi

GITHUB_TOKEN=secret MCP_CONFIG="$work/mcp.json" bash "$action_dir/write-mcp-config.sh"
auth=$(jq -r '.mcpServers.github.headers.Authorization' "$work/mcp.json")
url=$(jq -r '.mcpServers.github.url' "$work/mcp.json")
toolsets=$(jq -r '.mcpServers.github.headers["X-MCP-Toolsets"]' "$work/mcp.json")
if [[ $auth == "Bearer secret" && $url == "https://api.githubcopilot.com/mcp/" && $toolsets == "context,issues,labels" ]]; then
  result "MCP config has the server, the token and the toolsets" ok
else
  result "MCP config has the server, the token and the toolsets" fail "$(cat "$work/mcp.json")"
fi

MCP_TOOLSETS=context,issues,labels,repos GITHUB_TOKEN=secret MCP_CONFIG="$work/mcp.json" \
  bash "$action_dir/write-mcp-config.sh"
toolsets=$(jq -r '.mcpServers.github.headers["X-MCP-Toolsets"]' "$work/mcp.json")
if [[ $toolsets == "context,issues,labels,repos" ]]; then
  result "MCP_TOOLSETS changes the toolsets" ok
else
  result "MCP_TOOLSETS changes the toolsets" fail "$toolsets"
fi

if ((failures)); then
  echo "$failures case(s) failed"
  exit 1
fi
echo "All cases passed"
