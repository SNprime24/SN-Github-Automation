#!/usr/bin/env bash
# Writes the GitHub MCP server config to MCP_CONFIG. The server name "github" gives the tool names that the skill uses.
set -euo pipefail

jq -n --arg auth "Bearer $MCP_TOKEN" '
  {
    mcpServers: {
      github: {
        type: "http",
        url: "https://api.githubcopilot.com/mcp/",
        headers: {
          Authorization: $auth
        }
      }
    }
  }
' >"$MCP_CONFIG"
