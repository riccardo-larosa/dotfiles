# Home mirror restructure implementation plan

> **Status: done.** Commits 887bdc4 and c086044 carried out this plan. The checkboxes were not updated. Do not run the steps again.

> **For agentic workers:** Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax. The user asked for one task at a time, with a commit and a push after each task.

**Goal:** Move config under a `home/` mirror of `$HOME`, move install lists to `packages/`, and add a herdr plugin installer in `setup/`.

**Architecture:** Path under `home/` equals path under `$HOME`. `install.sh` links each file under `home/` (per file). `setup/herdr.sh` restores and checks herdr plugins from `packages/herdr-plugins`. `doctor.sh` runs it.

**Tech stack:** bash 3.2, jq, awk, the `herdr` CLI.

**Spec:** `docs/superpowers/specs/2026-12-11-home-mirror-restructure-design.md`

## Global constraints

- Links are per file. Never link a whole directory, except our own skill directories.
- `install.sh` is idempotent and backs up replaced files to `~/.dotfiles_backup/`.
- `install.sh --check` and `doctor.sh` are read-only.
- Scripts run on macOS bash 3.2. No `mapfile`, no `${var,,}`, no associative arrays.
- Use `$HOME`, never `/Users/<name>`.
- Stage files by name. Never run `git add -A` or `git commit -a`. Three unrelated files have uncommitted changes and must stay out: `pi/settings.json`, `claude/settings.json`, `zsh/.zshrc` (after Task 2: `home/.pi/agent/settings.json`, `home/.claude/settings.json`, `home/.zshrc`).
- Write prose in ASD-STE100 and unslop style.

## Review focus

- `./install.sh` run twice. The second run changes nothing and prints no "backed up" line.
- `./install.sh --check` leaves every symlink as it was.
- A file that a tool creates in a mirrored directory (`~/.config/herdr/herdr.sock`, `~/.pi/agent/auth.json`) does not show in `git status`.
- A plugin list with blank lines, `#` comments, trailing spaces, and an optional ref still parses.
- `restore` run twice installs nothing the second time. A plugin config directory that exists before the install survives it.
- `check` with no herdr server running prints a warning and does not crash.

## File structure

| Create | Purpose |
|---|---|
| `packages/herdr-plugins` | Plugin list, one `owner/repo[/subdir] [ref]` per line |
| `setup/herdr.sh` | `restore` and `check` for herdr |
| `home/**` | The moved config files |

| Modify | Change |
|---|---|
| `install.sh` | Loop over `home/`, plus explicit extras |
| `doctor.sh` | New paths, run `setup/*.sh check` |
| `README.md`, `AGENTS.md`, `NOTICES.md`, `packages/Brewfile`, `.functions` | New paths and the new model |

---

### Task 1: Commit the herdr keybindings

**Files:** Modify `herdr/config.toml` (already edited, uncommitted).

- [ ] **Step 1:** Run `herdr config check`. Expected: `config: ok`.
- [ ] **Step 2:** Commit only that file.

```bash
git add herdr/config.toml
git commit -m "herdr/config.toml: key bindings for reviewr, sidebar and the plugin manager"
git push
```

- [ ] **Step 3:** Run `git status --short` and `git rev-list --count @{u}..HEAD`. Expected: only the three unrelated files show, and the count is `0`.

### Task 2: Move config under `home/`

**Files:** Create `home/**` and `packages/Brewfile` by `git mv`. Modify `install.sh`, `doctor.sh`, `README.md`, `AGENTS.md`, `NOTICES.md`, `.functions`, `packages/Brewfile`.

**Interfaces:**
- Produces: the rule "`home/<path>` links to `$HOME/<path>`". Later tasks rely on `home/.config/herdr/config.toml` and on `packages/`.
- `link SRC DEST` keeps its signature. Its output name becomes `~/<path relative to $HOME>`.

- [ ] **Step 1: Take a baseline.**

```bash
for d in "$HOME" "$HOME/.config/herdr" "$HOME/.pi/agent" "$HOME/.claude" "$HOME/.agents" "$HOME/.codex"; do
  find "$d" -maxdepth 2 -type l -lname "$PWD/*" 2>/dev/null
done | sort > /tmp/links-before.txt
wc -l < /tmp/links-before.txt
./doctor.sh > /tmp/doctor-before.txt 2>&1
```

Expected: about 21 lines in the list. The doctor baseline is already saved from before the plan (`/tmp/doctor-before.txt`, exit 0, 3 warnings).

- [ ] **Step 2: Move the files with `git mv`.** Mapping:

