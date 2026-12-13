#!/bin/bash
#
# herdr: restore plugins and agent integrations, and report drift.
#
#   setup/herdr.sh restore   install the plugins in packages/herdr-plugins and any
#                            missing agent integrations, then reload config.toml
#                            in a running server (safe to re-run)
#   setup/herdr.sh check     read-only. Prints one line per result, each starting
#                            with ok, warn or fail. doctor.sh formats them.
#
# The list is the trust decision: `herdr plugin install` runs each plugin's build
# scripts on this machine, so restore passes --yes and does not ask again.
#
# Test override: HERDR_PLUGINS_FILE replaces the plugin list. The config path
# follows herdr: ${XDG_CONFIG_HOME:-$HOME/.config}/herdr/config.toml.

DOTFILES="$(cd "$(dirname "$0")/.." && pwd)"
PLUGINS_FILE="${HERDR_PLUGINS_FILE:-$DOTFILES/packages/herdr-plugins}"
CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/herdr/config.toml"
PI_HOOK="$HOME/.pi/agent/extensions/herdr-agent-state.ts"
CLAUDE_HOOK="$HOME/.claude/hooks/herdr-agent-state.sh"

have() { command -v "$1" >/dev/null 2>&1; }

# Print "<source> [ref]" for each list line. Skips blank lines and comments.
listed_plugins() {
  [ -f "$PLUGINS_FILE" ] || return 0
  tr -d '\r' < "$PLUGINS_FILE" |
    sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' |
    grep -v '^$'
}

# From `herdr plugin list --json` on stdin, print "<plugin_id> <owner/repo[/subdir]>"
# (lowercase source) for each plugin installed from GitHub. Linked plugins are skipped.
installed_plugins() {
  jq -r '.result.plugins[]
    | select(.source.kind == "github")
    | "\(.plugin_id) \([.source.owner, .source.repo, .source.subdir]
        | map(select(. != null and . != "")) | join("/") | ascii_downcase)"'
}

