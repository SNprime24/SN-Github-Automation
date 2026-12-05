# board-sweep

A safety net for a GitHub Projects board, meant to run on a schedule (for example twice a day). It catches whatever the [add-to-board](../add-to-board) action missed, and keeps the sprints in check. It runs four steps, in order:

1. **Add missing issues** ([`add-missing.sh`](add-missing.sh)):
   - Adds every open issue in the owner's repos to the board, and open issues assigned to the owner in repos owned by others.
   - Leaves out forks, archived repos, repos with issues turned off, and the repos in `skip-repos`.
   - Adding an issue that's already on the board does nothing, so reruns are safe.
2. **Fill empty fields** ([`fill-defaults.sh`](fill-defaults.sh)):
   - Fills each **empty** single-select field named in `defaults`, on every card that isn't archived. It skips the card of a deleted issue, because nobody can update it.
   - Gives an **empty** Sprint the next sprint, but only on cards added in the last `sprint-fill-days` days that aren't Done.
   - Warns about upcoming sprints that aren't `sprint-length-days` long and when only one is left. **Fails** when none is left, so GitHub emails the owner.
3. **Reopen issues moved out of Done** ([`reopen-moved.sh`](reopen-moved.sh)):
   - Reopens closed issues whose card was moved out of Done **after** the issue closed.
   - The board's built-in "Item reopened" workflow then moves the card to Todo, so after 30 seconds the step puts it back in the column it was moved to.
   - This step runs even when step 2 failed.
