# refine-issue

Refines a new issue with the `refine-issue` skill of the [`issue-workflow`](../../plugins/issue-workflow) plugin. The action runs [`claude-code-action`](https://github.com/anthropics/claude-code-action). Claude gives the issue a clear title, a summary, a to-do list, a definition of done, an issue type and labels.

The action skips the issue with a notice, and does not fail, in these cases:

- The event is not `issues` with the action `opened`.
- A different user than the repo owner wrote the issue. Thus no other user can give Claude instructions in an issue body.
- The issue body has the `issue-workflow: refined` marker, for example an issue from `create-issue`.
- `claude-token` or `mcp-token` is empty.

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
          mcp-token: ${{ secrets.REFINE_MCP_TOKEN }}
          model: claude-sonnet-5-5
          max-turns: 40
```

A repo without the 2 secrets can have the same job. The job ends with a notice. The [main README](../../README.md#refining-new-issues-automatically) tells how to add the secrets and test the job.

## Inputs

None have defaults. A run with both tokens and a missing input fails with an error naming it.

| Input | Required | What it is |
|---|---|---|
| `claude-token` | no | A Claude Code OAuth token, usually `${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}`. Make it with `claude setup-token`. The runs use the limits of your Claude plan. If it is empty, the action skips with a notice. |
| `mcp-token` | no | A fine-grained personal access token for the GitHub MCP server, usually `${{ secrets.REFINE_MCP_TOKEN }}`. Give it access to the repo, with **Issues: Read and write**. If it is empty, the action skips with a notice. |
| `model` | yes | The Claude model that refines the issue, for example `claude-sonnet-5-5`. |
| `max-turns` | yes | The maximum number of turns for Claude, for example `40`. A turn is one reply of Claude, often with a tool call. The run stops after this number, also when the refine is not done. A higher number costs more. |

## Outputs

| Output | What it is |
|---|---|
| `ran` | `true` when Claude ran on the issue. `false` when the action skipped. |

## What Claude can do

- Claude gets the GitHub MCP server with `mcp-token`, and only its issue and label tools.
- Claude can read the files of the repo.
- Claude cannot run `Bash`, edit files, use the web or ask questions.
- Claude writes open questions in one comment on the issue.
- Claude does not change the project board. The `add-to-board` action sets the board fields.

To change what Claude does, change [`prompt.md`](prompt.md). To change the tools that Claude can use, change the `allow` and `deny` lists in [`settings.json`](settings.json).

## Requirements

- **Runner:** Linux with `bash` and `jq`. GitHub's `ubuntu-latest` runners have both.
- **Trigger:** an `issues` event. The action refines only on `opened`, and skips `reopened` with a notice.
- **Job permissions:** `contents: read` and `issues: write`, for the `GITHUB_TOKEN` of `claude-code-action`.

## Files

| File | What it is |
|---|---|
| [`action.yml`](action.yml) | Inputs, outputs and the steps |
| [`check-issue.sh`](check-issue.sh) | Decides if the action refines the issue, or skips it with a notice |
| [`prompt.md`](prompt.md) | The prompt for Claude |
| [`settings.json`](settings.json) | Claude Code settings: the tools that Claude can and cannot use |
| [`write-prompt.sh`](write-prompt.sh) | Fills in the issue number and repo in the prompt |
| [`write-mcp-config.sh`](write-mcp-config.sh) | Writes the GitHub MCP server config with `mcp-token` |
| [`../../tests/refine-issue/`](../../tests/refine-issue) | Tests for the scripts |
