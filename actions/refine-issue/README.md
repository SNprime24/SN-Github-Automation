# refine-issue

Refines a new issue with the `refine-issue` skill of the [`issue-workflow`](../../plugins/issue-workflow) plugin. The action runs [`claude-code-action`](https://github.com/anthropics/claude-code-action). Claude gives the issue a clear title, a summary, a to-do list, a definition of done, an issue type and labels.

The action skips the issue with a notice, and does not fail, in these cases:

- The event is not `issues` with the action `opened`.
- A different user than the repo owner wrote the issue. Thus no other user can give Claude instructions in an issue body.
- The issue body has the `issue-workflow: refined` marker, for example an issue from `create-issue`.
- `claude-token` is empty.

## Usage

Add a `refine` job to the caller of [`add-to-board`](../add-to-board), next to its `add` job. Use a separate job, because the refine needs more time and more permissions than the `add` job:

```yaml
name: New issue

on:
  issues:
    types: [opened, reopened]

permissions: {}

jobs:
  add:
    runs-on: ubuntu-latest
    timeout-minutes: 2
    steps:
      - uses: SNprime24/SN-Github-Automation/actions/add-to-board@v2
        with:
          board-token: ${{ secrets.BOARD_TOKEN }}
          owner: your-login
          project-number: 1
          defaults: Priority=Normal Size=M Status=Backlog
          sprint-tz: UTC

  refine:
    runs-on: ubuntu-latest
    timeout-minutes: 15
    permissions:
      contents: read
      issues: write
    steps:
      - uses: SNprime24/SN-Github-Automation/actions/refine-issue@v2
        with:
          claude-token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
          model: claude-sonnet-5-5
          max-turns: 40
```

Always set `permissions:` on the job. Without it, the `GITHUB_TOKEN` of the job gets the default permissions of the repo, and these can include write access to everything.

A repo without the `CLAUDE_CODE_OAUTH_TOKEN` secret can have the same job. The job ends with a notice. The [main README](../../README.md#refining-new-issues-automatically) tells how to add the secret and test the job.

## Inputs

None have defaults. A run with `claude-token` and a missing input fails with an error naming it.

| Input | Required | What it is |
|---|---|---|
| `claude-token` | no | A Claude Code OAuth token, usually `${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}`. Make it with `claude setup-token`. The runs use the limits of your Claude plan. If it is empty, the action skips with a notice. |
| `model` | yes | The Claude model that refines the issue, for example `claude-sonnet-5-5`. |
| `max-turns` | yes | The maximum number of turns for Claude, for example `40`. A turn is one reply of Claude, often with a tool call. The run stops after this number, also when the refine is not done. A higher number costs more. |

## Outputs

| Output | What it is |
|---|---|
| `ran` | `true` when Claude ran on the issue. `false` when the action skipped. |

## What Claude can do

- Claude gets the GitHub MCP server with the `GITHUB_TOKEN` of the job, and only its issue and label tools. Thus its edits and comments show `github-actions[bot]` as the author.
- The token has only the permissions of the job, and it expires when the job ends.
- Claude can read the files of the repo. Its MCP server has no `repos` toolset, so the `get_file_contents` tool in `settings.json` is not available here. The [`refine-rough-issues`](../refine-rough-issues) action uses that tool.
- Claude cannot run `Bash`, edit files, use the web or ask questions.
- Claude writes open questions in one comment on the issue.
- Claude does not change the project board. The `add-to-board` action sets the board fields.

To change what Claude does, change [`prompts/refine-issue.md`](../../prompts/refine-issue.md). The [`refine-rough-issues`](../refine-rough-issues) action uses it too. To change the tools that Claude can use, change the `allow` and `deny` lists in [`settings.json`](settings.json).

## Requirements

- **Runner:** Linux with `bash` and `jq`. GitHub's `ubuntu-latest` runners have both.
- **Trigger:** an `issues` event. The action refines only on `opened`, and skips `reopened` with a notice.
- **Job permissions:** `contents: read` and `issues: write`, for the `GITHUB_TOKEN` of `claude-code-action` and the GitHub MCP server.

## Files

| File | What it is |
|---|---|
| [`action.yml`](action.yml) | Inputs, outputs and the steps |
| [`check-issue.sh`](check-issue.sh) | Decides if the action refines the issue, or skips it with a notice |
| [`../../prompts/refine-issue.md`](../../prompts/refine-issue.md) | The prompt for Claude. `refine-rough-issues` uses it too. |
| [`settings.json`](settings.json) | Claude Code settings: the tools that Claude can and cannot use |
| [`write-prompt.sh`](write-prompt.sh) | Fills in the prompt with [`lib/render-prompt.sh`](../../lib/render-prompt.sh) and writes it to the step outputs |
| [`write-mcp-config.sh`](write-mcp-config.sh) | Writes the GitHub MCP server config with the `GITHUB_TOKEN` and the toolsets. `MCP_TOOLSETS` changes the toolsets. |
| [`../../tests/refine-issue/`](../../tests/refine-issue) | Tests for the scripts |
