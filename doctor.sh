#!/bin/bash
#
# Read-only health check for this dotfiles setup. Changes nothing.
# Exit 1 if any check fails. Warnings do not fail the run.
#
#   ./doctor.sh
#

DOTFILES="$(cd "$(dirname "$0")" && pwd)"
# Relative paths below (setup/*.sh, git) are relative to the repo.
cd "$DOTFILES" || exit 1
# herdr, hc and the pi installer put binaries in ~/.local/bin. A login shell
# adds it to PATH, but agents and other non-login callers often do not.
PATH="$HOME/.local/bin:$PATH"
FAIL=0
WARN=0

section() { echo ""; echo "$1:"; }
ok()      { echo "  ✓ $1"; }
fail()    { echo "  ✗ $1"; FAIL=$((FAIL + 1)); }
warn()    { echo "  ! $1"; WARN=$((WARN + 1)); }
have()    { command -v "$1" >/dev/null 2>&1; }

# --- Symlinks (single source of truth: install.sh --check) -------------------
section "Symlinks"
out="$("$DOTFILES/install.sh" --check 2>&1)"
rc=$?
good=$(printf '%s\n' "$out" | grep -c '^  ✓')
if [ "$rc" -eq 0 ]; then
  ok "$good links point into the repo"
else
  printf '%s\n' "$out" | grep '^  ✗'
  FAIL=$((FAIL + $(printf '%s\n' "$out" | grep -c '^  ✗')))
  warn "run ./install.sh to repair (existing files are backed up first)"
fi

# --- Dangling symlinks in skill directories ---------------------------------
section "Dangling links"
dangling=0
for d in "$HOME/.claude/skills" "$HOME/.agents/skills" "$HOME/.pi/agent/skills"; do
  [ -d "$d" ] || continue
  while IFS= read -r l; do
    [ -n "$l" ] && { fail "$l -> $(readlink "$l") (target missing)"; dangling=1; }
  done < <(find "$d" -maxdepth 1 -type l ! -exec test -e {} \; -print 2>/dev/null)
