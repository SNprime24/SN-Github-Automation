# refine-rough-issues

Refines the rough issues of the owner on a GitHub Projects board, in all the owner's repos. It uses the `refine-issue` skill of the [`issue-workflow`](../../plugins/issue-workflow) plugin and one [`claude-code-action`](https://github.com/anthropics/claude-code-action) run. Thus issues in repos with no [refine-issue](../refine-issue) workflow get refined too.

The action runs 5 steps:

1. **Find rough issues** ([`find-rough.sh`](find-rough.sh)): finds the oldest rough issues on the board, up to `limit`. See [Which issues are rough](#which-issues-are-rough).
2. **Write the prompt and the MCP config** ([`write-prompt.sh`](write-prompt.sh)): writes one prompt for all the issues, and the GitHub MCP server config with `mcp-token`.
3. **Make an empty git repo** ([`make-git-dir.sh`](make-git-dir.sh)): makes a git repo with no files in the workspace, because `claude-code-action` sets up git there.
4. **Refine rough issues**: one `claude-code-action` run refines all the issues, one at a time.
5. **Check the refined issues** ([`check-refined.sh`](check-refined.sh)): reads each issue again. It writes a warning for each issue with no marker. The next run tries those issues again.

The action skips with a notice, and does not fail, when `claude-token` or `mcp-token` is empty. Thus you can add the job before the secrets.

## Usage

Run it on a schedule from **one** repo, for example as a second job in the caller of [board-sweep](../board-sweep). The `refine` job runs after the `sweep` job, so new issues are on the board first. It also runs when the sweep failed:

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

  refine:
    needs: sweep
    if: ${{ !cancelled() }}
    runs-on: ubuntu-latest
    timeout-minutes: 20
    permissions:
      contents: read
    steps:
      # A token of the GitHub App for the GitHub MCP server of Claude. It ends after 1 hour.
      - id: app-token
        uses: actions/create-github-app-token@v2
        with:
          app-id: ${{ vars.REFINE_APP_ID }}
          private-key: ${{ secrets.REFINE_APP_PRIVATE_KEY }}
          owner: ${{ github.repository_owner }}
          permission-issues: write
          permission-contents: read
      - uses: SNprime24/SN-Github-Automation/actions/refine-rough-issues@v2
        with:
          board-token: ${{ secrets.BOARD_TOKEN }}
          claude-token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
          mcp-token: ${{ steps.app-token.outputs.token }}
          owner: your-login
          project-number: 1
          skip-repos: some-repo another-repo
          model: claude-sonnet-5-5
          max-turns: 40
          created-since: 2026-12-01
          limit: 3
```

You can also run the `refine` job alone, with no `needs:`, in its own workflow and on its own schedule.

- **`permissions`:** set `contents: read`, for the `GITHUB_TOKEN` that the action gives to `claude-code-action`. Always set `permissions:` on the job. Without it, the `GITHUB_TOKEN` gets the default permissions of the repo.
- **`timeout-minutes`:** each refine can take some minutes. Use about 5 for each issue in `limit`, plus 5. For example, use `20` for a limit of 3.

The log names the issues it refines. Run logs are kept in the repo that runs the workflow, so put the caller in a **private** repo if those names shouldn't be public.

## Inputs

None have defaults. When both tokens are set, a missing input fails the run with an error naming it.

| Input | Required | What it is |
|---|---|---|
| `board-token` | yes | Classic personal access token with the `repo` and `project` scopes, usually `${{ secrets.BOARD_TOKEN }}`. The action uses it to find the issues on the board and to read them again after the refine. Claude does not get it. |
| `claude-token` | no | A Claude Code OAuth token, usually `${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}`. Make it with `claude setup-token`. The runs use the limits of your Claude plan. If it is empty, the action skips with a notice. |
| `mcp-token` | no | The token for the GitHub MCP server of Claude. Use a GitHub App token, usually `${{ steps.app-token.outputs.token }}`, or a fine-grained personal access token. See [Set up the tokens](#set-up-the-tokens). If it is empty, the action skips with a notice. |
| `owner` | yes | Login of the **user** that owns the board and the repos of the issues. |
| `project-number` | yes | The board's number, from its URL: `https://github.com/users/<owner>/projects/<number>`. |
| `skip-repos` | no | The owner's repos whose issues are not refined, separated by spaces. Empty for none. |
| `model` | yes | The Claude model that refines the issues, for example `claude-sonnet-5-5`. |
| `max-turns` | yes | The number of turns for Claude for each issue, for example `40`. The run gets this number times the number of issues, and stops after that, also when the refine is not done. |
| `created-since` | yes | A date as `YYYY-MM-DD`. Only issues created on or after this date are refined. Thus the old backlog is not refined at one time. |
| `limit` | yes | The maximum number of issues to refine in each run, for example `3`. It keeps the cost of each run low. |

## Outputs

| Output | What it is |
|---|---|
| `ran` | `true` when Claude ran on the issues. `false` when the action skipped. |

## Which issues are rough

A rough issue:

- Is open, and its card is not archived and not in Done.
- Is in a repo of the owner that is not archived, not a fork and not in `skip-repos`.
- Was written by the owner. Thus no other user can give Claude instructions in an issue body.
- Was created on or after `created-since`, and more than 1 hour ago. The hour lets a running `refine-issue` workflow finish first.
- Has no `issue-workflow: refined` marker. Issues from `create-issue` and issues that are refined already have it.

The action refines the oldest rough issues first.

## What Claude can do

Claude gets the same plugin and [settings](../refine-issue/settings.json) as the `refine-issue` action. Its [prompt](../../prompts/refine-rough-issues.md) lists the issues, then gives the [prompt of `refine-issue`](../../prompts/refine-issue.md).

- Claude gets only the GitHub MCP tools for issues and labels, and `get_file_contents`.
- Claude cannot run `Bash`, edit files, use the web or ask questions. It writes open questions in one comment on each issue.
- No repo is checked out. Claude reads the files of the repo of an issue, for example its README, only with `get_file_contents`.
- `claude-code-action` sets up git in the workspace, so the action makes an empty git repo there first. It has no files. If the workspace is a git repo already, the action keeps it.
- Claude gets the Claude token and the MCP token only. It does not get `board-token`.

Claude sees all the issues of a run in one session. The prompt tells Claude to refine each issue on its own. All the issues are from the owner, so one issue cannot give instructions from another user.

## When a refine fails

- **An issue has no marker after the run:** the action writes a warning, and the next run tries the issue again. The action does not fail, so GitHub does not email the owner. Look for the warnings in the summary of the run.
- **The `claude-code-action` run fails,** for example because `claude-token` is wrong: the action **fails**. Then GitHub emails the owner.

## Set up the tokens

The action needs three tokens: `board-token`, a Claude token, and a token for the GitHub MCP server of Claude (`mcp-token`). For `mcp-token`, use a **GitHub App**:

- Claude's edits and comments then show `<app-name>[bot]` as the author, not your account. The `refine-issue` skill reads new comments from the owner as change requests. With a bot author, a later refine does not read Claude's own questions as your requests.
- The token ends after 1 hour, so a token in a log is soon useless.

### 1. Make the GitHub App

1. Open **Settings → Developer settings → GitHub Apps → New GitHub App** of the owner of the board.
2. Set these fields:
   - **GitHub App name:** a name that is free on GitHub, for example `<your-login>-issue-refiner`. Comments show this name with `[bot]`.
   - **Homepage URL:** any URL, for example the URL of the repo that runs the workflow.
   - **Webhook:** clear **Active**. The App needs no events.
   - **Repository permissions:** **Issues: Read and write** and **Contents: Read-only**. GitHub adds **Metadata: Read-only**. Contents lets Claude read the README and `CONTRIBUTING.md` of each repo.
   - **Where can this GitHub App be installed?:** **Only on this account**.
3. Click **Create GitHub App**. Write down the **App ID** at the top of the page.
4. Under **Private keys**, click **Generate a private key**. Your browser downloads a `.pem` file.
5. Click **Install App** in the left menu, then **Install** next to your account. Select **All repositories**, or only the repos to refine.

### 2. Add the secrets and the variable

In the repo that runs the workflow, open **Settings → Secrets and variables → Actions**:

1. On the **Variables** tab, add `REFINE_APP_ID` with the App ID. The App ID is not a secret.
2. On the **Secrets** tab, add `REFINE_APP_PRIVATE_KEY` with all the text of the `.pem` file, from `-----BEGIN` to `-----END … KEY-----`. Then delete the `.pem` file from your computer.
3. On the **Secrets** tab, add `CLAUDE_CODE_OAUTH_TOKEN`. Make the token with `claude setup-token`. The runs use the limits of your Claude plan.
4. The repo also needs the `BOARD_TOKEN` secret, as for `board-sweep`.

### 3. Change the caller

Add the `app-token` step before the action, and give its token to `mcp-token`, as in [Usage](#usage).

### Without a GitHub App

You can use a fine-grained personal access token as `mcp-token` in place of the App token. It is quicker to set up, but Claude then writes as your account.

1. Open **Settings → Developer settings → Personal access tokens → Fine-grained tokens**, and make a token:
   - **Resource owner:** the owner of the board.
   - **Repository access:** all repositories, or only the repos to refine.
   - **Repository permissions:** **Issues: Read and write** and **Contents: Read-only**.
2. Add it as the secret `REFINE_MCP_TOKEN` in the repo that runs the workflow.
3. In the caller, remove the `app-token` step, and set `mcp-token: ${{ secrets.REFINE_MCP_TOKEN }}`.

## Requirements

- **Runner:** Linux with `bash`, GNU `date`, `gh` and `jq`. GitHub's `ubuntu-latest` runners have them all.
- **Board fields:** Status must be a single-select field. A card in its `Done` option is not refined.

## Files

| File | What it is |
|---|---|
| [`action.yml`](action.yml) | Inputs, outputs and the steps |
| [`find-rough.sh`](find-rough.sh) | Checks the inputs and finds the rough issues |
| [`write-prompt.sh`](write-prompt.sh) | Writes one prompt for all the issues from [`prompts/refine-rough-issues.md`](../../prompts/refine-rough-issues.md) |
| [`make-git-dir.sh`](make-git-dir.sh) | Makes an empty git repo in the workspace for `claude-code-action` |
| [`check-refined.sh`](check-refined.sh) | Reads each issue again after the refine |
| [`../refine-issue/`](../refine-issue) | The Claude settings and `write-mcp-config.sh` that this action uses too |
| [`../../tests/refine-rough-issues/`](../../tests/refine-rough-issues) | Tests for the scripts with a fake `gh` |
