#!/usr/bin/env bash
# Writes the GitHub MCP server config to MCP_CONFIG. The server name "github" gives the tool names that the skill uses.
# The server gives list_label only with the labels toolset. get_me is not available with GITHUB_TOKEN.
set -euo pipefail

jq -n --arg auth "Bearer $GITHUB_TOKEN" '
  {
    mcpServers: {
      github: {
        type: "http",
        url: "https://api.githubcopilot.com/mcp/",
        headers: {
          Authorization: $auth,
          "X-MCP-Toolsets": "context,issues,labels"
        }
      }
    }
  }
' >"$MCP_CONFIG"