done
[ "$dangling" -eq 0 ] && ok "none in ~/.claude/skills, ~/.agents/skills, ~/.pi/agent/skills"
# A link to a repo file that was removed or renamed. install.sh --check sees
# only the files that exist, so scan the directories that hold our links.
stale=0
while IFS= read -r l; do
  t="$(readlink "$l")"
  case "$t" in
    "$DOTFILES"/home/*) [ -e "$t" ] || { fail "~/${l#"$HOME"/} -> $t (repo file gone; delete the link)"; stale=1; } ;;
  esac
done < <(git ls-files home | sed -e 's|^home/||' -e 's|[^/]*$||' | sort -u |
         while IFS= read -r d; do find "$HOME${d:+/${d%/}}" -maxdepth 1 -type l 2>/dev/null; done)
[ "$stale" -eq 0 ] && ok "no links to removed repo files"

# --- Things .zshrc sources or runs without guards (missing = broken shell) ---
section "Shell prerequisites"
[ -f "$HOME/.oh-my-zsh/oh-my-zsh.sh" ] && ok "oh-my-zsh" || fail "oh-my-zsh missing (.zshrc sources it)"
have uv && ok "uv" || warn "uv not on PATH (brew bundle installs it)"
# uv comes from Homebrew. The uv installer puts a copy in ~/.local/bin, which is
# ahead of Homebrew on PATH, so that copy wins and never updates with brew.
[ -e "$HOME/.local/bin/uv" ] \
  && warn "~/.local/bin/uv (uv installer) shadows Homebrew's uv (remove: rm ~/.local/bin/uv ~/.local/bin/uvx)"
for p in zsh-autosuggestions zsh-syntax-highlighting; do
  [ -d "$HOME/.oh-my-zsh/custom/plugins/$p" ] && ok "plugin $p" || warn "plugin $p missing (see README)"
done
[ -d "$HOME/.oh-my-zsh/custom/themes/powerlevel10k" ] && ok "powerlevel10k theme" || warn "powerlevel10k theme missing"
[ -d "$HOME/.nvm" ] && ok "nvm" || warn "nvm missing (.zshrc lazy-loads it)"
# .zshrc puts the bin folder of the nvm default on PATH, so global npm tools
# such as pi work before nvm loads. It takes the newest folder that matches the
# alias ("22" matches v22.15.0). An alias like "lts/*" matches no folder.
if [ -s "$HOME/.nvm/alias/default" ]; then
  nvm_def="$(cat "$HOME/.nvm/alias/default")"
  nvm_dir="$(find "$HOME/.nvm/versions/node" -mindepth 1 -maxdepth 1 -type d \
    \( -name "v${nvm_def#v}" -o -name "v${nvm_def#v}.*" \) 2>/dev/null | sort -V | tail -1)"
  if [ -n "$nvm_dir" ] && [ -d "$nvm_dir/bin" ]; then
    ok "nvm default node: ~/${nvm_dir#"$HOME"/}/bin"
  else
    fail "nvm default '$nvm_def' matches no folder in ~/.nvm/versions/node (.zshrc puts its bin on PATH). Run: nvm alias default <installed version>"
  fi
fi
have code && ok "code (EDITOR)" || warn "code not on PATH but EDITOR=\"code --wait\""

# --- Packages ----------------------------------------------------------------
section "Packages"
if have brew; then
  if HOMEBREW_NO_AUTO_UPDATE=1 brew bundle check --file="$DOTFILES/packages/Brewfile" >/dev/null 2>&1; then
    ok "Brewfile satisfied"
  else
    warn "Brewfile not satisfied (missing or outdated). See: brew bundle check --verbose --file=packages/Brewfile"
  fi
else
  fail "brew not installed"
fi
for t in git zsh jq rg gh; do
  have "$t" && ok "$t" || warn "$t not on PATH"
done

# --- Tools with a setup script ------------------------------------------------
# setup/<tool>.sh check prints one line per result, starting with ok, warn or fail.
# herdr (terminal workspace manager for agents, replaces tmux) is the first one.
for script in "$DOTFILES"/setup/*.sh; do
  [ -f "$script" ] || continue
  section "$(basename "$script" .sh)"
  if [ ! -x "$script" ]; then
    fail "${script#"$DOTFILES"/} is not executable"
    continue
  fi
  while IFS= read -r line; do
    level="${line%% *}"
    msg="${line#* }"
    case "$level" in
      ok)   ok "$msg" ;;
      warn) warn "$msg" ;;
      fail) fail "$msg" ;;
      *)    warn "${script#"$DOTFILES"/}: unexpected output: $line" ;;
    esac
  done < <("$script" check 2>&1)
done

# --- Herdr app ----------------------------------------------------------------
# The desktop app and herdr-core. Both are optional, so a missing one only warns.
section "Herdr app"
have herdr-app && ok "herdr-app on PATH" \
  || warn "herdr-app not on PATH (brew install --cask herdr-app, then open Herdr once)"
have hc && ok "hc (herdr-core) on PATH" \
  || warn "hc not on PATH (open Herdr once, or: curl -fsSL https://releases.herdr.dev/core/install.sh | sh)"

# --- pi (primary agent) ------------------------------------------------------
# Never call `pi list` here: it installs missing packages as a side effect.
section "pi"
have pi && ok "pi on PATH" || warn "pi not on PATH (npm i -g @earendil-works/pi-coding-agent, or pi's standalone installer)"
PI_SETTINGS="$HOME/.pi/agent/settings.json"
if have jq && [ -f "$PI_SETTINGS" ]; then
  while IFS= read -r pkg; do
    [ -z "$pkg" ] && continue
    case "$pkg" in
      npm:*)
        # Drop any @version or @tag, but keep the @ that starts a scope.
        name="${pkg#npm:}"; rest="${name:1}"; name="${name:0:1}${rest%%@*}"
        dir="$HOME/.pi/agent/npm/node_modules/$name" ;;
      https://github.com/*|git:github.com/*)
        repo="${pkg#https://github.com/}"; repo="${repo#git:github.com/}"; repo="${repo%.git}"; repo="${repo%@*}"
        dir="$HOME/.pi/agent/git/github.com/$repo" ;;
      *) continue ;;
    esac
    [ -d "$dir" ] && ok "package installed: $pkg" || warn "package declared but not installed: $pkg (run: pi update --extensions)"
  done < <(jq -r '.packages[]? | if type=="string" then . else .source // empty end' "$PI_SETTINGS")
fi

# --- Agent skills: one copy in ~/.agents/skills, seen by every agent ----------
# pi and Codex read ~/.agents/skills directly. Claude Code reads only
# ~/.claude/skills, so each skill needs a link there.
section "Agent skills"
unlinked=""
for s in "$HOME"/.agents/skills/*/; do
  [ -d "$s" ] || continue
  name="$(basename "$s")"
  [ -e "$HOME/.claude/skills/$name" ] || unlinked="$unlinked $name"
done
if [ -z "$unlinked" ]; then
  ok "every skill in ~/.agents/skills is linked into ~/.claude/skills"
else
  warn "not visible to Claude Code:$unlinked (run: skills-update <name>, or ./install.sh for home/.agents/skills/)"
fi
extra=$(find "$HOME/.pi/agent/skills" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l | tr -d ' ')
if [ "$extra" -eq 0 ]; then
  ok "~/.pi/agent/skills is empty (pi reads ~/.agents/skills)"
else
  warn "$extra entries in ~/.pi/agent/skills duplicate ~/.agents/skills (delete them; pi warns on duplicate names)"
