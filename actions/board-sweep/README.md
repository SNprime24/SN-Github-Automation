# board-sweep

A safety net for a GitHub Projects board, meant to run on a schedule (for example twice a day). It catches whatever the [add-to-board](../add-to-board) action missed, and keeps the sprints in check. It runs five steps, in order:

1. **Add missing issues** ([`add-missing.sh`](add-missing.sh)):
   - Adds every open issue in the owner's repos to the board, and open issues assigned to the owner in repos owned by others.
   - Leaves out forks, archived repos, repos with issues turned off, and the repos in `skip-repos`.
   - Adding an issue that's already on the board does nothing, so reruns are safe.
2. **Set the Sprint of cards moved out of Backlog** ([`set-moved-sprint.sh`](set-moved-sprint.sh)):
   - New cards get the next sprint. When a card moves out of Backlog into any other column, this step sets its Sprint to the sprint that ran on the day of the move, in `sprint-tz`. It replaces any value the card had.
   - It reads each issue's status timeline, because a card move starts no workflow on a personal board. So the Sprint changes at the next sweep, not at the move.
   - It does each move once. If the Sprint changed after the move, by hand or by an earlier sweep, the step leaves it.
   - It looks only at moves in the last `sprint-fill-days` days, so it does not change moves from before this step existed.
   - It does not change cards that are in Backlog now, for example cards that `sprint-rollover` moved back. Moves between other columns do not count.
   - If no sprint ran on the day of the move, the Sprint stays as it is and the step logs a warning.
3. **Fill empty fields** ([`fill-defaults.sh`](fill-defaults.sh)):
   - Fills each **empty** single-select field named in `defaults`, on every card that isn't archived. It skips the card of a deleted issue, because nobody can update it.
   - Gives an **empty** Sprint the next sprint, but only on cards added in the last `sprint-fill-days` days that aren't Done.
   - Warns about upcoming sprints that aren't `sprint-length-days` long and when only one is left. **Fails** when none is left, so GitHub emails the owner.
4. **Reopen issues moved out of Done** ([`reopen-moved.sh`](reopen-moved.sh)):
   - Reopens closed issues whose card was moved out of Done **after** the issue closed.
   - The board's built-in "Item reopened" workflow then moves the card to Todo, so after 30 seconds the step puts it back in the column it was moved to.
   - This step runs even when step 3 failed.
5. **Fill empty Start date and Due date** ([`fill-dates.sh`](fill-dates.sh)), only when `start-date-field` or `due-date-field` is set:
   - **Start date:** if it is empty and the card is in a column after Todo, the step sets the day of the card's first move out of Backlog or Todo.
   - **Due date:** if it is empty and the card is in Done, the step sets the day of the card's last move into Done.
   - A closed issue in Done with no such move, for example one added to the board in Done, gets the day the issue closed.
   - The days come from each issue's status timeline, in `sprint-tz`. So they are correct, but they appear only after the next sweep.
   - It fills cards that were already in those columns before this step existed. Dates that are set, by hand or by an earlier sweep, never change.
   - This step runs even when an earlier step failed.

Fields that already have a value are never changed, except the Sprint of a card that left Backlog (step 2).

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
          start-date-field: Start date
          due-date-field: Due date
```

The log names the skipped repos, the URLs of reopened issues and the URLs of cards with new dates. Run logs are kept in the repo that runs the workflow, so put the caller in a **private** repo if those names shouldn't be public.

## Inputs

None have defaults. A missing required input fails the run with an error naming it.

| Input | Required | What it is |
|---|---|---|
| `board-token` | yes | Classic personal access token with the `repo` and `project` scopes, usually `${{ secrets.BOARD_TOKEN }}`. The `repo` scope lets the sweep see private repos and reopen issues. |
| `owner` | yes | Login of the **user** that owns the board and the repos to sweep. |
| `project-number` | yes | The board's number, from its URL: `https://github.com/users/<owner>/projects/<number>`. |
| `skip-repos` | no | The owner's repos whose issues are kept off the board, separated by spaces. Empty for none. |
| `defaults` | yes | `Field=Option` pairs for single-select fields, separated by spaces. Names must match the board exactly. |
| `sprint-tz` | yes | Timezone used to decide what "today" is when picking the next sprint, and on which day a card's status changed. |
| `sprint-fill-days` | yes | Only cards added in the last this many days get a Sprint, and only moves out of Backlog in the last this many days get the sprint of the move. More than 1, so a skipped run is caught up. |
| `sprint-length-days` | yes | Expected sprint length. Upcoming sprints of another length get a warning. |
| `start-date-field` | no | Name of the board's date field for the day work started, for example `Start date`. Empty for none: then Start dates are not filled. |
| `due-date-field` | no | Name of the board's date field for the day work finished, for example `Due date`. Empty for none: then Due dates are not filled. |

## Requirements

- **Runner:** Linux with `bash`, GNU `date`, `gh` and `jq`. GitHub's `ubuntu-latest` runners have them all.
- **Board fields:** Status must be a single-select field with a `Done` option, and Sprint an iteration field named `Sprint`. The fields in `start-date-field` and `due-date-field` must be date fields. A name that is not a date field on the board gets a warning.

## Files

| File | What it is |
|---|---|
| [`action.yml`](action.yml) | Inputs and the steps |
| [`add-missing.sh`](add-missing.sh), [`set-moved-sprint.sh`](set-moved-sprint.sh), [`fill-defaults.sh`](fill-defaults.sh), [`reopen-moved.sh`](reopen-moved.sh), [`fill-dates.sh`](fill-dates.sh) | One script per step |
| [`../../lib/board.sh`](../../lib/board.sh) | Board queries and updates shared with the other actions |
| [`../../tests/board-sweep/`](../../tests/board-sweep) | Tests for the scripts with a fake `gh` |
