#!/usr/bin/env bash
# Start an agent as a child of the calling terminal (the lead) and put it in
# the next cell of the 2-column grid in the lead's "workers" tab.
#
# Usage: bash start-worker.sh <name> <agent> <task>
#   name   what the worker does, for example fix-login-test (a-z 0-9 - _, 1-32)
#   agent  pi, claude, codex or agy
#   task   the first message; the script adds the report line to the lead
#
# Run one call at a time. Two calls at once race for the same grid cell.
# Prints {"address", "name", "tab"}.
set -euo pipefail

[ $# -eq 3 ] || { echo "usage: bash start-worker.sh <name> <agent> <task>" >&2; exit 2; }
NAME=$1 AGENT=$2 TASK=$3
LEAD=${HC_TERMINAL_ID:?run this from a terminal in the Herdr app}

REPORT="Report with: hc send $LEAD \"<result or blocker>\" when you are done or stuck."
case "$AGENT" in
  agy) ARGV=(agy -i "$TASK $REPORT") ;;  # agy -p is one-shot; -i stays interactive
  *)   ARGV=("$AGENT" "$TASK $REPORT") ;;
esac

SPACE=$(herdr-app ls | jq -r --arg t "$LEAD" \
  '.spaces[] | select(any(.tabs[].terminals[]; .terminal == $t)) | .id')
[ -n "$SPACE" ] || { echo "lead $LEAD has no pane in any space" >&2; exit 1; }

# The workers tab of the lead's space, and its terminals in ls order.
# ls lists the left column top to bottom, then the right column.
workers_tab() {
  herdr-app ls | jq -r --arg s "$SPACE" \
    '[.spaces[] | select(.id == $s) | .tabs[] | select(.name == "workers")][0] // empty
     | .id + " " + ([.terminals[].terminal] | join(" "))'
}
pane_of() {  # pane_of <terminal> <tab>: its pane id in that tab, or nothing
  herdr-app ls | jq -r --arg t "$1" --arg tab "$2" \
    '.spaces[].tabs[] | select(.id == $tab) | .terminals[] | select(.terminal == $t) | .pane'
}

read -r TAB COLS <<<"$(workers_tab)" || true

if [ -z "${TAB:-}" ]; then
  # No workers tab yet. A herdr.space label makes the app open a new tab for it.
  OUT=$(hc run --bg --json --name "$NAME" --label "herdr.space=$SPACE" "${ARGV[@]}")
  ADDR=$(jq -r .address <<<"$OUT")
  for _ in $(seq 1 15); do
    TAB=$(herdr-app ls | jq -r --arg t "$ADDR" \
      '.spaces[].tabs[] | select(any(.terminals[]; .terminal == $t)) | .id')
    [ -n "$TAB" ] && break
    sleep 1
  done
  [ -n "$TAB" ] || { echo "$ADDR never got a tab" >&2; exit 1; }
  herdr-app do tab.rename --id "$TAB" --name workers >/dev/null
else
  # Rebuild the start order: left and right columns alternate.
  read -r -a COL <<<"$COLS"
  LEFT=$(( (${#COL[@]} + 1) / 2 ))
  ORDER=()
  for ((i = 0; i < LEFT; i++)); do
    ORDER+=("${COL[i]}")
    [ -n "${COL[LEFT + i]:-}" ] && ORDER+=("${COL[LEFT + i]}")
  done
  N=${#ORDER[@]}
  # Worker 2 goes right of worker 1. Worker n goes under worker n-2.
  if [ "$N" -eq 1 ]; then ANCHOR=${ORDER[0]} DIR=right
  else ANCHOR=${ORDER[N - 2]} DIR=down; fi

  # Start it hidden: no labels, so the app gives it no pane yet.
  OUT=$(hc run --bg --json --name "$NAME" "${ARGV[@]}")
  ADDR=$(jq -r .address <<<"$OUT")

  # terminal.keep puts the terminal beside the focused pane, and the person
  # can move focus at any time. Check focus first and the tab after, and retry.
  PLACED=
  for _ in $(seq 1 20); do
    APANE=$(pane_of "$ANCHOR" "$TAB")
    if [ -n "$APANE" ]; then
      herdr-app do pane.focus --pane "$APANE" >/dev/null 2>&1 || true
      if [ "$(herdr-app status | jq -r .focused_pane)" = "$APANE" ]; then
        GOT=$(herdr-app do terminal.keep --terminal "$ADDR" --place "$DIR" 2>/dev/null \
          | jq -r '.tab // empty' || true)
        if [ "$GOT" = "$TAB" ]; then PLACED=1; break; fi
        # Wrong tab: take the pane away again and retry.
        [ -n "$GOT" ] && herdr-app do terminal.park --terminal "$ADDR" >/dev/null 2>&1 || true
      fi
    fi
    sleep 1
  done
  # keep replies "pending" and the new pane takes focus when it appears.
  # Wait for the pane, then give the person's view back to the lead.
  for _ in $(seq 1 10); do
    [ -n "$(pane_of "$ADDR" "$TAB")" ] && break
    sleep 1
  done
  sleep 1
  herdr-app do pane.focus --terminal "$LEAD" >/dev/null 2>&1 || true
  [ -n "$PLACED" ] || { echo "$ADDR ($NAME) started but has no pane" >&2; exit 1; }
fi

jq -c --arg tab "$TAB" '{address, name, tab: $tab}' <<<"$OUT"
