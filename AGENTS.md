# DOTFILES

macOS dev environment: zsh + oh-my-zsh + powerlevel10k, Herdr (desktop app + herdr-core; the herdr TUI is optional and replaced tmux), Homebrew, and coding-agent config.
**pi is the primary agent**; Claude Code is also configured (secondary).
Config lives under `home/`, a mirror of `$HOME`. `install.sh` symlinks each file (no Stow yet).

## STRUCTURE

```
dotfiles/
├── home/             # Mirror of $HOME: home/<path> is linked to ~/<path>, one link per file
│   ├── .aliases, .functions                 # shared aliases and shell functions
│   ├── .zshenv, .zshrc, .zprofile, .p10k.zsh  # zsh (.zshenv: PATH for every zsh, also zsh -c)
│   ├── .config/herdr/config.toml            # config.toml only (rest of ~/.config/herdr is runtime state)
│   ├── .config/ghostty/config               # Ghostty; radar writes its font-codepoint-map block through the link
│   ├── .pi/agent/                           # PRIMARY agent: settings.json + extensions/*.ts (per file)
│   ├── .claude/                             # SECONDARY: Claude Code config (settings.json, CLAUDE.md, statusline)
│   └── .agents/                             # instructions.md (every agent), .skill-lock.json (third-party skills, restored not vendored), skills/ (our own)
├── packages/         # What to install: Brewfile (Homebrew), herdr-plugins (herdr plugins)
├── setup/            # Scripts that install and check a tool: herdr.sh (restore, check); doctor.sh runs each check
├── docs/superpowers/ # Design docs and plans
├── NOTICES.md        # Provenance + license text for third-party files (pi extension, home/.agents/skills)
├── doctor.sh         # Read-only health check (links, prereqs, config, repo hygiene)
├── install.sh        # Symlinks home/ into $HOME, backs up existing files
├── bash/ sublime/ iterm/   # Legacy, not actively used
└── .claude/          # Project-local Claude settings (settings.local.json is gitignored)
```

## WHERE TO LOOK

| Task | Location |
|------|----------|
| Add alias | `home/.aliases` |
| Add shell function | `home/.functions` |
| PATH for login shells | `home/.zprofile` |
| Interactive shell config, plugins, nvm, uv | `home/.zshrc` |
| Prompt appearance | `home/.p10k.zsh` (regenerate with `p10k configure`) |
| Add a third-party skill | `npx skills add <repo> -g -a codex claude-code -s <name> -y` (see README; never omit `-a`) |
| Add our own skill | `home/.agents/skills/<name>/`, then `./install.sh` (links it into `~/.agents/skills` and `~/.claude/skills`) and a `NOTICES.md` entry if not original |
| Restore or update agent skills | `skills-update [name...]` (in `home/.functions`), then commit the lock diff |
| Update every tool on a machine | `update-all` (in `home/.functions`): brew, nvm latest LTS saved as a full version, oh-my-zsh, pi packages, `hc`, `skills-update`. Nothing is pinned, so run it on each machine, then commit the lock diff. See README "Keep machines up to date" |
| Superpowers | One plugin per agent, never the lock: Claude `enabledPlugins`, pi package in `home/.pi/agent/settings.json`, Codex `/plugins` (not `codex plugin add`, which Codex ignores) |
| Global agent instructions (writing rules: unslop + STE100) | `home/.agents/instructions.md` only. pi and Codex load it as their global AGENTS.md; `home/.claude/CLAUDE.md` imports it |
| Herdr app and herdr-core | Install: `cask "herdr-app"` in `packages/Brewfile`; the app installs herdr-core (`hc`) on first launch. Config in `~/.config/herdr-app/` is not tracked (see ANTI-PATTERNS). Agents in the app use the `herdr-app` skill. See README "Herdr app" |
| herdr config (TUI) | `home/.config/herdr/config.toml` (herdr writes it through the symlink; validate with `herdr config check`) |
| Add a herdr plugin | `herdr plugin install owner/repo`, then add `owner/repo[/subdir]` to `packages/herdr-plugins` (`doctor.sh` warns on drift) |
| Restore herdr plugins and agent integrations | `setup/herdr.sh restore` (integrations are generated files, never tracked) |
| herdr plugin config | `home/.config/herdr/plugins/config/<plugin_id>/<file>`, only for files that exist. auto-title reads `home/.config/herdr-auto-title/config.env` instead |
| pi settings (packages, models, theme) | `home/.pi/agent/settings.json` (edit here; pi also writes it through the symlink, so commit its diffs) |
| pi local extension | `home/.pi/agent/extensions/<name>.ts`, then add provenance to `NOTICES.md` if not original |
| Restore pi packages on a new machine | `pi update --extensions` (reads `home/.pi/agent/settings.json`) |
| Claude Code settings / statusline | `home/.claude/` (edit here; `~/.claude` entries are symlinks) |
| Add a brew package | `packages/Brewfile`, then `brew bundle --file=packages/Brewfile`. uv comes from the Brewfile; a uv installer copy in `~/.local/bin` shadows it (`doctor.sh` warns) |
| Link a new file into $HOME | put it under `home/` at its live path, then `./install.sh` (no edit to `install.sh`; `doctor.sh` checks it via `install.sh --check`). Only a file that needs a second destination or a directory link gets an explicit `link` line |
| Health check / verify setup | `./doctor.sh` (run after any change to `install.sh`, `home/` or `packages/`) |

