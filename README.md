# SN-Github-Automation

Shared GitHub Actions workflows and actions that other repositories import, so the logic lives in one place instead of being copied into every repo. So far it holds project-board automation: putting new issues on a GitHub Projects board, filling in default field values, and the scheduled jobs that keep the board tidy.

## What's here

| Name | Kind | What it does |
|---|---|---|
| [`actions/add-to-board`](actions/add-to-board) | Composite action | Adds the issue that triggered the workflow to a project board, then fills empty **Priority**, **Size** and **Status** fields with defaults and an empty **Sprint** with the next sprint. |
| [`actions/board-sweep`](actions/board-sweep) | Composite action, scheduled | Safety net: adds open issues that aren't on the board yet, gives cards that left Backlog the sprint of the move, fills empty fields, warns when sprints run out, reopens closed issues whose card was moved out of Done, and can fill empty Start and Due dates. |
| [`actions/sprint-rollover`](actions/sprint-rollover) | Composite action, scheduled | At the start of a sprint, moves unfinished Todo and Backlog cards to Backlog in the next sprint. Has a dry run. |
| [`actions/refine-issue`](actions/refine-issue) | Composite action | Refines a new issue from the repo owner with the `refine-issue` skill and `claude-code-action`. Skips with a notice without its tokens. See [Refining new issues automatically](#refining-new-issues-automatically). |
| [`actions/refine-rough-issues`](actions/refine-rough-issues) | Composite action, scheduled | Refines the oldest rough issues of the owner on the board, in all the owner's repos, with one `claude-code-action` run. A limit keeps each run small. Skips with a notice without its tokens. |
| [`add-to-board.yml`](.github/workflows/add-to-board.yml) | This repo's caller | Calls `add-to-board@v2` and `refine-issue@v2`, so issues in this repo reach the board and get refined like issues in any other repo. |
| [`plugins/issue-workflow`](plugins/issue-workflow) | Claude Code plugin | Skills that take Claude through an issue: `start-work` (branch + In Progress on the board), `finish-work` (pull request + Review on the board), `create-issue` (makes a clear issue from a short request) and `refine-issue` (turns a rough issue into a clear task). See [Using the Claude Code plugin](#using-the-claude-code-plugin). |
| [`lint.yml`](.github/workflows/lint.yml) | This repo's CI | Lints the workflows and shell scripts here and tests the actions, on every pull request and push to `main`. |

## Using the add-to-board action

1. Add a short workflow to the repo, for example `.github/workflows/add-to-board.yml`. Triggers can't be imported, so each repo keeps this file:

   ```yaml
   name: Add to board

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
   ```

2. Add a repository secret named `BOARD_TOKEN` (**Settings → Secrets and variables → Actions**). It must be a **classic** personal access token with the `repo` and `project` scopes.
3. Open a test issue. Within a few seconds it should be on the board with the default values set.

If `BOARD_TOKEN` isn't set, each run ends with a notice instead of failing, so the workflow can be added before the secret.

**Transferred issues** need no trigger of their own. An issue moved into the repo arrives as `opened`, which adds it. Don't add `transferred` to the list. That event only reaches the repo the issue **left**, after the issue has gone, so nothing can be added from there. If a caller still lists it, the action skips it with a notice instead of failing.

The inputs have **no defaults**: each caller names its board, its default field values and its timezone, so every setting can be read and changed in the caller. They're described in the [action's README](actions/add-to-board/README.md#inputs). A run with a token but a missing input fails with an error naming it.

## Using the scheduled actions

`board-sweep`, `sprint-rollover` and `refine-rough-issues` work on the whole board, so they run on a schedule from **one** repo, not from every repo. Each action's README has a caller workflow to copy:

- [board-sweep](actions/board-sweep/README.md#usage), for example twice a day
- [sprint-rollover](actions/sprint-rollover/README.md#usage), weekly on the weekday sprints start
- [refine-rough-issues](actions/refine-rough-issues/README.md#usage), optional, for example as a second job after `board-sweep`

They need the same `BOARD_TOKEN` secret as add-to-board, and unlike add-to-board they **fail** without it, so a missing secret gets noticed. `sprint-rollover` must get the token of a bot account instead, so that its board changes and comments don't show you as the actor. See [Run it as a bot](actions/sprint-rollover/README.md#run-it-as-a-bot). Their other inputs have no defaults either.

Their logs name repos and issue URLs, and run logs are kept in the repo that runs the workflow. To keep those private, put the callers in a **private** repo. The actions can still come from this public one.

## Using the Claude Code plugin

This repo is also a Claude Code plugin marketplace. Its `issue-workflow` plugin gives Claude the same way of working in every repo:

| Skill | When | What it does |
|---|---|---|
| `start-work` | Before any code is written for an issue | Reads the issue, creates a branch named `<type>/<repo-initials>-<issue-number>-<short-slug>` (e.g. `feat/sga-24-claude-plugin`, with `<type>` from the issue type), and moves the issue's card to **In Progress** on its board. |
| `finish-work` | Automatically, as soon as the work is done (you can also ask for it) | Commits and pushes, opens a pull request that closes the issue, then moves the card to **Review** on the board. It never merges. |
| `create-issue` | When you need a new issue | Makes a clear issue from a short request, in the same format as `refine-issue`. It looks for a duplicate first, always sets an issue type, and uses the labels of the repo. It sets Priority and Size only when it is sure. Otherwise the board workflow sets the defaults. |
| `refine-issue` | Any time | Rewrites a rough issue into a summary, to-do list and definition of done, and always sets an issue type. On a refined issue, it applies the changes that you ask for in new comments, and ticks off its checkboxes as work lands. A hidden marker in the body shows which comments are new. It updates the issue directly and reports what it changed. |

**Install** (in Claude Code):

```text
/plugin marketplace add SNprime24/SN-Github-Automation
/plugin install issue-workflow@sn-github-automation
```

**Update** after a new version is released here:

```text
/plugin marketplace update sn-github-automation
/plugin update issue-workflow@sn-github-automation
```

The first command gets the new catalog. The second command installs the new plugin version. Then start a new session, or run `/reload-plugins`.

**Go back to an earlier version** if a release fails. Each release has a tag `issue-workflow-v<version>`. Install the release tag that worked, for example `issue-workflow-v1.1.0`:

```text
claude plugin marketplace remove sn-github-automation
claude plugin marketplace add SNprime24/SN-Github-Automation#issue-workflow-v1.1.0
claude plugin install issue-workflow@sn-github-automation
```

The marketplace then stays on that release. To get new releases again, remove it and add it again without `#<tag>`.

**Which board?** The skills don't name one. They use the board your own setup names. For example, add a line like this to your `~/.claude/CLAUDE.md`, which stays on your machine:

```markdown
My project board: user <login>, project <number>. Use the issue-workflow skills when you create, start and finish work on an issue.
```

Without that line, they use the board the issue's card is already on, and ask if there's more than one or none. Columns are matched by name: **In Progress**, and any column containing "Review" (such as `In Review / Testing`).

The skills use the GitHub and GitHub Projects MCP servers, and fall back to the `gh` CLI only when those aren't available. Either way, the board moves need access with the `project` scope (for `gh`: `gh auth refresh -s project`).

**Writing style.** The skills write in the style of ASD-STE100 Simplified Technical English. See [`writing-style.md`](plugins/issue-workflow/references/writing-style.md) for the rules and examples. The plugin loads these rules at the start of each session and after a compaction, with a `SessionStart` hook. Thus the rules also apply to text outside the skills, for example code comments and chat replies. You do not have to copy them into your `~/.claude/CLAUDE.md`.

## Refining new issues automatically

The [`refine-issue`](actions/refine-issue) action refines a rough issue when you open it. It runs [`claude-code-action`](https://github.com/anthropics/claude-code-action) with the `refine-issue` skill of this plugin. All its code is in this repo, so a change here reaches every caller on `@v2` after the next release.

1. Add a `refine` job to the caller of `add-to-board`, next to the `add` job. The [action's README](actions/refine-issue/README.md#usage) has the job to copy. Use a separate job, because the refine needs more time and more permissions than the `add` job.
2. Add the repository secret `CLAUDE_CODE_OAUTH_TOKEN` (**Settings → Secrets and variables → Actions**). Make the token with `claude setup-token`. The runs use the limits of your Claude plan.
3. Open a rough issue. After a few minutes, it has a clear title, body, issue type and labels.

If the secret is not set, the job ends with a notice and does not fail. Thus you can add the job to a repo without the secret.

The GitHub MCP server gets the `GITHUB_TOKEN` of the job. Claude's edits and comments show `github-actions[bot]` as the author.

The action skips issues from a different user than the repo owner, so no other user can give Claude instructions in an issue body. It also skips issues that have the `issue-workflow: refined` marker, for example issues from `create-issue`. Claude gets only the GitHub MCP tools for issues and labels, and can read the files of the repo. It cannot run `Bash`, edit files or ask questions. It writes open questions in one comment on the issue.

Repos without the `refine` job can get their rough issues refined by the [`refine-rough-issues`](actions/refine-rough-issues) action. It runs on a schedule from one repo, and refines a limited number of rough issues of the owner in each run. The [action's README](actions/refine-rough-issues/README.md) tells how to set it up.

## Versioning

Callers pin to a major version, such as `@v2`, rather than `@main`.

- **Fixes and new options that don't change behaviour** go out as `v2.x.y`. The `v2` tag moves forward to the latest `v2.x.y`, so callers on `@v2` get them automatically.
- **Breaking changes** (renamed or removed inputs, different defaults, different behaviour) go out as the next major version. Callers keep working on the old one until they choose to move.

`v2` removed every input default, so callers pass all their settings. `v1` still works as before, with the defaults, until its callers move to `v2`.

Pinning to `@main` isn't recommended, because a broken commit there would break every caller at once.

The Claude Code plugin is versioned separately, by the `version` in [`plugin.json`](plugins/issue-workflow/.claude-plugin/plugin.json). Change it only in the release commit, not in each pull request that changes the plugin. Claude Code keeps users on the cached copy until this version changes. Each plugin release has a tag `issue-workflow-v<version>` and a GitHub release with its notes.
To make a release of the Actions or the plugin, follow [`RELEASING.md`](RELEASING.md).

## Layout

```text
.claude-plugin/      The Claude Code marketplace manifest (marketplace.json)
.github/workflows/   Reusable workflows (on: workflow_call) and this repo's own workflows
actions/<name>/      One composite action per folder: action.yml, its scripts and a short README
plugins/<name>/      One Claude Code plugin per folder: .claude-plugin/plugin.json and its skills
lib/                 Shell helpers shared by the actions: board.sh (board queries and updates), require-inputs.sh,
                     render-prompt.sh (fills in a prompt from prompts/)
prompts/             The prompts for Claude that the actions use, with {{NAME}} placeholders
tests/<name>/        Tests for the action of the same name, as test-*.sh
tests/lib/           The fake gh, the shared test setup, and the tests for lib/
```

New additions go where they fit:

- **A step other workflows can use** → a new folder under `actions/`, named after what it does (for example `actions/add-to-board/`).
- **A whole job other repos call** → a reusable workflow in `.github/workflows/`.
- **A prompt for Claude** → a new file in `prompts/`. Fill it in with `lib/render-prompt.sh`.

Each new action or workflow also gets a row in [What's here](#whats-here). Its tests go in `tests/<name>/test-*.sh`, which `lint.yml` runs without being edited.

Comments stay to one line. Names should say what the code does.

## Development

Every pull request runs [`lint.yml`](.github/workflows/lint.yml):

- **actionlint** on the workflows, which also runs shellcheck on their `run:` blocks
- **shellcheck** on the scripts in `lib/`, `actions/` and `tests/`
- **Every `tests/*/test-*.sh`**, which run the scripts against a fake `gh` and check exactly which changes they make
- **The no-token checks:** add-to-board and refine-issue must skip without a token, and board-sweep and sprint-rollover must fail
- **The plugin manifests and `actions/*/settings.json`** must be valid JSON. For a fuller check, run `claude plugin validate .` and `claude plugin validate plugins/issue-workflow` locally

The script tests can also be run locally with bash and jq:

```bash
for test in tests/*/test-*.sh; do bash "$test"; done
```

## Requirements

- The repo must be **public** before public repositories can use its actions. Actions in a private repo can only be used by other private repos of the same owner, and only when **Settings → Actions → General → Access** allows it.
- Every repo that uses the board automation needs its own `BOARD_TOKEN` secret. Personal accounts have no shared Actions secrets.