| From | To |
|---|---|
| `.aliases`, `.functions` | `home/.aliases`, `home/.functions` |
| `zsh/.zshrc`, `.zprofile`, `.p10k.zsh`, `.p10k-robbyrussell.zsh` | `home/<same name>` |
| `herdr/config.toml` | `home/.config/herdr/config.toml` |
| `pi/settings.json` | `home/.pi/agent/settings.json` |
| `pi/extensions/*.ts` | `home/.pi/agent/extensions/*.ts` |
| `claude/{settings.json,CLAUDE.md,statusline-command.sh,usage-aggregator.py}` | `home/.claude/<same name>` |
| `agents/instructions.md`, `agents/.skill-lock.json` | `home/.agents/<same name>` |
| `agents/skills/*` | `home/.agents/skills/*` |
| `Brewfile` | `packages/Brewfile` |

Run `git status --short`. Expected: renames (`R`), and three `RM` entries for the unrelated files.

- [ ] **Step 3: Rewrite `install.sh`.**
  - In `link()`, set `name="~/${dest#"$HOME"/}"`.
  - Replace every `link` line and the pi extension loop with one loop over `find "$DOTFILES/home" -type f -print0`. Skip `.agents/skills/*` and `.DS_Store`. Link each file to `$HOME/<relative path>`.
  - Keep two explicit groups: the instructions file linked to `~/.pi/agent/AGENTS.md` and `~/.codex/AGENTS.md`, and the own-skills loop over `home/.agents/skills/*/` (directory links into `~/.agents/skills` and `~/.claude/skills`).
  - Update the header comment. Keep the `--check` behavior.
- [ ] **Step 4: Relink and verify.**

```bash
./install.sh
./install.sh
./install.sh --check; echo "exit $?"
```

Expected: no "backed up" line in either run, and `--check` exits 0 with `All links OK.`.

- [ ] **Step 5: Compare with the baseline.**

```bash
for d in "$HOME" "$HOME/.config/herdr" "$HOME/.pi/agent" "$HOME/.claude" "$HOME/.agents" "$HOME/.codex"; do
  find "$d" -maxdepth 2 -type l -lname "$PWD/*" 2>/dev/null
done | sort > /tmp/links-after.txt
diff /tmp/links-before.txt /tmp/links-after.txt
for l in $(cat /tmp/links-after.txt); do [ -e "$l" ] || echo "DANGLING $l"; done
```

Expected: the only difference is `+ ~/.p10k-robbyrussell.zsh`, and no `DANGLING` line.

- [ ] **Step 6: Update `doctor.sh`.** Change these paths: `Brewfile` to `packages/Brewfile`, `zsh/$f` to `home/$f`, `claude/settings.json` to `home/.claude/settings.json`, `pi/settings.json` to `home/.pi/agent/settings.json`, the two `claude/*` scripts to `home/.claude/*`, and the hint text that names `agents/skills/` or `zsh/`. Run `./doctor.sh > /tmp/doctor-after.txt; diff /tmp/doctor-before.txt /tmp/doctor-after.txt`. Expected: exit 0, same pass and warn lines, and only wording differences.
- [ ] **Step 7: Update the docs.** Fix every old path in `README.md` (structure table, install steps, herdr, pi, agents and Claude sections), `AGENTS.md` (structure tree, WHERE TO LOOK, conventions, anti-patterns), `NOTICES.md`, the `packages/Brewfile` header comment, and `.functions`. Add the rule "path under `home/` equals live path" and the `docs/` line. Add a row to WHERE TO LOOK: "Link a new file into $HOME: put it under `home/` (no `install.sh` edit)". Run `git grep -nE '(^|[^a-z/])(zsh|agents|claude|pi|herdr)/|Brewfile' -- . ':!bash' ':!sublime' ':!iterm' ':!docs'` and check that each hit is intended.
- [ ] **Step 8: Commit and push.**

```bash
git add install.sh doctor.sh README.md AGENTS.md NOTICES.md packages home .functions
git status --short
```

Check that the three unrelated files show as unstaged (`_M`) and everything else is staged. Then:

```bash
git commit -m "Mirror \$HOME under home/; move Brewfile to packages/"
git push
```

- [ ] **Step 9:** Run `git status --short` and `./doctor.sh`. Expected: only the three unrelated files are modified, and doctor exits 0.

### Task 3: Herdr plugin list and installer

**Files:** Create `packages/herdr-plugins`, `setup/herdr.sh`. Modify `doctor.sh`, `README.md`, `AGENTS.md`.