## CONVENTIONS

- Home-dir files are symlinks to this repo. Edit the repo copy, not a copy in `$HOME`.
- Config and installation stay apart. `home/` holds config, and its path equals the live path under `$HOME`. `packages/` lists what to install. `setup/` holds the scripts that install it. A tool that keeps its install list inside its own file (pi `settings.json`, `.skill-lock.json`) keeps that file in `home/`, where the tool writes it.
- `install.sh` must stay idempotent and back up anything it replaces to `~/.dotfiles_backup/`.
- Use `$HOME`, not hardcoded `/Users/<name>` paths.
- nvm is lazy-loaded for fast startup. Don't replace it with an eager `source nvm.sh`.
- Commit small, one concern per commit.
- `install.sh --check` and `doctor.sh` must stay read-only. New unguarded `source`/command lines in `home/.zshrc` should get a matching prerequisite check in `doctor.sh`.

## ANTI-PATTERNS

- Committing secrets, tokens, or `*.local` files (see `.gitignore`).
- Committing agent runtime state or credentials: pi's `auth.json`, `trust.json`, `models-store.json`, `sessions/`, `npm/`, `git/`; Claude's history, sessions, telemetry, plugin caches. `doctor.sh` fails if `auth.json`/`trust.json`/`models-store.json` get tracked.
- Letting installers append to `home/.zshrc` or `home/.zprofile` unreviewed. Installers for
  Codex, Antigravity and similar tools add PATH lines, often with an absolute `/Users/` path. Review, dedupe, or move them deliberately. `doctor.sh` warns when one appears.
- Tracking herdr-generated files: `~/.pi/agent/extensions/herdr-agent-state.ts` and `~/.claude/hooks/herdr-agent-state.sh`. Restore both with `setup/herdr.sh restore`. Do not run `herdr integration install claude`. It adds a second hook entry with an absolute path to the tracked `settings.json`. Only add files to `home/.pi/` and `home/.claude/` that we author or have attributed.
- Tracking or linking files in `~/.config/herdr-app/`. The app saves by writing a temporary file and renaming it, which replaces a link. Most of the directory is runtime state: `view.json`, `shared.json`, `data/`, `seen.json`, `installed.json`, `window.json`, `windows.json`, `frame/`, `icons/`, `mods/` (shipped), `layouts/.state/`, `telemetry/`, `update-notes*`, `herdr-app.sock`, `AGENTS.md`, `*.d.ts`.
- Re-adding tmux config. herdr replaced tmux; the old config is in git history (tag `v0.4-pi-first`).
- Tracking herdr runtime state (`herdr*.sock`, `*.log`, `session.json`, `session-snapshots/`, `release-notes.json`). Only `home/.config/herdr/config.toml` is tracked.
- Linking a whole directory of `home/` (for example `~/.pi/agent/extensions` or `~/.config/herdr`). Tools write generated files into the same directories, so links are per file. Only our own skill directories are linked as directories.
- Tracking installed herdr plugins (`plugins/github-installations/`, `plugins.json`). List the source in `packages/herdr-plugins` instead.
- Linking a herdr plugin config file that does not exist yet. radar overwrites a link whose target is missing.
- Calling `pi list` from scripts or checks. It installs missing packages as a side effect; inspect the package directories on disk instead.
- Adding a skill to `home/.agents/skills/` or an extension to `home/.pi/agent/extensions/` without recording its source and license in `NOTICES.md`.
- Vendoring third-party skills into this repo (public; most are MIT and need their notice). Restore them via `.skill-lock.json`; restore installs latest upstream, not a pinned version.
- Running `skills add` without `-a codex claude-code`. With no `-a`, the CLI links into every agent it detects, which adds duplicate links in `~/.pi/agent/skills`. With only `-a codex`, Claude Code never sees the skill.
- Running `npx skills update`: it reinstalls without `-a`, with the same result. Use `skills-update`.
- Putting skills anywhere but `~/.agents/skills`. `~/.pi/agent/skills` stays empty, and `~/.claude/skills` holds only symlinks into `~/.agents/skills` (plus `synced/`, which Claude Code manages for claude.ai account skills).
- Adding `obra/superpowers` skills to the lock. Each agent gets superpowers from its own plugin, so lock copies would load twice. `doctor.sh` warns.
- Editing an installed skill under `~/.agents/skills` (unslop included). The next update overwrites it.
- Putting instructions meant for every agent into one agent's file (`home/.claude/CLAUDE.md`, a new `home/.pi/AGENTS.md`). Edit `home/.agents/instructions.md`, which every agent loads.
- Editing legacy dirs (`bash/`, `sublime/`, `iterm/`) unless asked.
