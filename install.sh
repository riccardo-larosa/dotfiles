#!/bin/bash
#
# Symlinks dotfiles to $HOME. Safe to re-run — backs up existing files.
#
# Usage:
#   ./install.sh           create/refresh symlinks
#   ./install.sh --check   read-only: verify every link, change nothing (exit 1 if any are bad)
#
# Layout: home/<path> is linked to ~/<path>, one link per file. To link a new file,
# add it under home/. Install lists live in packages/, install logic in setup/.

DOTFILES="$(cd "$(dirname "$0")" && pwd)"
BACKUP_DIR="$HOME/.dotfiles_backup/$(date +%Y%m%d_%H%M%S)"

CHECK=0
BAD=0
case "${1:-}" in
  "") ;;
  --check) CHECK=1 ;;
  -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) echo "Unknown option: $1 (try --help)" >&2; exit 2 ;;
esac

link() {
  local src="$1"
  local dest="$2"
  local name
  name="~/${dest#"$HOME"/}"

  if [ "$CHECK" -eq 1 ]; then
    # Read-only: never create, move, or relink anything here.
    if [ ! -L "$dest" ]; then
      if [ -e "$dest" ]; then
        echo "  ✗ $name: exists but is not a symlink (replaced by a regular file?)"
      else
        echo "  ✗ $name: missing"
      fi
      BAD=$((BAD + 1))
    elif [ "$(readlink "$dest")" != "$src" ]; then
      echo "  ✗ $name: points to $(readlink "$dest"), expected $src"
      BAD=$((BAD + 1))
    elif [ ! -e "$src" ]; then
      echo "  ✗ $name: link is correct but the repo file is missing"
      BAD=$((BAD + 1))
    else
      echo "  ✓ $name"
    fi
    return
  fi

  if ! mkdir -p "$(dirname "$dest")"; then
    echo "  ✗ $name: cannot create its directory"
    BAD=$((BAD + 1))
    return
  fi

  # Back up anything that is not the correct link. The backup keeps the path
  # under $HOME, so two files with the same name do not overwrite each other.
  # If the backup fails, do not link: ln -f would delete the original.
  if [ -e "$dest" ] && [ "$(readlink "$dest")" != "$src" ]; then
    local backup="$BACKUP_DIR/${dest#"$HOME"/}"
    if ! mkdir -p "$(dirname "$backup")" || ! mv "$dest" "$backup"; then
      echo "  ✗ $name: backup failed, not linked"
      BAD=$((BAD + 1))
      return
    fi
    echo "  backed up $name → $backup"
  fi

  # -n: treat an existing symlink-to-dir as a file, so re-runs replace it
  # instead of creating a link inside the target directory.
  if ln -sfn "$src" "$dest"; then
    echo "  ✓ $name"
  else
    echo "  ✗ $name: ln failed"
    BAD=$((BAD + 1))
  fi
}

if [ "$CHECK" -eq 1 ]; then
  echo "Checking dotfiles links from $DOTFILES"
else
  echo "Installing dotfiles from $DOTFILES"
fi
echo ""

# Everything under home/ mirrors $HOME. Links are per file, never per directory:
# herdr, pi and Claude Code write generated files into the same directories
# (herdr sockets and logs, pi auth.json and sessions, herdr-agent-state.ts,
# Claude history). Those files must stay out of the repo. Tools that write a
# tracked file (herdr config.toml, pi and Claude settings.json, .skill-lock.json)
# write through its link, so commit those diffs.
# Two groups are not a plain mirror and have their own blocks below.
# git lists the files: tracked ones, and new ones that .gitignore allows. So
# ignored files (*.local, settings.local.json, __pycache__, swap files) never get linked.
echo "Dotfiles (home/ -> ~):"
while IFS= read -r -d '' path; do
  rel="${path#home/}"
  case "$rel" in .agents/skills/*) continue ;; esac
  # A tracked file that was deleted but not yet committed.
  [ -f "$DOTFILES/$path" ] || continue
  link "$DOTFILES/$path" "$HOME/$rel"
done < <(git -C "$DOTFILES" ls-files -z --cached --others --exclude-standard -- home | sort -zu)

# Shared agent instructions. The loop above links ~/.agents/instructions.md.
# pi and Codex read a global AGENTS.md from their own directories, so they get
# the same file. Claude Code imports it from home/.claude/CLAUDE.md.
echo ""
echo "Agent instructions (extra destinations):"
link "$DOTFILES/home/.agents/instructions.md" "$HOME/.pi/agent/AGENTS.md"
link "$DOTFILES/home/.agents/instructions.md" "$HOME/.codex/AGENTS.md"

# Our own skills. Third-party skills are restored from the lock file, not
# vendored (see README). pi and Codex read ~/.agents/skills. Claude Code needs a
# link per skill in ~/.claude/skills. These are directory links.
echo ""
echo "Agent skills (own skills):"
for skill in "$DOTFILES"/home/.agents/skills/*/; do
  [ -d "$skill" ] || continue
  name="$(basename "$skill")"
  link "$DOTFILES/home/.agents/skills/$name" "$HOME/.agents/skills/$name"
  link "$DOTFILES/home/.agents/skills/$name" "$HOME/.claude/skills/$name"
done

echo ""
if [ "$CHECK" -eq 1 ]; then
  if [ "$BAD" -gt 0 ]; then
    echo "$BAD link(s) need attention. Run ./install.sh to fix."
    exit 1
  fi
  echo "All links OK."
  exit 0
fi
if [ "$BAD" -gt 0 ]; then
  echo "$BAD link(s) failed. Fix the errors above, then run ./install.sh again."
  exit 1
fi
echo "Done! Restart your shell or run: source ~/.zshrc"