**Interfaces:**
- `setup/herdr.sh restore` installs missing plugins from the list, then missing agent integrations. Exit 1 if `herdr` is not on `PATH`.
- `setup/herdr.sh check` prints lines of the form `ok <text>`, `warn <text>` or `fail <text>`. Exit 0 always.
- Env overrides for tests: `HERDR_PLUGINS_FILE` (default `$DOTFILES/packages/herdr-plugins`). The script reads the config at `${XDG_CONFIG_HOME:-$HOME/.config}/herdr/config.toml`.

**Plugin list** (`packages/herdr-plugins`):

```
# One plugin per line: owner/repo[/subdir] [ref]. No ref means the latest version.
alexarthurs/herdr-sidebar/plugins/herdr-sidebar
kryptamine/herdr-auto-title
hhdebb/herdr-radar
persiyanov/herdr-reviewr
speardragon/herdr-plugin-manager
```

- [ ] **Step 1: Write the list and the script skeleton.** Parse the list: ignore blank lines and `#` comments, trim whitespace, split into `source` and optional `ref`.
- [ ] **Step 2: Implement `installed_sources`.** It prints `owner/repo[/subdir]` in lowercase for each installed plugin, from `herdr plugin list --json` (`.result.plugins[].source`). Verify the jq path against the live output first.
- [ ] **Step 3: Implement `restore`.** For each listed source not in `installed_sources`, run `herdr plugin install "$source" [--ref "$ref"] --yes`. Then, if `~/.pi/agent/extensions/herdr-agent-state.ts` is missing, run `herdr integration install pi`. Do the same for `claude` when `~/.claude` exists and `~/.claude/hooks/herdr-agent-state.sh` is missing.
- [ ] **Step 4: Test `restore` in a sandbox.**

```bash
T=$(mktemp -d)
printf 'speardragon/herdr-plugin-manager\n' > "$T/plugins"
mkdir -p "$T/xdg/herdr/plugins/config/ray.plugin-manager"; echo keep > "$T/xdg/herdr/plugins/config/ray.plugin-manager/config.toml"
export XDG_CONFIG_HOME="$T/xdg" HERDR_SOCKET_PATH="$T/h.sock" HERDR_HOME="$T/home" HERDR_PLUGINS_FILE="$T/plugins"
setup/herdr.sh restore; setup/herdr.sh restore
herdr plugin list; cat "$T/xdg/herdr/plugins/config/ray.plugin-manager/config.toml"
```

Expected: the first run installs the plugin, the second installs nothing, the list shows `ray.plugin-manager`, and the config file still prints `keep`. If the install fails without a running server, record what is needed and adjust the script. Unset the variables and delete `$T` afterwards.

- [ ] **Step 5: Implement `check`.** Emit, in order:
  - `warn` if `herdr` is not on `PATH` (then stop).
  - `ok` or `fail` for `herdr config check`.
  - `ok` or `warn` for each of the two integrations.
  - `warn` for each listed source that is not installed, with the text `run: setup/herdr.sh restore`.
  - `warn` for each installed plugin that is not in the list.
  - `warn` for each `[[keys.command]]` block with `type = "plugin_action"` whose `command` has a plugin id (everything before the last dot) that is not installed. Read the blocks with `awk`.
  - `ok` lines for the passing plugin checks.
- [ ] **Step 6: Test `check` in the sandbox.** With an empty `$XDG_CONFIG_HOME` and the one-line list, `check` reports the keybindings whose plugin is missing and does not crash with no server. Then with the live setup, `setup/herdr.sh check` reports only `ok` lines.
- [ ] **Step 7: Wire it into `doctor.sh`.** Replace the herdr section body with a loop over `setup/*.sh`. For each script, call `section "<name>"`, run `"$script" check`, and print each line with the doctor's `ok`, `warn` or `fail`. Run `./doctor.sh`. Expected: exit 0, and the herdr section has the same checks as before plus the plugin checks.
- [ ] **Step 8: Update the docs.** In `README.md`, rewrite the herdr section: the plugin list, `setup/herdr.sh restore`, where plugin config goes (`home/.config/herdr/plugins/config/<id>/`, link only files that exist), the auto-title exception, and the radar and auto-title `config.toml` clash. Fix install step 4. In `AGENTS.md`, add rows to WHERE TO LOOK for "Add a herdr plugin" and "Restore herdr plugins", and add the structure entries for `packages/` and `setup/`.
- [ ] **Step 9: Commit and push.**

```bash
git add packages/herdr-plugins setup/herdr.sh doctor.sh README.md AGENTS.md
git commit -m "herdr: plugin list, restore and check script (setup/herdr.sh)"
git push
```

- [ ] **Step 10:** Run `./doctor.sh` and `git status --short`. Expected: exit 0, and only the three unrelated files are modified.
