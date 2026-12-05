#!/usr/bin/env bash
# Checks that write-prompt.sh fills in the issue and repo, and that write-mcp-config.sh writes the token header.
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
ISSUE_NUMBER=42 REPOSITORY=someone/repo GITHUB_OUTPUT="$work/output" bash "$action_dir/write-prompt.sh"
output=$(<"$work/output")
first=$(sed -n 1p "$work/output")
last=$(tail -n 1 "$work/output")
if [[ $first == "prompt<<${last}" && $output == *"on issue #42 in someone/repo."* && $output != *"{{"* ]]; then
  result "prompt has the issue and repo" ok
else
  result "prompt has the issue and repo" fail "$output"
fi

MCP_TOKEN=secret MCP_CONFIG="$work/mcp.json" bash "$action_dir/write-mcp-config.sh"
auth=$(jq -r '.mcpServers.github.headers.Authorization' "$work/mcp.json")
url=$(jq -r '.mcpServers.github.url' "$work/mcp.json")
if [[ $auth == "Bearer secret" && $url == "https://api.githubcopilot.com/mcp/" ]]; then
  result "MCP config has the server and the token" ok
else
  result "MCP config has the server and the token" fail "$(cat "$work/mcp.json")"
fi

if ((failures)); then
  echo "$failures case(s) failed"
  exit 1
fi
echo "All cases passed"
