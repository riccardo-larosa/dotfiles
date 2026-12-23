# dotfiles

My macOS dotfiles: zsh + powerlevel10k, [Herdr](https://herdr.dev) (desktop app, optional TUI) for terminal workspaces, Homebrew packages, and coding-agent config. [pi](https://www.npmjs.com/package/@earendil-works/pi-coding-agent) is the primary agent; Claude Code is also configured.

## Install

```bash
git clone https://github.com/riccardo-larosa/dotfiles.git ~/Projects/github/dotfiles
cd ~/Projects/github/dotfiles
./install.sh
```

The install script symlinks each file under `home/` to the same path under `$HOME`. It backs up any existing files to `~/.dotfiles_backup/`.

On a fresh machine, do things in this order:

1. Install Homebrew, then `brew bundle --file=packages/Brewfile`. The Brewfile links `node@24`. If the `node` formula is installed (`brew list node` succeeds), run `brew unlink node` first. Otherwise `node@24` fails to link over node's npm files.
2. Install the rest of the [prerequisites](#prerequisites) (oh-my-zsh, plugins, nvm with the latest Node LTS, pi, and the herdr TUI if you use it).
3. `./install.sh`, then open a new shell.
4. Restore pi's packages: `pi update --extensions`. Then restore herdr's plugins and agent integrations: `setup/herdr.sh restore`. See [pi](#pi) and [herdr TUI](#herdr-tui-optional). Open Herdr.app once on the machine itself, so it installs herdr-core. The first launch needs a click in a macOS dialog (see [Herdr app](#herdr-app)).
5. Restore agent skills with `skills-update`. If `doctor.sh` says Codex doesn't load superpowers, run `/plugins` in `codex` and install it (see [Agent skills](#agent-skills-agents)).
6. `./doctor.sh` to confirm everything is wired up.

## Keep machines up to date

Nothing here pins a version. Brew formulae, Node, oh-my-zsh, pi, its packages, herdr-core and the skills all install the latest release. Two machines stay alike only if both update. Run `update-all` (in `home/.functions`) on each machine:

```bash
update-all
```

It runs these steps in order:

1. `brew update && brew upgrade`. This also updates uv, which comes from Homebrew.
2. `nvm install --lts --reinstall-packages-from=current`, then `nvm alias default` with the full version (for example `24.22.2`, not `24` or `lts/*`). The new Node gets the global npm packages of the old one.
3. `"$ZSH/tools/upgrade.sh"` (oh-my-zsh). `omz update --unattended` no longer works.
4. `pi update --extensions` (pi packages).
5. `hc update` (herdr-core).
6. `skills-update` (every skill in the lock file). Commit the lock diff afterwards.

It skips a step when its tool is not installed. A failed step does not stop the run. At the end it prints which steps passed, failed or were skipped, and it returns non-zero if a step failed.

## Power settings (optional)

Two machines use these settings, for two different reasons: a laptop you carry around, and a laptop that stays on a desk like a Mac mini. They change system settings, so `install.sh` does not run them. Run them by hand, on that machine only.

### A laptop you carry around

The machine stays awake while the lid is open, on battery or on the charger. Closing the lid puts it to sleep, so a bag stays safe.

```bash
sudo pmset -a sleep 0          # no idle sleep, on battery or on the charger
sudo pmset -a disablesleep 0   # the lid still sleeps the machine
sudo pmset -a displaysleep 2   # the screen still turns off
sudo pmset -a womp 1           # wake on network access
sudo pmset -a tcpkeepalive 1   # keep network connections alive
pmset -g | grep -E '^ *sleep|SleepDisabled'
```

With the lid open, `sleep 0` keeps the machine running until the battery is empty. Leave `disablesleep` at 0: with it on, a closed lid no longer sleeps the machine. The screen turning off does not drop a shell, because only system sleep does.

To undo, run `sudo pmset -a sleep 1`.

### A laptop used like a Mac mini

The machine stays awake with the lid closed, so a shell, an agent or a scheduled job stays reachable while the machine sits on a shelf. Keep this machine on its charger.

```bash
sudo pmset -a disablesleep 1      # never sleep, also with the lid closed
sudo pmset -c sleep 0             # on the charger: no idle sleep
sudo pmset -a displaysleep 2      # the screen still turns off
sudo pmset -a womp 1              # wake on network access
sudo pmset -a tcpkeepalive 1      # keep network connections alive
pmset -g | grep -E 'SleepDisabled|sleep'
```

`disablesleep 1` also keeps the machine awake on battery. Never carry a machine in this state: a closed bag has nowhere for the heat to go.

To keep the Mac awake with the lid closed only on AC power, install the `local.ac-keep-awake` LaunchDaemon instead:

```bash
sudo pmset -b sleep 5 displaysleep 5
sudo pmset -c sleep 0 displaysleep 10
sudo setup/ac-keep-awake.sh install
```

It checks `pmset -g ps` every 10 seconds as root. On AC power it sets `disablesleep 1`. On battery it sets `disablesleep 0`, so the machine sleeps after 5 minutes or when you close the lid. To remove it, run `sudo setup/ac-keep-awake.sh uninstall`.

To undo the manual settings, run `sudo pmset -a disablesleep 0` and `sudo pmset -c sleep 1`.

### Hold the battery at 80%

This one belongs to the machine that acts as a Mac mini: it spends its life on the charger. macOS has no fixed charge limit. Optimized Battery Charging holds 80% only when it predicts that you unplug. [batt](https://github.com/charlie0129/batt) sets a fixed limit. It needs Apple silicon.

Do not run `sudo brew services start batt`. That runs Homebrew as root. The Homebrew build of batt also refuses `batt install`. Instead, install the service file that Homebrew generates:

```bash
brew install batt
sudo install -m 644 -o root -g wheel /opt/homebrew/opt/batt/sh.brew.batt.plist /Library/LaunchDaemons/
sudo launchctl bootstrap system /Library/LaunchDaemons/sh.brew.batt.plist
batt limit 80
batt status                       # Upper limit: 80%
```

- The service starts at boot. It runs `/opt/homebrew/opt/batt/bin/batt daemon` as root with `--always-allow-non-root-access`, so `batt limit` and `batt status` need no `sudo`.
- batt is not in `packages/Brewfile`, because only the always-on machine needs it. `update-all` still upgrades it there. After an upgrade, restart the service: `sudo launchctl kickstart -k system/sh.brew.batt`.
- batt does not discharge the battery. A battery at 100% drains to 80% in normal use, and batt holds it there.
- Turn off Optimized Battery Charging in System Settings > Battery > Battery Health, so it does not work against batt.
- To undo: `sudo launchctl bootout system/sh.brew.batt`, `sudo rm /Library/LaunchDaemons/sh.brew.batt.plist`, then `brew uninstall batt`.

## Health check

```bash
./doctor.sh            # all checks; exit 1 if anything fails
./install.sh --check   # just the symlinks
```

`doctor.sh` checks that every link points into the repo (and flags files that replaced a link, which is how a tool rewriting a linked config file shows up), looks for dangling skill links, confirms the things `.zshrc` sources unguarded exist, fails if the nvm default has no Node folder, warns about a uv installer copy in `~/.local/bin`, warns if `herdr-app` or `hc` is missing, runs each `setup/<tool>.sh check` (today only herdr: on PATH, `herdr config check`, agent integrations, plugins against `packages/herdr-plugins`, and the plugins behind your keybindings), checks pi's packages on disk, runs `brew bundle check`, validates the JSON and shell syntax, warns about hardcoded `/Users/` paths in the shell files and agent settings, and scans tracked files for secrets and credential or local-only files. It prints failures (`✗`, exit 1) and warnings (`!`, exit 0). It writes nothing, apart from Homebrew's own cache.

It checks every file under `home/`, so a new file is checked as soon as you add it.

## Prerequisites

- [Homebrew](https://brew.sh/), then install packages with `brew bundle --file=packages/Brewfile`
- [Oh My Zsh](https://ohmyz.sh/) — `sh -c "$(curl -fsSL https://raw.github.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"`
- [Powerlevel10k](https://github.com/romkatv/powerlevel10k#oh-my-zsh)
- [MesloLGS Nerd Font](https://github.com/romkatv/powerlevel10k#meslo-nerd-font-patched-for-powerlevel10k)
- [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions/blob/master/INSTALL.md#oh-my-zsh)
- [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting/blob/master/INSTALL.md)
- [uv](https://docs.astral.sh/uv/) (Python). `brew bundle` installs it. Do not also use the uv installer: it puts `uv` and `uvx` in `~/.local/bin`, which comes before Homebrew on PATH, so that copy wins. To remove an installer copy, run `rm ~/.local/bin/uv ~/.local/bin/uvx`. `doctor.sh` warns when `~/.local/bin/uv` exists
- [nvm](https://github.com/nvm-sh/nvm#installing-and-updating) (Node). Then install the latest LTS and make it the default with its full version: `nvm install --lts`, then `nvm alias default <version>`, for example `nvm alias default 24.22.2`. `.zshrc` puts that version's `bin` folder on PATH, and `doctor.sh` fails if the folder does not exist
- herdr TUI (optional, see [herdr TUI](#herdr-tui-optional)) — `curl -fsSL https://herdr.dev/install.sh | sh` (or `brew install herdr`). This machine uses the installer, which puts the binary in `~/.local/bin` and self-updates with `herdr update`. Use one method only: `~/.local/bin` comes before Homebrew on PATH, so the installer copy would shadow a brew one
- pi — `npm i -g @earendil-works/pi-coding-agent`. It needs Node 22.19 or later, so install the nvm LTS first. npm installs pi under the active nvm version. pi's standalone installer also works. It puts pi in `~/.pi/agent/bin` and links `~/.local/bin/pi` to it
- `jq` (used by `home/.claude/statusline-command.sh`, `doctor.sh` and skill restore). macOS 15+ ships one; on older macOS run `brew install jq`

## What's included

| Path | Purpose |
|------|---------|
| `home/` | Config. Each file links to the same path under `$HOME` (see below) |
| `packages/` | What to install: `Brewfile` (Homebrew, `brew bundle`) and `herdr-plugins` (herdr plugins) |
| `setup/` | Scripts that install and check a tool. `setup/herdr.sh` has `restore` and `check` |
| `docs/superpowers/` | Design docs and plans for changes to this repo |
| `NOTICES.md` | Provenance and license notices for third-party files |
| `AGENTS.md` / `CLAUDE.md` | Repo map and conventions for AI assistants (`CLAUDE.md` imports `AGENTS.md`) |
| `.gitignore` | Keeps `.DS_Store`, `.claude/settings.local.json`, secrets out of git |
| `install.sh` | Symlinks `home/` into `$HOME` (`--check` verifies without changing anything) |
| `doctor.sh` | Read-only health check: links, prerequisites, config, repo hygiene |

### The `home/` mirror

`home/<path>` links to `~/<path>`, one link per file. To link a new file, add it under `home/` at its live path and run `./install.sh`. You do not edit `install.sh`.

Links are per file because herdr, pi and Claude Code write generated files into the same directories. Those files stay out of the repo. A tool that rewrites a tracked file (herdr `config.toml`, pi and Claude `settings.json`, `.skill-lock.json`) writes through the link, so commit those diffs.

Two groups are not a plain mirror. `install.sh` links the shared instructions file to two more places, and it links our own skills as directories.

Config and installation stay apart. `home/` holds config. `packages/` lists what to install. `setup/` holds the scripts that install it. A tool that keeps its install list inside its own file keeps that file in `home/`, where the tool writes it.

| Path in `home/` | Purpose |
|------|---------|
| `.zshenv` | PATH for every zsh, including non-interactive `zsh -c` from agents and herdr plugins |
| `.zshrc` | Main shell config: oh-my-zsh, p10k, lazy nvm, uv completion |
| `.zprofile` | PATH additions loaded at login |
| `.p10k.zsh` | Powerlevel10k theme config |
| `.aliases` | Shared aliases (navigation, git, ls, etc.) |
| `.functions` | Shell functions (`cdf` cd to Finder window, `skills-update` install or update agent skills, `update-all` update every tool) |
| `.config/herdr/` | herdr config (see [herdr TUI](#herdr-tui-optional)) |
| `.config/ghostty/config` | Ghostty config, including radar's `font-codepoint-map` block (see [herdr TUI](#herdr-tui-optional)) |
| `.pi/agent/` | pi settings and local extensions (see [pi](#pi)) |
| `.agents/` | Shared agent instructions (`instructions.md`), the skills manifest `.skill-lock.json`, and our own skills in `skills/` (see below) |
| `.claude/` | Claude Code config (secondary, see below) |

## Herdr app

Herdr.app is the desktop app. herdr-core (`hc`) runs its terminals and agents, and keeps them running when the window closes.

- **Install.** `brew bundle` installs Herdr.app from the `herdr-app` cask. The cask links `/opt/homebrew/bin/herdr-app`. On first launch, the app installs herdr-core into `~/.local/share/herdr-core`. The app also links `herdr-app` into `~/.local/bin`, and herdr-core links `hc` there. Both `herdr-app` links open the same app. If Herdr.app came from a download, `brew install --cask --adopt herdr-app` gives it to Homebrew.
- **First launch.** Homebrew marks the app as downloaded from the internet, so macOS Gatekeeper asks before the first launch. Someone must click Open on the machine itself. A remote or scripted setup cannot pass this dialog.
- **Update.** The app updates itself (Settings > Updates). The cask is marked as self-updating, so `brew upgrade` skips it. Update herdr-core with `hc update`, or when the app offers it.
- **Check.** `doctor.sh` warns when `herdr-app` or `hc` is not on PATH.

Each program reads its own config:

| Program | Reads | In this repo |
|---|---|---|
| herdr TUI | `~/.config/herdr/config.toml` | `home/.config/herdr/config.toml` (see [herdr TUI](#herdr-tui-optional)) |
| Herdr.app | `~/.config/herdr-app/` (`settings.json`, `keys.json`, `layouts/`, `mods/`) | not tracked |
| herdr-core | `~/.config/herdr-core/config.toml`, if it exists | not tracked (none on this machine, so defaults apply) |

The app does not read the TUI's `config.toml`. TUI plugins, keybindings and theme do not apply in the app.

`~/.config/herdr-app/settings.json` (zoom, appearance, fonts) is not tracked. The app saves a file to a temporary file and renames it over the old one. `view.json`, `window.json` and `shared.json` get a new inode at each save. A rename replaces a symlink with a regular file, so a link would not survive. On a new machine, set zoom and appearance in Settings.

**Agents.** In an app terminal, `HC_TERMINAL_ID` is set and `HERDR_ENV` is not. Agents use the `herdr-app` skill (`home/.agents/skills/herdr-app/`), not the `herdr` skill. `herdr-app --skill` and `hc --skill` print the full manuals.

## herdr TUI (optional)

The herdr TUI is the terminal version of Herdr (workspaces, tabs, panes, agent state). It replaced tmux. You need this section only if you use the TUI. Herdr.app does not use any of it.

herdr keeps config and installation apart, and so does this repo.

| What | Live path | In this repo |
|------|-----------|--------------|
| Core config | `~/.config/herdr/config.toml` | `home/.config/herdr/config.toml` |
| Plugin config | `~/.config/herdr/plugins/config/<plugin_id>/` | `home/.config/herdr/plugins/config/<plugin_id>/<file>` |
| Plugin list | none | `packages/herdr-plugins` |
| Installed plugins | `plugins/github-installations/`, `plugins.json`, `plugins/.locks/` | not tracked (checkouts, built binaries, absolute paths) |
| Runtime state | sockets, logs, `session.json`, `session-snapshots/`, `release-notes.json` | not tracked |
| Agent integrations | `~/.pi/agent/extensions/herdr-agent-state.ts`, `~/.claude/hooks/herdr-agent-state.sh` | not tracked (herdr generates and overwrites them) |

**Config.** herdr writes `config.toml` itself (`herdr config reset-keys` edits it). It writes through the symlink, so commit any diffs. Validate it with `herdr config check`; `doctor.sh` does this for you. A plugin keybinding is a `[[keys.command]]` block with `type = "plugin_action"` and `command = "<plugin_id>.<action>"`.

**Plugins.** `packages/herdr-plugins` lists them, one `owner/repo[/subdir] [ref]` per line. With no ref, restore installs the latest version. This matches skills and pi packages, so a restore is not a pin. Add a ref to pin one plugin.

```bash
setup/herdr.sh restore   # install listed plugins and missing integrations; reload a running server
setup/herdr.sh check     # what doctor.sh runs
```

`restore` skips plugins that are already installed, so you can re-run it. Each plugin's build scripts run on your machine, and restore passes `--yes`. Review the list before you restore. After you install a plugin by hand, add it to the list. `doctor.sh` warns when a plugin is installed but not listed, listed but not installed, or bound to a key but not installed.

What `restore` does besides the plugins:

- **pi integration.** It runs `herdr integration install pi` when `~/.pi/agent/extensions` exists. `./install.sh` creates that directory, so run it first. Without the directory, `restore` prints a hint and goes on.
- **Claude integration.** `~/.claude/settings.json` is tracked and already has the hook entry, written with `$HOME`. `herdr integration install claude` does not recognise that form. It adds a second entry with an absolute path, so Claude runs the hook twice. When the entry exists, `restore` generates herdr's hook script in a scratch `HOME` and copies only that file. When the entry is missing, it runs the normal install.
- **Server reload.** If a server is running, `restore` runs `herdr server reload-config`, so the new keybindings work. With no server, the next start reads `config.toml`.
- **Plugin services.** A running server does not start a plugin's background service when you install it. After a restore, run `herdr plugin action invoke herdr.auto-title.restart`. radar's daemon starts when the first agent is detected, or run `herdr plugin action invoke hhdebb.herdr-radar.state-start`.

**Tested.** On 2026-12-12 I ran `restore` from an empty herdr config in an isolated `HOME` on this Mac. All five plugins installed, and their build steps produced working binaries. The commits matched the ones in use. Your real files were not touched. I did not test it on Linux or on another Mac. radar writes its glyph map only into a Ghostty config that already exists. The repo tracks `~/.config/ghostty/config` with radar's block in it, so `./install.sh` provides the map. Run `./install.sh` before the restore.

**Plugin config.** When a plugin has a config file, put it in `home/.config/herdr/plugins/config/<plugin_id>/` and run `./install.sh`. Two plugins have one today: radar (`home/.config/herdr/plugins/config/hhdebb.herdr-radar/config.toml`) and auto-title (below). Link only files that exist: radar overwrites a link whose target is missing. Links are per file, so state that a plugin keeps in the same directory stays out of the repo. Two plugins need care:

- auto-title ignores its plugin config directory. It reads `~/.config/herdr-auto-title/config.env`, which mirrors as `home/.config/herdr-auto-title/config.env`.
- auto-title's `config.env` sets `HERDR_AUTO_TITLE_TRANSCRIPT=false`. With it on, a pi session without a `/name` gives its tab the first line of your first prompt, cut at 50 columns, which reads badly. With it off, a pi tab gets its directory and branch. Name a pi session with `/name` if you want a topic. Restart auto-title after an edit: `herdr plugin action invoke herdr.auto-title.restart`.
- auto-title runs as a service that herdr starts with the server. Its first start renames every tab and pane, including ones you named by hand. `[ui] prompt_new_tab_name = false` in `config.toml` stops herdr from asking for a tab name. A name typed at that prompt counts as yours, and auto-title would leave the tab alone.
- radar's `configure` action wrote three managed blocks into `config.toml`: a tab-bar entry in `[ui]`, `[theme.custom]`, and `[ui.sidebar.*]`. Each sits between `# >>> herdr-radar ... block` markers. Do not edit inside a block. The next `configure` or a radar settings change rewrites it. radar installs only when `config.toml` has a `[ui]` table.
- radar owns `[ui.sidebar.spaces]`. auto-title's optional `$topic` sidebar row needs the same table, so it is not set up. auto-title still names tabs and panes. radar's `row_label` option (`title`, `tab` or `both`) controls whether its Agents rows show the tab names that auto-title writes.
- The tab-bar block holds an absolute path to radar's state directory (`~/.local/state/herdr/plugins/hhdebb.herdr-radar`). On a new machine, run `herdr plugin action invoke hhdebb.herdr-radar.configure` to rewrite the blocks for that machine.
- radar draws its logos and state marks with its own font. Its install copies the font to `~/Library/Fonts` and writes a `font-codepoint-map` into the Ghostty config. A Ghostty that was already running does not use the map. It draws a stand-in font instead: an idle mark shows as `Δ`, and the pi logo shows as `τ`. The Ghostty config is tracked, and radar writes through its link, so commit any diff in the `# >>> herdr-radar font block` section. radar also writes the same block into `~/Library/Application Support/com.mitchellh.ghostty/config.ghostty` if that file exists. That file is not tracked, and Ghostty loads both, so the map appears twice. This is harmless. After a restore, reload Ghostty's configuration (`⌘⇧,`) or restart it. `herdr` reattaches to the running server. If a terminal cannot use the map, set `variant = "text"` in radar's config file to draw plain Unicode.
- radar's config file sets `follow_appearance = false`, and `config.toml` has `[theme] name = "catppuccin"`. The desktop is light, but the terminal and the herdr theme are dark. With the default, radar follows the desktop and writes its light palette, which is unreadable on a dark UI. With it off, radar reads the palette from `[theme] name`. `catppuccin` is herdr's default theme, so the look does not change. If you switch to a light theme, change that name, then run radar's `configure` action. With `follow_appearance` on, radar rewrites `config.toml` at each light or dark switch.

**tmux was dropped.** Its config is in git history (tag `v0.4-pi-first` and earlier). The tmux binary is still installed; remove it with `brew uninstall tmux`. The old config remapped the prefix to `C-a`; that has not been carried over to herdr.

## pi

`install.sh` links these into `~/.pi/agent/`. Paths are relative to `home/.pi/agent/`:

| File | What it is |
|-----------|------------|
| `settings.json` | Packages, default and enabled models, theme, shell |
| `extensions/context-status.ts` | Context-window bar, on the footer's first line |
| `extensions/account-status.ts` | Account behind the current provider, its plan usage (Claude and Codex logins), and whether it is a login or an API key, on the footer's second line. `/account-label <owner>` names an API key's owner. Labels stay in `~/.pi/agent/account-labels.json`, which is not tracked |
| `extensions/statusline-pi.ts` | Custom two-line footer. Line 1, the session: dir, branch, unpushed commits, context, session cost, today's cost, tool count, idle time. Line 2, the model: model, tok/s, account, plan usage. Adapted from luongnv89/pi-extensions, see [`NOTICES.md`](NOTICES.md) |

Extensions are linked one file at a time because `~/.pi/agent/extensions/` also holds `herdr-agent-state.ts`, which herdr generates and overwrites.

**Packages.** `settings.json` declares them, and pi installs them itself:

- `npm:@plannotator/pi-extension`
- `https://github.com/davebcn87/pi-autoresearch`
- `git:github.com/obra/superpowers` (see [Agent skills](#agent-skills-agents))

On a new machine run `pi update --extensions`. I tested this against a directory holding only `settings.json`: pi installed both packages. Superpowers was added later and hasn't been through that test. Plannotator depends on `node-pty`, and npm warns that its install script isn't approved yet; I haven't verified plannotator runs after a restore.

`pi list` also installs any missing declared package as a side effect, so use it for inspection only when you're fine with that. `doctor.sh` checks the package directories on disk instead.

**herdr extension.** `setup/herdr.sh restore` runs `herdr integration install pi`, which generates `extensions/herdr-agent-state.ts`. It is not tracked.

**settings.json is a live file.** pi writes it when you change models or add or remove packages, and it writes through the symlink (I tested this: the link survives). Those changes show up as diffs in this repo, so commit them. pi re-orders `packages` when it re-adds one.

**Never tracked:**

- `auth.json`: credentials.
- `trust.json`: your project paths.
- `models-store.json`, `sessions/`, `npm/`, `git/`, `bin/`: runtime state and restorable installs.
- `models.json`: your local llama.cpp provider. It has no secrets, but it's machine-specific.

pi also reads skills from `~/.agents/skills`; see below.

## Agent instructions (`home/.agents/instructions.md`)

`home/.agents/instructions.md` holds the instructions that every agent follows. It applies the unslop skill and the ASD-STE100 Simplified Technical English rules to all prose.

| Agent | How it loads the file |
|---|---|
| pi | `install.sh` links it to `~/.pi/agent/AGENTS.md` (an extra destination) |
| Codex | `install.sh` links it to `~/.codex/AGENTS.md` (an extra destination) |
| Claude Code | `home/.claude/CLAUDE.md` imports `@~/.agents/instructions.md`, which `install.sh` links to the same file |

Edit only `home/.agents/instructions.md`. To add another agent, add one `link` line in `install.sh` for that agent's global instructions path.

The STE100 rules come from the `ste100-writing-style` skill on your claude.ai account. Claude Code still loads that skill, so Claude sees the rules twice. Both copies say the same thing.

## Agent skills (`~/.agents`)

Every skill lives in one place, `~/.agents/skills`. pi and Codex read it directly. Claude Code reads only `~/.claude/skills`, so each skill gets a symlink there. `~/.pi/agent/skills` stays empty, because links there would duplicate what pi already reads. `doctor.sh` checks all three.

| Skills | Source | How they get into `~/.agents/skills` |
|---|---|---|
| Third-party (mattpocock/skills, herdrdev/herdr, cursor/plugins, anthropics/skills, ...) | `home/.agents/.skill-lock.json` records each source repo. Contents are not vendored | `skills-update` |
| Our own | `home/.agents/skills/` in this repo. Provenance is in [`NOTICES.md`](NOTICES.md) | `install.sh` links each one into `~/.agents/skills` and `~/.claude/skills` |

Restore or update third-party skills with `skills-update` from `.functions`:

```bash
skills-update            # install or update every skill in the lock file
skills-update unslop     # just the named skills
```

It runs `npx -y skills add <source> -g -a codex claude-code -s <name> -y` for each lock entry. The CLI installs the skill into `~/.agents/skills` and links it into `~/.claude/skills`. It also rewrites `skillFolderHash` in the lock file, so commit the diff after an update. After the run, `skills-update` removes the fields that differ per machine or per run (`lastSelectedAgents`, `dismissed`, and each skill's `installedAt` and `updatedAt`) from the lock file. The diff then holds only skill changes.

- Add a new skill with `npx skills add <repo> -g -a codex claude-code -s <name> -y`, then commit the lock diff (the CLI writes through the symlink).
- Always pass `-a codex claude-code`. `codex` installs into `~/.agents/skills`, and `claude-code` adds the link. Without `-a`, the CLI links into every agent it detects. On this machine that means extra links in `~/.pi/agent/skills`. Cursor, Gemini, Copilot and opencode read `~/.agents/skills`, so the CLI writes nothing for them.
- Don't use `npx skills update`. It reinstalls with `-g -y` and no `-a`, with the result above.
- `</dev/null` is required, otherwise `npx` swallows the loop's input and only the first skill installs.
- **Restore is not a pin.** `skills add` installs the latest upstream version, not the one in `skillFolderHash`, so restored skills can differ from the ones you had.

**Superpowers is not in the lock.** It ships a plugin for each agent, and each plugin adds a startup hook that loads `using-superpowers` into every session. The pi package also tells the model which pi tools replace Claude's `Skill`, `Task` and `TodoWrite`. Install it per agent:

- Claude Code: `superpowers@superpowers-marketplace` in `enabledPlugins` (`home/.claude/settings.json`).
- pi: `git:github.com/obra/superpowers` in `home/.pi/agent/settings.json`. `pi update --extensions` restores it.
- Codex: run `/plugins` inside `codex` and install Superpowers. That installs it on your ChatGPT account. `codex plugin add superpowers@openai-curated` looks equivalent but doesn't work. Codex loads catalog plugins from the account (`remote_plugin` feature) and ignores the local install. The catalog copy I saw was 5.1.0 (upstream is 6.4.2) and had no startup hook.

Each agent updates its own copy. `doctor.sh` checks all three and warns if superpowers skills show up in the lock, where they would load twice.

**The shared instructions apply unslop.** unslop comes from [cursor/plugins](https://github.com/cursor/plugins/tree/main/pstack/skills/unslop) and sets `disable-model-invocation: true`, so pi and Claude Code don't load it on their own. `home/.agents/instructions.md` tells pi and Codex to read it. `home/.claude/CLAUDE.md` imports it with `@~/.agents/skills/unslop/SKILL.md`. Both point at the installed copy, so `skills-update unslop` is the only upkeep.

## Claude Code (also configured)

Secondary to pi. `install.sh` links `settings.json`, `CLAUDE.md` (imports the [shared instructions](#agent-instructions-homeagentsinstructionsmd)), `statusline-command.sh` and `usage-aggregator.py` from `home/.claude/` into `~/.claude`. Skills come from `~/.agents/skills` (see [Agent skills](#agent-skills-agents)).

Not tracked: history, sessions, telemetry, caches, installed plugins (re-installed from `enabledPlugins` in `settings.json`), `hooks/herdr-agent-state.sh` (herdr overwrites it; reinstall with `setup/herdr.sh restore`, see [herdr TUI](#herdr-tui-optional)), and `skills/synced/`. Claude Code keeps your claude.ai account skills there and rewrites the folder on sync, so they stay Claude-only.

`home/.claude/settings.json` has no machine-specific paths. The herdr hook and the statusline command use `$HOME` (both run through a shell).

**Rex hook.** Rex.app adds a `SessionStart` hook to this file (`rex __internal session-start --agent claude ...`). It calls `rex` by name and ends with `|| true`, so it does nothing outside a Rex terminal, and it does nothing on a machine without Rex. Rex is a second terminal multiplexer next to herdr. This repo does not install it. Rex adds the same hook to `~/.codex/hooks.json`, which is not tracked. If you stop using Rex, delete the hook from both files.

`env.PATH` is Homebrew plus system directories only. Claude passes `env` values through literally, so `$HOME` and `~` do not work there and it cannot name nvm or `~/.local/bin`. Claude's subprocesses therefore get Homebrew's `node@24` (declared in `packages/Brewfile`), not the nvm default.

`doctor.sh` warns if a `/Users/` path creeps back in. herdr regenerates its hook entry and may re-add an absolute path when its integration is reinstalled.

## Legacy (not actively used)

- `bash/` — old bash prompt and profile
- `sublime/` — Sublime Text settings
- `iterm/` — iTerm2 color scheme
