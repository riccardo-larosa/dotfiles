---
name: herdr-app
description: Use when HC_TERMINAL_ID is set, when the user mentions the Herdr app, Herdr desktop, spaces, tabs, panes, workers, a lead agent, or a terminal address like t5, or when the herdr skill stops because HERDR_ENV is not set. Covers listing the window, opening tabs and splits, starting agents, and sending messages between terminals with herdr-app and hc.
---

# Herdr desktop app (herdr-app and hc)

Herdr has two products. Check which one you are in before you run anything.

| | Desktop app (this skill) | TUI (the `herdr` skill) |
|---|---|---|
| Variable in each pane | `HC_TERMINAL_ID`, for example `t2` | `HERDR_ENV=1`, `HERDR_PANE_ID` |
| Layout command | `herdr-app` | `herdr` |
| Terminals and agents | `hc` | `herdr agent`, `herdr pane` |
| IDs | `t7`, `p12...`, `sp...`, `tb...` | `w1`, `w1:t1`, `w1:p1` |

```bash
echo "HC_TERMINAL_ID=${HC_TERMINAL_ID:-unset} HERDR_ENV=${HERDR_ENV:-unset}"
```

If `HC_TERMINAL_ID` is set, use this skill. In the app, `HERDR_ENV` is never set. That is normal, and it does not mean that you are outside Herdr. Do not use the `herdr` or `rex` commands here: `herdr` talks to the TUI server, which is a different set of terminals.

Your own address is `$HC_TERMINAL_ID`. Both binaries print their full manuals, which follow the installed version. Read the one you need before an unfamiliar command:

```bash
herdr-app --skill    # the window: spaces, tabs, panes
hc --skill           # terminals and agents: run, read, send, wait
```

If `hc` is not on PATH, it is `~/.local/bin/herdr-core`.

## Quick reference

**See the window (read-only).** `herdr-app ls` prints spaces, then tabs, then terminals, with pane IDs:

```bash
herdr-app ls
herdr-app ls | jq -r '.spaces[] | .name, (.tabs[] | "  tab \(.name)", (.terminals[] | "    \(.terminal) \(.app // "shell") \(.status // "-")"))'
herdr-app status     # layout, focus, errors
herdr-app commands   # every command and its arguments
```

**Change the window.** These change what the person sees. Do them only when asked. Pass `--focus false` so that the person's view stays where it is:

```bash
herdr-app do tab.new --name workers --space <space-id> --folder <path> --argv '["pi"]' --focus false
herdr-app do pane.split --direction right --pane <pane-id> --argv '["zsh","-lic","pnpm dev"]'
herdr-app do pane.rename --pane <pane-id> --name "dev servers"
```

`tab.new` returns the space, tab and terminal, but no pane ID. Read the pane ID from `herdr-app ls`. `pane.split` returns `{pane, terminal}`.

**Talk to other terminals:**

```bash
hc ls                        # live terminals
hc read t5                   # screen and history
hc send t5 "text"            # paste the text and press Enter
hc send --wait t5 "text"     # send, then wait until it settles
hc wait t5                   # wait until it stops working
hc keys t5 esc               # press keys: esc, enter, ctrl+c
hc interrupt t5              # stop its current turn
hc kill t5                   # end its program
```

## Lead and workers

Every worker that you start follows these rules:

- Start it with `hc run --bg`. Only `hc run` makes the worker your child. `tab.new`, `pane.split` and `terminal.open` start a terminal with no parent. Then `hc wait --children` does not see it, and nothing tells you when it is blocked.
- Put it in the tab called `workers` in your own space.
- Give it a `--name` that says what it does, for example `fix-login-test` or `review-api-docs`. Do not use `worker1` or `w2`. A name has 1 to 32 characters from `a-z 0-9 - _`. It is unique among live terminals.
- Arrange the `workers` tab as a grid:

| Workers | Grid |
|---|---|
| 1 | One pane |
| 2 | 2 columns, 1 row |
| 3 or 4 | 2 columns, 2 rows |
| 5 or 6 | 3 columns, 2 rows |
| 7 or more | More columns, 2 rows |

