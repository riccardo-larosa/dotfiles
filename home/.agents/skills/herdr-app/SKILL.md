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
- Arrange the `workers` tab as a grid with 2 columns. Add rows as workers start: 2x1, 2x2, 2x3, 2x4 and so on.

Start each worker with the bundled script. It does all four rules:

```bash
bash ~/.agents/skills/herdr-app/scripts/start-worker.sh fix-login-test pi "Fix the failing login test in tests/auth."
bash ~/.agents/skills/herdr-app/scripts/start-worker.sh review-api-docs claude "Review docs/api.md against src/api."
bash ~/.agents/skills/herdr-app/scripts/start-worker.sh update-changelog agy "Add the 2.4 entries to CHANGELOG.md."
```

The arguments are the name, the agent and the task. The agent is `pi`, `claude`, `codex` or `agy`. The task is the job only: the script adds the report line with your address. It prints the worker's address, name and tab.

Run one call at a time. Two calls at once race for the same grid cell.

The script works like this:

- **First worker.** It has no `workers` tab yet. A `herdr.space` label makes the app open a new tab, and the script names it `workers`.
- **Each next worker.** It starts hidden, with no labels. Worker 2 goes to the right of worker 1. Worker n goes under worker n-2. The script uses `terminal.keep`, which puts a terminal beside the focused pane.
- **Focus.** The script focuses the pane above the new cell and checks that focus. Then it checks that the new pane is in the `workers` tab. If the pane is in the wrong tab, the script parks it and tries again. At the end, the script focuses the lead again.
- **Existing tab.** It reads the grid from `herdr-app ls` on every call, so it also adds workers to a `workers` tab that is already open.

Labels on every worker give one row of tall columns, so the script uses a label for the first worker only.

The script does not set pane sizes. Each split halves a pane, so a 2x3 grid has a top row that is twice as high as the rows below it. The second column is also narrower. No command reports pane sizes in pixels, so `pane.resize` cannot even them out. The person drags the borders if needed.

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

Put the first task in `hc run`. A send to an agent that is still starting can get lost. With a template, check `first_message.sent` in the reply.

**When you are the worker** and a message arrives as `<hc from="t2">...</hc>`, report with `hc send t2 "<result>"` when you finish or get stuck, not only to acknowledge it.

## Common mistakes

| Mistake | Fix |
|---|---|
| Stopping because `HERDR_ENV` is not set | Check `HC_TERMINAL_ID`. If it is set, you are in the app. Use this skill. |
| Using `herdr tab create` or `herdr agent start` | Those change the TUI, which the person does not see. Use `herdr-app do` and `hc`. |
| A worker task with no report line | Add `hc send <lead> ...` to the task. |
| Starting a worker with `tab.new` or `pane.split` | The worker has no parent. Use `scripts/start-worker.sh`. |
| Labels on every worker | The tab becomes one row of tall columns. Use `scripts/start-worker.sh`. |
| Names like `worker1` | Name the job: `fix-login-test`. |
| `pkill -f <pattern>` to stop your own server | The pattern can match the person's processes. Stop by PID, or with `hc kill <t>`. |
| Closing a pane, tab or space that you did not create | Closing ends the terminals in it. Ask first. |
| Guessing IDs | Read them from `herdr-app ls` or from the command's reply. |
