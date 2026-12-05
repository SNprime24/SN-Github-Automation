#!/usr/bin/env bash
# Writes the GitHub MCP server config to MCP_CONFIG. The server name "github" gives the tool names that the skill uses.
# The server gives list_label only with the labels toolset. get_me is not available with GITHUB_TOKEN.
# MCP_TOOLSETS changes the toolsets. The refine-rough-issues action adds repos, for get_file_contents.
set -euo pipefail

jq -n --arg auth "Bearer $GITHUB_TOKEN" --arg toolsets "${MCP_TOOLSETS:-context,issues,labels}" '
  {
    mcpServers: {
      github: {
        type: "http",
        url: "https://api.githubcopilot.com/mcp/",
        headers: {
          Authorization: $auth,
          "X-MCP-Toolsets": $toolsets
        }
      }
    }
  }
' >"$MCP_CONFIG"