The `herdr.space` and `herdr.tab` labels add each worker as a new column. Four labelled workers make four tall columns. Use the labels for the top row only. Start each bottom-row worker hidden, with no labels. Then put it under a top-row worker with `terminal.keep`.

```bash
LEAD=$HC_TERMINAL_ID
SPACE=$(herdr-app ls | jq -r --arg t "$LEAD" '.spaces[] | select(any(.tabs[].terminals[]; .terminal == $t)) | .id')
tab_id() { herdr-app ls | jq -r --arg s "$SPACE" '.spaces[] | select(.id == $s) | .tabs[] | select(.name == "workers") | .id' | head -1; }
REPORT="Report with: hc send $LEAD \"<result or blocker>\" when you are done or stuck."

# Top row. With no workers tab yet, the app makes a new tab for the first worker.
TAB=$(tab_id)
TOP1=$(hc run --bg --json --name fix-login-test --label herdr.space=$SPACE ${TAB:+--label herdr.tab=$TAB} \
  pi "Fix the failing login test in tests/auth. $REPORT" | jq -r .address)
sleep 2
if [ -z "$TAB" ]; then
  NEW=$(herdr-app ls | jq -r --arg t "$TOP1" '.spaces[].tabs[] | select(any(.terminals[]; .terminal == $t)) | .id')
  herdr-app do tab.rename --id "$NEW" --name workers
  TAB=$NEW
fi
TOP2=$(hc run --bg --json --name review-api-docs --label herdr.space=$SPACE --label herdr.tab=$TAB \
  pi "Review docs/api.md against src/api. $REPORT" | jq -r .address)

# Bottom row. Start hidden, then keep it under a top-row worker.
BOT=$(hc run --bg --json --name update-changelog pi "Add the 2.4 entries to CHANGELOG.md. $REPORT" | jq -r .address)
herdr-app do pane.focus --terminal "$TOP1"
until herdr-app do terminal.keep --terminal "$BOT" --place down | jq -e '.error == null' >/dev/null; do sleep 1; done
herdr-app do pane.focus --terminal "$LEAD"   # give the person's view back
```

`terminal.keep` puts the new pane beside the focused pane. That moves the person's view to the `workers` tab, so focus the lead again when you finish. The app needs about a second to see a new terminal. Until then, `terminal.keep` returns `no running terminal`, and the loop tries again.

To add a worker to a full grid, use the grid table for the new count. Add a top-row worker with the labels to get a new column. Then put the next workers under the top-row panes that have nothing below them.

A worker can report only when its task says where to report. Put the report line in every task:

```
Report with: hc send <lead address> "<result or blocker>" when you are done or stuck.
Write a long answer to a Markdown file and send its path.
```

Use the lead's real address, for example `t2`. A worker cannot read the lead's `$HC_TERMINAL_ID`.

Wait for the workers with one call. It returns when every child is done, or when a message arrives:

```bash
hc wait --children all
```

Put the first task in `hc run`. A send to an agent that is still starting can get lost. Check `first_message.sent` in the reply.

**When you are the worker** and a message arrives as `<hc from="t2">...</hc>`, report with `hc send t2 "<result>"` when you finish or get stuck, not only to acknowledge it.

## Common mistakes

| Mistake | Fix |
|---|---|
| Stopping because `HERDR_ENV` is not set | Check `HC_TERMINAL_ID`. If it is set, you are in the app. Use this skill. |
| Using `herdr tab create` or `herdr agent start` | Those change the TUI, which the person does not see. Use `herdr-app do` and `hc`. |
| A worker task with no report line | Add `hc send <lead> ...` to the task. |
| Starting a worker with `tab.new` or `pane.split` | The worker has no parent. Start it with `hc run --bg` and place it as in Lead and workers. |
| Labels on every worker | The tab becomes one row of tall columns. Use labels for the top row only. |
| Names like `worker1` | Name the job: `fix-login-test`. |
| `pkill -f <pattern>` to stop your own server | The pattern can match the person's processes. Stop by PID, or with `hc kill <t>`. |
| Closing a pane, tab or space that you did not create | Closing ends the terminals in it. Ask first. |
| Guessing IDs | Read them from `herdr-app ls` or from the command's reply. |