fi
# Superpowers comes from each agent's own plugin, which adds a session-start
# hook. Its skills must not also be in the lock, or they load twice.
if have jq; then
  if jq -e '[.skills[] | select(.source == "obra/superpowers")] | length > 0' "$HOME/.agents/.skill-lock.json" >/dev/null 2>&1; then
    warn "obra/superpowers skills in the lock duplicate the superpowers plugins (remove: npx skills remove <name> -g -y)"
  else
    ok "no superpowers skills in the lock"
  fi
  jq -e '.enabledPlugins["superpowers@superpowers-marketplace"] == true' "$HOME/.claude/settings.json" >/dev/null 2>&1 \
    && ok "superpowers: Claude Code plugin enabled" \
    || warn "superpowers: Claude Code plugin not enabled (home/.claude/settings.json enabledPlugins)"
  jq -e '.packages | map(if type=="string" then . else .source end) | index("git:github.com/obra/superpowers")' "$PI_SETTINGS" >/dev/null 2>&1 \
    && ok "superpowers: pi package declared" \
    || warn "superpowers: pi package not declared (run: pi install git:github.com/obra/superpowers)"
fi
# Codex loads catalog plugins from the ChatGPT account (remote_plugin), so a
# local `codex plugin add` is ignored. Check what the model sees instead;
# `codex debug prompt-input` writes nothing.
if have codex; then
  codex debug prompt-input "x" 2>/dev/null | grep -q 'superpowers:using-superpowers' \
    && ok "superpowers: Codex loads the plugin" \
    || warn "superpowers: Codex doesn't load it (in codex, run /plugins and install Superpowers)"
fi

# --- Config sanity -----------------------------------------------------------
section "Config"
for f in .zshenv .zshrc .zprofile; do
  zsh -n "$DOTFILES/home/$f" 2>/dev/null && ok "zsh syntax: $f" || fail "zsh syntax error in home/$f"
done
for f in install.sh doctor.sh setup/*.sh; do
  bash -n "$DOTFILES/$f" && ok "bash syntax: $f" || fail "syntax error in $f"
done
# Machine-specific paths make tracked settings non-portable. herdr regenerates its
# hook entry in home/.claude/settings.json and may re-add an absolute path on update.
for f in home/.claude/settings.json home/.pi/agent/settings.json; do
  if grep -q '/Users/' "$DOTFILES/$f"; then
    warn "hardcoded /Users/ path in $f (not portable). Claude expands \$HOME in hook/statusLine commands but not in env.PATH"
  else
    ok "no hardcoded home paths: $f"
  fi
done
# Installers (Codex, Antigravity) append PATH lines to the shell files, often with an absolute path.
for f in home/.zshenv home/.zshrc home/.zprofile; do
  if grep -q '/Users/' "$DOTFILES/$f"; then
    warn "hardcoded /Users/ path in $f (use \$HOME). An installer probably appended it: review it, then dedupe or fix it"
  else
    ok "no hardcoded home paths: $f"
  fi
done
for f in home/.claude/statusline-command.sh home/.claude/usage-aggregator.py; do
  [ -x "$DOTFILES/$f" ] && ok "executable: $f" || fail "$f is not executable"
done
if have jq; then
  for f in "$HOME/.claude/settings.json" "$HOME/.agents/.skill-lock.json"; do
    jq -e . "$f" >/dev/null 2>&1 && ok "valid JSON: ${f#$HOME/}" || fail "invalid or missing JSON: ${f#$HOME/}"
  done
  # Every skill in the lock file should exist on disk.
  missing=""
  for s in $(jq -r '.skills | keys[]' "$HOME/.agents/.skill-lock.json" 2>/dev/null); do
    [ -d "$HOME/.agents/skills/$s" ] || missing="$missing $s"
  done
  if [ -z "$missing" ]; then
    ok "all skills in the lock file are installed"
  else
    warn "in lock but not installed:$missing (restore: see README, 'Agent skills')"
  fi
else
  warn "jq missing: skipped JSON and skill-lock checks"
fi

# --- Repo hygiene (this repo is public) ---------------------------------------
section "Repo"
if git grep -nIE '(ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY)' >/dev/null 2>&1; then
  fail "possible secret in a tracked file (run: git grep -nIE 'ghp_|sk-|AKIA|PRIVATE KEY')"
else
  ok "no obvious secrets in tracked files"
fi
if git ls-files | grep -qE '(^|/)(settings\.local\.json|\.env|auth\.json|trust\.json|models-store\.json)$'; then
  fail "a local-only or credential file is tracked (settings.local.json, .env, pi auth/trust/models-store)"
else
  ok "no local-only files tracked"
fi
if [ -n "$(git status --porcelain)" ]; then
  warn "uncommitted changes (installers like Codex append to the shell files in home/; review them)"
else
  ok "working tree clean"
fi
ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || echo 0)
[ "$ahead" -gt 0 ] && warn "$ahead commit(s) not pushed" || ok "nothing unpushed"

# --- Summary ------------------------------------------------------------------
echo ""
if [ "$FAIL" -gt 0 ]; then
  echo "$FAIL failed, $WARN warning(s)."
  exit 1
fi
echo "All checks passed ($WARN warning(s))."
exit 0
