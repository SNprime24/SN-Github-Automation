# sprint-rollover

Run at the start of each sprint. It moves unfinished cards to **Backlog** in the **next sprint**, which is the first iteration that starts after today:

- cards in **Todo** from the current sprint or an earlier one;
- cards in **Backlog** from the current sprint.

Left alone: other columns, cards with no Sprint, cards in a future sprint, archived cards, and Backlog cards from an earlier sprint.

Each moved issue in the owner's own repos gets a "Rolled over from Sprint N" comment. Issues in other people's repos, pull requests and drafts are moved without one, because comments notify people. If a comment fails, the run warns and carries on.

The rollover changes only the Status and the Sprint of a card, and adds the comment. It does not change the author or the assignees of an issue.

## Comment as a bot

The user of each token is the actor of its changes:

- `board-token` makes the board changes. With your own token, the board shows you as the actor.
- `comment-token` writes the comments. Give it a token of the GitHub App of `refine-rough-issues`, and the comments show `<app-name>[bot]` as the author. If `comment-token` is empty, `board-token` writes the comments.

The App can't make the board changes, because a GitHub App can't change a board that a user owns. The log names the actors at the start: `Board changes run as <login>`, then the actor of the comments.

To set it up:

1. Make the GitHub App, and add `REFINE_APP_ID` and `REFINE_APP_PRIVATE_KEY`, as [Set up the tokens](../refine-rough-issues/README.md#set-up-the-tokens) of `refine-rough-issues` tells. If you have them already, use them again.
2. Make sure the App is installed on all the repos with issues on the board. A comment on a repo without the App fails with a warning, and the card still moves.
3. Add the `app-token` step and `comment-token` to the caller, as in [Usage](#usage).
4. Run the workflow by hand with **dry_run** on. Make sure the log has `Comments run as the user of comment-token`.

The comments now come from the bot, so GitHub notifies you of each comment.

To also make the board changes as a bot, make a separate GitHub account for the bot. Add it to the board with the **Write** role, and give its classic token to `board-token`.

## When it acts

Cron can't count fortnights, so schedule it **weekly** on the weekday sprints start. A **scheduled** run does nothing unless a sprint starts today. Any other run, such as a manual one, skips that check, so it can catch up after a missed day.

The run fails, so GitHub emails the owner, if no sprint is running today, if no sprint starts after today, or if the board has no Status field with a Backlog option or no Sprint field.

## Usage

```yaml
name: Sprint rollover

on:
  schedule:
    - cron: "47 18 * * 4" # just after midnight on sprint-start day, in sprint-tz
  workflow_dispatch:
    inputs:
      as_of:
        description: Act as if today is this date (YYYY-MM-DD). Leave empty for today.
        type: string
        required: false
      dry_run:
        description: Only list the cards that would move
        type: boolean
        default: false

permissions: {}

jobs:
  rollover:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      # A token of the GitHub App for the comments. It ends after 1 hour.
      - id: app-token
        uses: actions/create-github-app-token@v2
        with:
          app-id: ${{ vars.REFINE_APP_ID }}
          private-key: ${{ secrets.REFINE_APP_PRIVATE_KEY }}
          owner: ${{ github.repository_owner }}
          permission-issues: write
      - uses: SNprime24/SN-Github-Automation/actions/sprint-rollover@v2
        with:
          board-token: ${{ secrets.BOARD_TOKEN }}
          comment-token: ${{ steps.app-token.outputs.token }}
          owner: your-login
          project-number: 1
          sprint-tz: UTC
          as-of: ${{ inputs.as_of }}
          dry-run: ${{ inputs.dry_run }}
```

The log lists the URLs of the moved cards. Put the caller in a **private** repo if those shouldn't be public.

## Inputs

None have defaults. A missing required input fails the run with an error naming it.

| Input | Required | What it is |
|---|---|---|
| `board-token` | yes | Classic personal access token with the `repo` and `project` scopes, usually `${{ secrets.BOARD_TOKEN }}`. Its user is the actor of the board changes. |
| `comment-token` | no | Token for the comments, usually the GitHub App token from the `app-token` step. Its user is the author of the comments. Empty to comment with `board-token`. See [Comment as a bot](#comment-as-a-bot). |
| `owner` | yes | Login of the **user** that owns the board. |
| `project-number` | yes | The board's number, from its URL: `https://github.com/users/<owner>/projects/<number>`. |
| `sprint-tz` | yes | Timezone used to decide what "today" is. |
| `as-of` | no | Act as if today is this date, `YYYY-MM-DD`. Empty for today. |
| `dry-run` | no | `true` to only list the cards that would move. Anything else, including empty, moves them. |

## Requirements

- **Runner:** Linux or macOS with `bash`, `gh` and `jq`. GitHub's `ubuntu-latest` runners have all three.
- **Board fields:** a single-select **Status** field with **Todo** and **Backlog** options, and an iteration field named **Sprint**.

## Files

| File | What it is |
|---|---|
| [`action.yml`](action.yml) | Inputs and the steps |
| [`rollover.sh`](rollover.sh) | Finds the cards and moves them |
| [`../../lib/board.sh`](../../lib/board.sh) | Board queries and updates shared with the other actions |
| [`../../tests/sprint-rollover/`](../../tests/sprint-rollover) | Tests for `rollover.sh` with a fake `gh` |