# Print the plugin id behind every [[keys.command]] block with type = "plugin_action".
# The id is the command up to its last dot: "persiyanov.reviewr.toggle" -> "persiyanov.reviewr".
bound_plugin_ids() {
  [ -f "$CONFIG_FILE" ] || return 0
  awk '
    function value(line) {
      sub(/^[^=]*=[ \t]*/, "", line); sub(/[ \t]*#.*$/, "", line)
      gsub(/["\047 \t\r]/, "", line); return line
    }
    function flush() {
      if (type == "plugin_action" && cmd != "") { sub(/\.[^.]*$/, "", cmd); print cmd }
      type = ""; cmd = ""
    }
    /^[ \t]*\[/ { flush(); inblock = ($0 ~ /^[ \t]*\[\[keys\.command\]\]/); next }
    inblock && /^[ \t]*type[ \t]*=/    { type = value($0) }
    inblock && /^[ \t]*command[ \t]*=/ { cmd = value($0) }
    END { flush() }
  ' "$CONFIG_FILE" | sort -u
}

# Install only the Claude hook script. `herdr integration install claude` also edits
# ~/.claude/settings.json. Ours is tracked and already has the hook entry, written with
# $HOME. herdr does not recognise that form, so it adds a second entry with an absolute
# path: Claude then runs the hook twice, and the tracked file gets a /Users/ path.
# restore finds our entry by the script name. The entry runs the script only if it
# exists, so a machine with only the Herdr app starts Claude without a hook error.
# herdr's own script is portable, so generate it in a scratch HOME and copy that one file.
install_claude_hook_script() {
  local tmp rc=1
  tmp="$(mktemp -d)" || return 1
  mkdir -p "$tmp/.claude"
  if HOME="$tmp" herdr integration install claude </dev/null >/dev/null 2>&1 \
    && [ -f "$tmp/.claude/hooks/herdr-agent-state.sh" ]; then
    mkdir -p "$(dirname "$CLAUDE_HOOK")"
    cp "$tmp/.claude/hooks/herdr-agent-state.sh" "$CLAUDE_HOOK" && chmod +x "$CLAUDE_HOOK" && rc=0
  fi
  rm -rf "$tmp"
  return $rc
}

# A running server reads config.toml at start and on reload. restore may have
# installed the plugins that config.toml binds keys to, so reload once at the end.
# With no server running there is nothing to reload: the next start reads it.
reload_server() {
  echo "herdr server:"
  if ! herdr status server 2>/dev/null | grep -q '^status: running'; then
    echo "  - no server running; config.toml loads at the next start"
    return 0
  fi
  if herdr server reload-config </dev/null >/dev/null 2>&1; then
    echo "  ✓ config.toml reloaded"
  else
    echo "  ✗ reload-config failed" >&2
    return 1
  fi
}

restore() {
  if ! have herdr; then
    echo "herdr is not on PATH. Install it first (see README, Prerequisites)." >&2
    return 1
  fi
  if ! have jq; then echo "jq is required (brew install jq)." >&2; return 1; fi

  local json installed status=0 src ref args
  if ! json="$(herdr plugin list --json)"; then
    echo "Could not read the installed plugins from herdr." >&2
    return 1
  fi
  installed="$(printf '%s' "$json" | installed_plugins | cut -d' ' -f2)"

  echo "herdr plugins:"
  while read -r src ref; do
    [ -z "$src" ] && continue
    if printf '%s\n' "$installed" | grep -qixF "$src"; then
      echo "  ✓ $src (already installed)"
      continue
    fi
    args=()
    [ -n "$ref" ] && args=(--ref "$ref")
    echo "  installing $src${ref:+ @ $ref}"
    if herdr plugin install "$src" "${args[@]}" --yes </dev/null; then
      echo "  ✓ $src"
    else
      echo "  ✗ $src failed to install" >&2
      status=1
    fi
  done < <(listed_plugins)

  echo "herdr agent integrations:"
  if [ -f "$PI_HOOK" ]; then
    echo "  ✓ pi (already installed)"
  elif [ ! -d "$HOME/.pi/agent/extensions" ]; then
    # herdr refuses without this directory. ./install.sh creates it by linking our extensions.
    echo "  - pi: ~/.pi/agent/extensions not found; run ./install.sh, then restore again"
  else
    herdr integration install pi </dev/null && echo "  ✓ pi" || { echo "  ✗ pi failed" >&2; status=1; }
  fi
  if [ -d "$HOME/.claude" ]; then
    if [ -f "$CLAUDE_HOOK" ]; then
      echo "  ✓ claude (already installed)"
    elif grep -qs 'herdr-agent-state.sh' "$HOME/.claude/settings.json"; then
      install_claude_hook_script && echo "  ✓ claude (hook script only; settings.json already has the entry)" \
        || { echo "  ✗ claude failed" >&2; status=1; }
    else
      herdr integration install claude </dev/null && echo "  ✓ claude" || { echo "  ✗ claude failed" >&2; status=1; }
    fi
  fi

  reload_server || status=1
  return $status
}

check() {
  if ! have herdr; then
    echo "warn herdr not on PATH (install: curl -fsSL https://herdr.dev/install.sh | sh, or brew install herdr)"
    return 0
  fi
  echo "ok herdr on PATH ($(herdr --version 2>/dev/null | head -1))"

  local out
  if out="$(herdr config check 2>&1)"; then
    echo "ok config.toml valid"
  else
    echo "fail herdr config check failed: $(printf '%s' "$out" | tr '\n' ' ')"
  fi

  [ -f "$PI_HOOK" ] && echo "ok pi integration installed" \
    || echo "warn pi integration missing (run: setup/herdr.sh restore)"
  if [ -d "$HOME/.claude" ]; then
    [ -f "$CLAUDE_HOOK" ] && echo "ok claude integration installed" \
      || echo "warn claude integration missing (run: setup/herdr.sh restore)"
  fi

  if ! have jq; then echo "warn jq missing: skipped the plugin checks"; return 0; fi
  local json pairs ids src id problems=0
  if ! json="$(herdr plugin list --json 2>/dev/null)" || ! pairs="$(printf '%s' "$json" | installed_plugins 2>/dev/null)"; then
    echo "warn could not read the installed plugins (is the herdr server reachable?)"
    return 0
  fi
  ids="$(printf '%s' "$json" | jq -r '.result.plugins[].plugin_id')"

  # Listed but not installed.
  while read -r src _; do
    [ -z "$src" ] && continue
    if ! printf '%s\n' "$pairs" | cut -d' ' -f2 | grep -qixF "$src"; then
      echo "warn plugin not installed: $src (run: setup/herdr.sh restore)"
      problems=$((problems + 1))
    fi
  done < <(listed_plugins)

  # Installed from GitHub but not listed.
  local listed
  listed="$(listed_plugins | cut -d' ' -f1)"
  while read -r id src; do
    [ -z "$id" ] && continue
    if ! printf '%s\n' "$listed" | grep -qixF "$src"; then
      echo "warn plugin installed but not in packages/herdr-plugins: $src (add it, or: herdr plugin uninstall $id)"
      problems=$((problems + 1))
    fi
  done <<< "$pairs"

  # Keybindings that point at a plugin that is not installed.
  while read -r id; do
    [ -z "$id" ] && continue
    if ! printf '%s\n' "$ids" | grep -qxF "$id"; then
      echo "warn config.toml binds a key to a plugin that is not installed: $id (run: setup/herdr.sh restore)"
      problems=$((problems + 1))
    fi
  done < <(bound_plugin_ids)

  if [ "$problems" -eq 0 ]; then
    echo "ok plugins match packages/herdr-plugins ($(listed_plugins | wc -l | tr -d ' ') listed), and every bound key has its plugin"
  fi
  return 0
}

case "${1:-}" in
  restore) restore ;;
  check)   check ;;
  *) sed -n '3,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