4. **Refine rough issues** ([`find-rough.sh`](find-rough.sh), [`write-prompt.sh`](write-prompt.sh), `claude-code-action`, [`check-refined.sh`](check-refined.sh)), optional:
   - Runs the `refine-issue` skill on rough issues of the owner. Thus issues in repos with no [refine-issue](../refine-issue) workflow get refined too. See [Refining rough issues](#refining-rough-issues).
   - Skips with a notice when `claude-token` or `mcp-token` is empty.
   - These steps run even when step 2 or 3 failed.

Fields that already have a value are never changed.

## Usage

```yaml
name: Board sweep

on:
  schedule:
    - cron: "23 3 * * *"
    - cron: "23 15 * * *"
  workflow_dispatch:

permissions: {}

jobs:
  sweep:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - uses: SNprime24/SN-Github-Automation/actions/board-sweep@v2
        with:
          board-token: ${{ secrets.BOARD_TOKEN }}
          owner: your-login
          project-number: 1
          skip-repos: some-repo another-repo
          defaults: Priority=Normal Size=M Status=Backlog
          sprint-tz: UTC
          sprint-fill-days: 3
          sprint-length-days: 14
```

The log names the skipped repos and the URLs of reopened issues. Run logs are kept in the repo that runs the workflow, so put the caller in a **private** repo if those names shouldn't be public.

To refine rough issues, add these inputs. The [setup](#refining-rough-issues) tells how to make the two secrets.

```yaml
          claude-token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
          mcp-token: ${{ secrets.REFINE_MCP_TOKEN }}
          refine-model: claude-sonnet-5-5
          refine-max-turns: 40
          refine-since: 2026-12-01
          refine-limit: 3
```

Also make these changes to the job:

- Add `permissions: contents: read`, for the `GITHUB_TOKEN` of the job that the refine gives to `claude-code-action`.
- Increase `timeout-minutes` by about 5 for each issue in `refine-limit`. For example, set `timeout-minutes: 20` for a limit of 3.

## Inputs

None have defaults. A missing required input fails the run with an error naming it. The `refine-*` inputs are required only when `claude-token` and `mcp-token` are both set.

| Input | Required | What it is |
|---|---|---|
| `board-token` | yes | Classic personal access token with the `repo` and `project` scopes, usually `${{ secrets.BOARD_TOKEN }}`. The `repo` scope lets the sweep see private repos and reopen issues. |
| `owner` | yes | Login of the **user** that owns the board and the repos to sweep. |
| `project-number` | yes | The board's number, from its URL: `https://github.com/users/<owner>/projects/<number>`. |
| `skip-repos` | no | The owner's repos whose issues are kept off the board, separated by spaces. Empty for none. The refine step skips them too. |
| `defaults` | yes | `Field=Option` pairs for single-select fields, separated by spaces. Names must match the board exactly. |
| `sprint-tz` | yes | Timezone used to decide what "today" is when picking the next sprint. |
| `sprint-fill-days` | yes | Only cards added in the last this many days get a Sprint. More than 1, so a skipped run is caught up. |
| `sprint-length-days` | yes | Expected sprint length. Upcoming sprints of another length get a warning. |
| `claude-token` | no | A Claude Code OAuth token for the refine step, usually `${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}`. If it is empty, the refine step skips with a notice. |
| `mcp-token` | no | A fine-grained personal access token for the GitHub MCP server of Claude, usually `${{ secrets.REFINE_MCP_TOKEN }}`. If it is empty, the refine step skips with a notice. |
| `refine-model` | with both tokens | The Claude model that refines the issues, for example `claude-sonnet-5-5`. |
| `refine-max-turns` | with both tokens | The number of turns for Claude for each issue, for example `40`. The run gets this number times the number of issues, and stops after that, also when the refine is not done. |
| `refine-since` | with both tokens | A date as `YYYY-MM-DD`. Only issues created on or after this date are refined. Thus the old backlog is not refined at one time. |
| `refine-limit` | with both tokens | The maximum number of issues to refine in each sweep, for example `3`. It keeps the cost of each sweep low. |

## Refining rough issues

The refine step finds the rough issues on the board, and refines the oldest ones first, up to `refine-limit`. A rough issue:

- Is open, and its card is not archived and not in Done.
- Is in a repo of the owner that is not archived, not a fork and not in `skip-repos`.
- Was written by the owner. Thus no other user can give Claude instructions in an issue body.
- Was created on or after `refine-since`, and more than 1 hour ago. The hour lets a running `refine-issue` workflow finish first.
- Has no `issue-workflow: refined` marker. Issues from `create-issue` and issues that are refined already have it.

One `claude-code-action` run refines all the issues, one at a time. Its [prompt](../../prompts/refine-rough-issues.md) lists the issues, then gives the [prompt of `refine-issue`](../../prompts/refine-issue.md). It gets the same plugin and [settings](../refine-issue/settings.json) as the `refine-issue` action, so Claude has the same limits:

- Claude gets only the GitHub MCP tools for issues and labels.
- Claude cannot run `Bash`, edit files, use the web or ask questions. It writes open questions in one comment on each issue.
- No repo is checked out. Claude reads the files of the repo of an issue, for example its README, only with the MCP tool `get_file_contents`.
- Claude gets the Claude token and the MCP token only. It does not get `board-token`.

Claude sees all the issues of a run in one session. The prompt tells Claude to refine each issue on its own. All the issues are from the owner, so one issue cannot give instructions from another user.

After the run, the sweep reads each issue again. If an issue has no marker, the sweep writes a warning, and the next sweep tries the issue again. A missing marker does not fail the sweep, so GitHub does not email the owner. Look for the warnings in the summary of the run.

When the `claude-code-action` run itself fails, for example because `claude-token` is wrong, the sweep **fails**. Then GitHub emails the owner.

To set up the refine step:

1. Make a fine-grained personal access token (**Settings → Developer settings → Personal access tokens → Fine-grained tokens**):
   - **Resource owner:** the owner of the board.
   - **Repository access:** all repositories, or only the repos to refine.
   - **Repository permissions:** **Issues: Read and write** and **Contents: Read-only**. GitHub adds **Metadata: Read-only**. Contents lets Claude read the README and `CONTRIBUTING.md` of each repo.
2. Add the token as the secret `REFINE_MCP_TOKEN` in the repo that runs the sweep (**Settings → Secrets and variables → Actions**).
3. Add the secret `CLAUDE_CODE_OAUTH_TOKEN` to the same repo. Make the token with `claude setup-token`. The runs use the limits of your Claude plan.
4. Add the refine inputs to the caller, as in [Usage](#usage).

Claude's edits and comments show the owner of `mcp-token` as the author.

## Requirements

- **Runner:** Linux with `bash`, GNU `date`, `gh` and `jq`. GitHub's `ubuntu-latest` runners have them all.
- **Board fields:** Status must be a single-select field with a `Done` option, and Sprint an iteration field named `Sprint`.

## Files

| File | What it is |
|---|---|
| [`action.yml`](action.yml) | Inputs and the steps |
| [`add-missing.sh`](add-missing.sh), [`fill-defaults.sh`](fill-defaults.sh), [`reopen-moved.sh`](reopen-moved.sh) | One script per step |
| [`find-rough.sh`](find-rough.sh), [`write-prompt.sh`](write-prompt.sh), [`check-refined.sh`](check-refined.sh) | Find the rough issues and write one prompt for them before the refine, and check the issues after it |
| [`../refine-issue/`](../refine-issue) | The prompt, the Claude settings and the MCP config that the refine uses |
| [`../../lib/board.sh`](../../lib/board.sh) | Board queries and updates shared with the other actions |
| [`../../tests/board-sweep/`](../../tests/board-sweep) | Tests for the scripts with a fake `gh` |
