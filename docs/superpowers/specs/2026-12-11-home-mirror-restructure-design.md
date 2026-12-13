# Home mirror restructure: design

> **Status: done** (commits 887bdc4, c086044). One decision changed later. When `~/.claude/settings.json` already has the hook entry, `setup/herdr.sh restore` no longer runs `herdr integration install claude`. It copies only the hook script (commit 79f5942).

## Intent

Keep configuration apart from installation. Herdr already does this: `config.toml` and `plugins/config/<id>/` hold config, and `plugins/github-installations/` holds installed code. The repo should do the same for every tool.

The trigger was five new herdr plugins. The repo had no record of them, so a new machine would get keybindings that point at plugins that are not installed.

The layout follows [dmmulroy/.dotfiles](https://github.com/dmmulroy/.dotfiles). That repo splits files by role: `home/` (config), `dot/` (installers), `packages/` (install lists).

## Goals

- Every file under `home/` has the same relative path as its live path under `$HOME`.
- Install lists live in `packages/`. Install logic lives in `setup/`.
- A new machine restores the five herdr plugins from one list.
- `doctor.sh` reports drift between the plugin list, the installed plugins, and the herdr keybindings.

## Non-goals

- GNU Stow, a `dot` CLI, Fish, or bats tests.
- Vendoring third-party skills. `agents/.skill-lock.json` stays the record.
- Moving `bash/`, `sublime/` or `iterm/`. They are legacy and stay in place.
- Pinning plugin versions by default.

## Anti-goals

- Runtime state (sockets, logs, plugin checkouts, `auth.json`) ends up in the repo.
- A tool writes through a directory link and creates untracked files in the repo.

## Constraints

- Links are per file, never per directory. Herdr, pi and Claude Code write generated files into the same directories.
- `install.sh` stays idempotent and backs up what it replaces to `~/.dotfiles_backup/`.
- `install.sh --check` and `doctor.sh` stay read-only.
- Scripts run on macOS bash 3.2.
- Paths use `$HOME`, not `/Users/<name>`.
- The repo is public. No secrets.

## Approaches

- **Herdr only, flat.** Put `herdr/plugins.txt` next to `config.toml`. Small, but config and install share a directory.
- **Herdr only, split by directory.** Put the list in `herdr/install/`. The other tools keep the old layout, so the repo has two rules.
- **Whole repo, mirror of `~` (chosen).** One rule for every tool. The tools that keep their install list inside their own file (pi `settings.json`, `.skill-lock.json`) stay in the mirror where the tool writes them.

## Decisions

Layout:

```
home/                      mirror of ~, linked per file by install.sh
packages/Brewfile          Homebrew list (moved from the root)
packages/herdr-plugins     one line per plugin: owner/repo[/subdir] [ref]
setup/herdr.sh             `restore` installs, `check` reports; doctor.sh runs it
install.sh, doctor.sh      stay at the root
docs/superpowers/          this design and its plan
```

- `install.sh` links every file under `home/` to the same path under `$HOME`. Two groups need explicit lines: the shared instructions file (three destinations) and our own skills (a directory link into two destinations).
- `herdr/config.toml` moves to `home/.config/herdr/config.toml`. Plugin config goes in `home/.config/herdr/plugins/config/<plugin_id>/<file>`. Link only files that exist. Radar overwrites a link whose target is missing.
- Auto-title reads `~/.config/herdr-auto-title/config.env`, not its plugin config directory. The mirror covers it: `home/.config/herdr-auto-title/config.env`.
- The plugin list has no refs by default, so restore installs the latest version. This matches skills and pi packages. A ref on a line pins that plugin.
- `setup/herdr.sh check` prints one line per result, starting with `ok`, `warn` or `fail`. `doctor.sh` prints them in its own format.
- `setup/herdr.sh restore` also runs `herdr integration install pi` (and `claude` when `~/.claude` exists) when the generated files are missing.
- Restore runs `herdr plugin install` with `--yes`. The list in git is the trust decision, because plugin build scripts run on the machine.
- `zsh/.p10k-robbyrussell.zsh` is unused. It moves to `home/.p10k-robbyrussell.zsh`, so `install.sh` links it. This is harmless.
- The unrelated uncommitted changes in `pi/settings.json`, `claude/settings.json` and `zsh/.zshrc` stay out of every commit.

## Left to the builder

- Wording of output lines.
- The exact `awk` that reads `[[keys.command]]` blocks from `config.toml`.
