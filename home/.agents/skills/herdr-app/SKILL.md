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

A worker can report only when its task says where to report. Put the report line in every task:

```
Report with: hc send <lead address> "<result or blocker>" when you are done or stuck.
Write a long answer to a Markdown file and send its path.
```

Use the lead's real address, for example `t2`. A worker cannot read the lead's `$HC_TERMINAL_ID`.

To make a worker a child of the lead, start it with `hc run`. Then `hc` tells the lead when the worker is blocked or ends without a report:

```bash
hc run --bg --name issues --cwd ~/code/app pi "Fix issue 12. Report with hc send $HC_TERMINAL_ID when done or stuck."
hc wait --children all       # until every child is done, or a message arrives
```

Put the first task in `hc run`. A send to an agent that is still starting can get lost. Check `first_message.sent` in the reply.

To make the worker visible in a tab, add `--label herdr.space=<space-id> --label herdr.tab=<tab-id>`. A worker without a label or a pane stays hidden.

**When you are the worker** and a message arrives as `<hc from="t2">...</hc>`, report with `hc send t2 "<result>"` when you finish or get stuck, not only to acknowledge it.

## Common mistakes

| Mistake | Fix |
|---|---|
| Stopping because `HERDR_ENV` is not set | Check `HC_TERMINAL_ID`. If it is set, you are in the app. Use this skill. |
| Using `herdr tab create` or `herdr agent start` | Those change the TUI, which the person does not see. Use `herdr-app do` and `hc`. |
| A worker task with no report line | Add `hc send <lead> ...` to the task. |
| `pkill -f <pattern>` to stop your own server | The pattern can match the person's processes. Stop by PID, or with `hc kill <t>`. |
| Closing a pane, tab or space that you did not create | Closing ends the terminals in it. Ask first. |
| Guessing IDs | Read them from `herdr-app ls` or from the command's reply. |
