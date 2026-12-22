<!--
Purpose: Explains how profiles, modules, mutable state, and checks fit together.
Type: explanation
-->

# Architecture

Audience: maintainers deciding where a dotfiles change belongs.

## Table of Contents

- [Repository Layout](#repository-layout)
- [How Symlinks Work](#how-symlinks-work)
- [Activation Scripts](#activation-scripts)
- [Docker Toolchain](#docker-toolchain)
- [Rebuild Output](#rebuild-output)
- [Formatter and Linters](#formatter-and-linters)
- [AI Agent Plugin Reconcile](#ai-agent-plugin-reconcile)
- [History](#history)

## Repository Layout

```text
flake.nix              - entry point; derives user from $SUDO_USER/$USER (impure); one
                         darwinConfiguration per hosts/*.nix; host-<name> checks evaluate
                         every profile; packages.darwin-rebuild pins bootstrap's first switch
hosts/
  work.nix             - { system, darwin, home } - darwin imports homebrew bundles + quicklook;
                         home imports the feature modules this host gets
  personal.nix         - same shape; also sets dotfiles.claude.model = "opus"
  work-atdj.nix        - same shape; common homebrew bundle + the work-atdj extras bundle
                         (Claude desktop app and Claude Code CLI);
                         home modules zsh/git/gcloud/ai/colima/docker/vscode/gitea/zscaler/cachepurge
                         (no mise, no langfuse)
modules/
  darwin/default.nix   - imports system.nix + homebrew/
  darwin/system.nix    - nix daemon handoff, Touch ID for sudo, global sudo cache (one prompt per
                         rebuild), Rosetta, the /etc/dotfiles-profile marker rebuild.sh checks,
                         zsh completion/prompt handoff to home-manager, known-hash takeover of
                         a Determinate-hook-only /etc/zshrc
  darwin/homebrew/     - default.nix: homebrew behavior (zap cleanup, upgrades, --force, brew
                         maintenance + cask dequarantine activations)
                         common.nix: the audited 3-way intersection - only packages every host
                         declares; work.nix / personal.nix / work-atdj.nix: host extras
                         (hosts pick bundles by import; lists auto-merge)
  darwin/quicklook.nix - feature: QuickLook preview plugins (casks + quarantine strip/refresh)
  home/lib/reconcile.nix - mkReconcile: the single way activation shell is written - wraps
                         scripts in writeShellApplication (shellcheck at build time, strict
                         mode, declared tool deps on PATH, atomic json_edit, dry-run aware)
  home/legacy.nix      - one-time migration sweeps; DELETE once every host has run a rebuild
                         containing it (see file header)
  home/default.nix     - core home config every host gets: packages, app symlinks, fonts;
                         imports legacy.nix
  home/zsh.nix         - feature: zsh + starship + direnv (+ zshSetup: ~/.zshrc_conf dir,
                         brew-completions cache)
  home/git.nix         - feature (all 3 hosts): global git keys (rerere.enabled) written into the
                         user-owned ~/.gitconfig via the git CLI, not programs.git
  home/mise.nix        - feature (work/personal): mise tool versions (+ miseSetup)
  home/herdr.nix       - feature (work/personal): herdr plugins pinned by commit (+ herdrPluginsSetup),
                         `herdr-worktree-clean` command
  home/herdr-plugins/  - live-linked local herdr plugins (worktreeinclude: copies .worktreeinclude
                         files into new worktrees, like `claude -w`; reviewr-autoopen: opens
                         reviewr in repo workspaces its own auto-open misses)
  home/gcloud.nix      - feature: gcloud shell wiring, config, components (+ gcloudSetup)
  home/ai/             - feature (directory): AI agent config, one self-contained unit per agent
      default.nix      - umbrella imports, the per-host dotfiles.skills.extraDirs option, the
                         skillsHub activation, and the shared rationale (playwrightMcp,
                         absolute paths)
      skills-hub.nix   - the ~/.agents/skills hub script (per-skill links, first source wins,
                         prune undeclared links); also run by the skills-hub flake check
      claude/          - default.nix (symlinks, MCP, reconcile, per-host dotfiles.claude.model
                         option for the `claude` alias's --model) + langfuse.nix (TEMPORARY
                         CC_LANGFUSE_TAGS patch); declared plugins install via claudePlugins
      codex/           - default.nix (config.toml upsert of model, effort, the secret-deny
                         permissions profile, and the auto-approved playwright MCP; herdr hook,
                         backup sweep;
                         no skills link - Codex reads the hub natively and owns ~/.codex/skills)
                         + langfuse.nix (TEMPORARY tracing plugin install)
      antigravity.nix  - symlinks into ~/.gemini/config, playwright plugin, herdr hook,
                         settings and hooks.json merge-reconcile,
                         sweep of both agy's plugin store and ~/.gemini/extensions
      copilot.nix      - symlinks, herdr and secret-guard hooks, MCP config, the `copilot` alias
                         auto-approving playwright, plugin-store reset
      opencode.nix     - symlinks, herdr plugins, tui.jsonc, opencode.json (MCP, permissions)
  home/colima.nix      - feature (all 3 hosts): autostarts colima at login and prunes docker (weekly; unused images monthly) and fstrims via launchd agents
  home/docker.nix      - feature (all 3 hosts): reconciles Docker credentials and Homebrew
                         CLI plugin discovery via an atomic jq merge, not a symlink
  home/vscode.nix      - feature (all 3 hosts): settings.json, keybindings.json + Biome fallback config
                         links, biome + nixd packages, and the extension reconcile (dotfiles.vscode.extensions
                         option: base list here, hosts may append; undeclared ones are uninstalled)
  home/zed.nix         - feature (work, personal): settings.json link and the extension prune
                         (removes installed extensions not in settings.json's auto_install_extensions)
  home/gitea.nix       - feature (work, work-atdj): local Gitea+Postgres via Docker Compose,
                         gitea-up/-down/-status/-logs shell functions
  home/langfuse.nix    - feature (work, personal): local Langfuse stack via Docker Compose,
                         langfuse-up/-down/-status/-logs shell functions; the
                         compose file mounts clickhouse-logs.xml (caps ClickHouse system-log growth)
  home/zscaler.nix     - feature (work, work-atdj): Zscaler MITM cert wiring - NODE_EXTRA_CA_CERTS,
                         git http.sslcainfo, colima guest VM trust (vscode.nix reads
                         the NODE_EXTRA_CA_CERTS value too); the cert file itself stays
                         user-owned, not nix-managed (public repo)
  home/cachepurge/     - feature (all 3 hosts): default.nix wraps cache-purge.sh (plain bash,
                         shellcheck-gated) as the `cache-purge` command + the auto activation;
                         every rebuild deletes stale tool and app caches, superseded IDE
                         settings and Xcode device symbols, build artifacts and the
                         node_modules/.venv/venv of projects idle 14 days
home/                  - config files live-symlinked into ~/.config/, ~/.claude/, etc.
  ai/                  - shared AGENTS.md, per-agent settings/, agents/, and hooks/ (vendored
                         herdr output and the Copilot secret guard); skills live in the skills repo
  vscode/              - VS Code user settings.json and keybindings.json (only these are linked; the
                         rest of Code/User is VS Code's runtime state)
  zed/                 - Zed settings.json: Gruvbox Dark, ACP agents, ty/Ruff, tsgo/Biome (only this
                         file is linked; keymap.json and the rest of ~/.config/zed stay Zed's)
  biome/               - Biome's user-level fallback biome.json (used only by projects without
                         their own Biome config)
treefmt.nix            - formatter config (nixfmt RFC-style) consumed by treefmt-nix
rebuild.sh             - shim: `nix run`s the flake-pinned `rebuild` (scripts/rebuild)
scripts/rebuild/       - `rebuild` (rebuild.sh) and `rebuild-format` (format.sh) as
                         writeShellApplication packages; rebuild re-applies the flake (profile
                         defaults to /etc/dotfiles-profile, a mismatch aborts without --force),
                         logs the raw run and prints the grouped summary
scripts/git-sync.sh    - pulls a checkout on main; on conflict backs up local state to a
                         rebuild-backup/* branch and resets to upstream (rebuild.sh, sync-skills.sh)
scripts/fixtures/      - captured rebuild streams + golden output for the rebuild-format check
bootstrap.sh           - one-time setup: Nix, symlink, skills checkout, first switch (pinned
                         darwin-rebuild), git hooks
sync-skills.sh         - clones or pulls the skills repo beside this checkout and links it to
                         ~/.dotfiles-skills; run by rebuild.sh and bootstrap.sh before the switch
docs/                  - extended documentation (you are here)
```

Hosts select feature modules through imports such as Homebrew bundles.
Permanent reconciles live beside their feature through `mkReconcile`.
One-time migration sweeps live in `legacy.nix`.

Homebrew `cleanup = "zap"` removes retired packages. Activation shell never
uninstalls them. A `TEMPORARY` file is designed for whole-file removal.

## How Symlinks Work

`mkOutOfStoreSymlink` points config paths directly at this repo via `~/.dotfiles`, so edits to files under `home/` are immediately live - no rebuild needed. Only run `rebuild` when changing a `.nix` file.

`home/ai/AGENTS.md` is symlinked to every AI agent's canonical location:

| Target path                          | Agent       |
|--------------------------------------|-------------|
| `~/.claude/CLAUDE.md`                | Claude Code |
| `~/.codex/AGENTS.md`                 | Codex       |
| `~/.config/opencode/AGENTS.md`       | opencode    |
| `~/.copilot/copilot-instructions.md` | Copilot     |
| `~/.gemini/config/AGENTS.md`         | Antigravity |

Skills live in the separate [skills repo](https://github.com/choonchernlim/skills),
checked out beside this one. `sync-skills.sh` clones it when missing, pulls it
when it is on `main`, and points `~/.dotfiles-skills` at it. `rebuild.sh` and
`bootstrap.sh` run it before every switch.

`modules/home/ai/skills-hub.nix` builds `~/.agents/skills` as a real directory.
Its `skillsHub` reconcile links each skill (a subdirectory with a `SKILL.md`)
from `~/.dotfiles-skills/skills` first, then from each host's
`dotfiles.skills.extraDirs` in order. Codex, Copilot, and OpenCode discover that
hub natively. Claude Code (`~/.claude/skills`) and Antigravity
(`~/.gemini/config/skills`) receive their own directory links to the hub.

| Choice | Reason |
| --- | --- |
| Live directories, not a flake input | Skill edits stay live without a rebuild. |
| Per-skill links in a real directory | Several sources can share one hub. Agents' runtime state (`.trash/`, `synced/`, `.system/`) lands in the hub directory, outside any checkout. |
| First source wins a name, with a warning | No agent sees one skill name twice; the skills repo always beats an extra dir. |
| Prune undeclared links, keep real directories | A skill removed at its source, or a dropped extra dir, leaves no stale entry; agent runtime state is never touched. |
| Sync in the scripts, not in activation | The hermetic activation PATH has no ssh, and the clone reuses the auth that fetched this repo. |
| Clone URL derived from this repo's origin | The protocol that fetched the dotfiles fetches the skills. `SKILLS_REPO` overrides it. |

A skill edit is live without a rebuild; a new or deleted skill directory is
covered in [the gotchas](gotchas.md). Nix never touches `~/.codex/skills`, where
Codex writes bundled system skills. Per-agent settings live under
`home/ai/settings/`.

The pre-commit review in `AGENTS.md` delegates its review passes to a
`reviewer` subagent. Each agent gets its own definition under
`home/ai/agents/<agent>/`, in that agent's native format, and the definition
sets its model and effort:

| Target path | Agent | Model / effort |
| --- | --- | --- |
| `~/.claude/agents/reviewer.md` | Claude Code | `opus`, `high` |
| `~/.codex/agents/reviewer.toml` | Codex | inherits `codexModel`, `high` |
| `~/.gemini/config/agents/reviewer.md` | Antigravity | `pro` tier (agy has no per-subagent effort) |
| `~/.copilot/agents/reviewer.agent.md` | Copilot | `claude-opus-5.5`, `high` |
| `~/.config/opencode/agents/reviewer.md` | opencode | inherits the session model, `high` |

The herdr agent-state hooks that `herdr integration install` generates are
vendored under `home/ai/hooks/<agent>/` for every agent and linked into each
agent's config dir. opencode's are plugins rather than hooks, loaded through
`tui.jsonc` and `cli.json`. The `SessionStart` entries in `settings/claude.json`,
`settings/copilot.json`, and `settings/codex-hooks.json` (linked as
`~/.codex/hooks.json`) call them through `$HOME`, so
every host resolves the same path; the `hook-paths` flake check fails if a
`'~/` path creeps back in. agy rewrites `~/.gemini/config/hooks.json` itself,
so `antigravitySettings` merges in only the `herdr` group from
`settings/antigravity-hooks.json`, which the `hook-paths` check also covers.
The scripts exit early outside a herdr pane.
Only `home/.config/herdr/config.toml` and `home/.config/herdr/sounds/` are
tracked; `.gitignore` allowlists them and ignores the rest of herdr's runtime
state. That config turns on in-herdr toasts (popups are off by default), plays
`sounds/done.mp3` when an agent finishes and `sounds/request.mp3` when one needs
input, binds `prefix+a` / `prefix+shift+a` to cycle
agents, which herdr leaves unset, and binds `prefix+shift+v` to toggle the
reviewr pane (`prefix+shift+r` is herdr's default `reload_config`).

herdr plugins (the reviewr diff-review pane) are declared in
`modules/home/herdr.nix` and installed on rebuild with `herdr plugin install
--ref <commit>`; a plugin already installed at its pinned commit with its
manifest on disk is skipped, and one whose recorded path went stale (a moved
checkout or dev root) is uninstalled and reinstalled. To bump one, change its
`ref` there.

Every subdirectory of `home/herdr-plugins/` with a `herdr-plugin.toml` is a
local plugin, and `herdrPluginsSetup` links each under its manifest `id` with
`herdr plugin link` (the path is the live checkout, so edits apply without a rebuild); a link
whose recorded manifest is not the live checkout's, or whose recorded `version`
differs from the manifest's, is unlinked and relinked (herdr copies the manifest
into `plugins.json` at link time, so bump `version` to roll out a manifest edit).

Then it prunes: every registered plugin that is neither in the `plugins` list
nor a local plugin directory is uninstalled (GitHub) or unlinked (local), so a
removal or rename reaches every host on its next rebuild. The prune is skipped
when the plugin list cannot be read or `home/herdr-plugins/` is missing.

`worktreeinclude`: on `worktree.created` (herdr's `prefix+shift+g`) it copies files that match the main checkout's `.worktreeinclude` and are gitignored
into the new worktree, which is what `claude -w` does. It also runs on
`worktree.opened` and then copies only files the worktree lacks, so a worktree
whose created hook never ran is backfilled and local edits are never overwritten.

`reviewr-autoopen`: reviewr opens its pane only on `worktree.created` and
`worktree.opened`, so two kinds of repo workspace never get one: a plain
workspace (`herdr workspace create`, which fires only `workspace.created`; a later
`worktree open` reuses it with `already_open`, which reviewr skips), and the main
space herdr creates beside a new linked worktree (the worktree event names only
the linked worktree's workspace). On `workspace.created` in a git repo it opens
the reviewr pane with `herdr plugin pane open --no-focus`, split right like
reviewr's default. A plain workspace gets it at once; one that carries repo info
first waits up to 5s for reviewr's own pane, so the two never both open one.

## Activation Scripts

`mkReconcile` in `modules/home/lib/reconcile.nix` is the only way activation
shell is written. A raw string in `home.activation` is never acceptable.

`mkReconcile` wraps each script in `writeShellApplication`, so shellcheck
fails the build on quoting and syntax errors, and strict mode makes a tool
missing from the hermetic activation `PATH` fail activation instead of
no-oping. It also declares tool dependencies through `path`, provides an
atomic `json_edit` (keeps the file's mode, and warns instead of writing when
jq fails), and respects `--dry-run`. Agent CLIs are not on that
`PATH`, so they are called by absolute `/opt/homebrew/bin` path.

Shellcheck does not check that commands exist. The `activation` flake check
builds every script on every profile. Evaluating it fails on any
`home.activation` entry this repo defines without `mkReconcile`; an inline
`home-manager.sharedModules` module needs `_file` so its entries count as the
repo's.

## Docker Toolchain

Every profile installs Colima, the Docker CLI, Buildx, Compose, and the
Keychain credential helper from the common Homebrew bundle. Colima supplies
the Docker engine without requiring Docker Desktop.

`modules/home/docker.nix` merges settings into Docker's writable
`~/.docker/config.json`. It preserves runtime additions while declaring
Keychain credentials, the GCP helper, and Homebrew's CLI plugin directory.

## Rebuild Output

The root `rebuild.sh` is a shim that runs `nix run --impure .#rebuild`, the
`scripts/rebuild/` package: pinned bash 5 and tools, shellchecked at build time.
That command runs as two processes. The one you launch (outer) re-executes
itself with `REBUILD_INNER=1` (inner). The inner run does the work - repo sync,
`sudo`, `darwin-rebuild switch` - and prints a raw stream. The outer run tees
that stream to `~/.cache/dotfiles/rebuild-<timestamp>.log` (newest 10 kept) and
pipes it through `rebuild-format`. It then prints a footer, or on a
failure the failed phase, the last 40 raw lines, and the log path. `-v` skips the
formatter and prints the raw stream, still logged.

The formatter is a rule table, one `case` arm per known line shape. Its contract:

- A line that matches no rule is printed dimmed under the current section and is
  never dropped, so reworded upstream output makes the summary noisier, not
  quieter.
- Known warnings (`options.json`, a dirty git tree) collapse to one counted line.
  Any other `warning:` prints in full with an "investigate" note, so a new
  warning is still a regression you see.
- After an `error:` the section that was cut short prints no success line.

The `rebuild-format` flake check replays the captured streams in
`scripts/fixtures/` through the packaged formatter and diffs against the
`.expected` files. `rebuild` itself is
never run by an agent, so this is the verification. Fixtures use synthetic paths
only, as this repo is public. After changing a rule, regenerate the expected files
with the command the failing check prints.

Homebrew's own noise is suppressed at the source. nix-darwin runs `brew bundle`
as `sudo --preserve-env=PATH ... env brew bundle` from a script started under
`env -i`, so `environment.variables` never reaches it. The Homebrew variables
therefore live in `homebrew.onActivation.extraEnv`
(`modules/darwin/homebrew/default.nix`), and `environment.variables` only covers
interactive `brew`. `cache-purge --auto` is quiet by design for the same reason;
its dry run keeps the full listing. Its figure is measured, not assumed: each
tool cache is sized before and after that tool's own GC, so `uv cache prune`
(which keeps everything still referenced) honestly reports 0, and a GC command
that exits non-zero is named instead of silently counted as freed. `uv cache
prune` waits only 5 seconds for uv's cache lock, which a long `uv run` holds.

## Formatter and Linters

The repo uses treefmt-nix (nixfmt) for formatting and git-hooks.nix for pre-commit enforcement.

```sh
nix fmt                                               # format all .nix files
nix build --impure .#checks.aarch64-darwin.formatting # formatting gate (CI-style)
nix build --impure .#checks.aarch64-darwin.pre-commit # lint gate (statix + deadnix + shellcheck + AGENTS.md paths)
nix build --impure .#checks.aarch64-darwin.rebuild-format # golden test for the rebuild summary
nix flake check --impure --no-build                   # + evaluates every host profile
nix build --impure .#checks.aarch64-darwin.activation # shellchecks every mkReconcile script
nix build --impure .#checks.aarch64-darwin.skills-hub # runs the skills hub script on a fixture HOME
scripts/check-warnings.sh                             # no new evaluation warnings on any profile
direnv allow && direnv exec . true                    # install .git/hooks/pre-commit by hand
```

Direnv refreshes the pre-commit hook through `.envrc` whenever the repository
is entered. The hook runs nixfmt, statix, deadnix, shellcheck, and
`scripts/test_agents_md.py`, which fails when a backticked path in `AGENTS.md`
no longer exists. Its binaries
come from Nix store paths rather than the ambient `PATH`. Shellcheck skips the
files that are not standalone bash: `cache-purge.sh` and `scripts/rebuild/*.sh`
(fragments that `writeShellApplication` wraps and shellchecks at build time)
and `.envrc`.

`.github/workflows/check.yml` runs the same gate on every push to `main` and
every pull request, on an Apple silicon runner: it evaluates every check and
profile, builds every check except the full `host-<name>` systems, and runs
`scripts/check-warnings.sh`. `rebuild` pulls `main` first, so this is what keeps
a commit from one machine from breaking the others.

`nix develop` alone creates a transient garbage-collection root. Nix-direnv
creates a persistent root under `.direnv/` after `direnv allow`, which
keeps the hook closure available.

Activation scripts receive the same treatment. `mkReconcile` wraps each one
in `writeShellApplication`, so shellcheck rejects undeclared tool
dependencies while building.

Claude Code (`.claude/settings.json`) and Codex (`.codex/hooks.json`) declare the
same PostToolUse hook. It runs `scripts/format-hook.sh`, which auto-formats the
`*.nix` files an edit touched: it reads Claude's `file_path` and the file headers
of a Codex `apply_patch`. It gracefully no-ops if nixfmt is not yet on PATH
(pre-`rebuild`). The `agent-hooks` flake check fails evaluation when the two hook
blocks drift apart. Codex runs project hooks only after the project is trusted.

Both agents also cap the size of one tool output: `bashOutputMaxChars` in
`.claude/settings.json` and `tool_output_token_limit` in `.codex/config.toml`.
The root `.ignore` keeps `flake.lock` out of ripgrep-based agent search, which
the Read deny alone does not; `rg -u` overrides it.

## AI Agent Plugin Reconcile

Each agent keeps a plugin or extension store that nix does not own, so removed
config would silently persist. A per-agent reconcile activation sweeps each
store on every rebuild.

| Agent | Module | Sweep | Keep-set |
| --- | --- | --- | --- |
| Claude Code | `ai/claude/default.nix` | Keep-set prune of `installed_plugins.json`, `known_marketplaces.json`, and the `marketplaces`/`cache` dirs, then `claudePlugins` installs every declared plugin that is absent; the playwright MCP is removed and re-added on every rebuild; undeclared MCP servers are not pruned | playwright MCP, plus whatever `home/ai/settings/claude.json` lists under `enabledPlugins` and `extraKnownMarketplaces` (read at eval time) |
| Codex | `ai/codex/default.nix` | Stale-backup sweep only; the playwright MCP table is rewritten by the `config.toml` upsert | none - Codex has no list-and-prune |
| Gemini CLI | `ai/antigravity.nix` | Remove every dir under `~/.gemini/extensions/`; reset `extension-enablement.json` to `{}` | none |
| Antigravity (agy) | `ai/antigravity.nix` | Sweep `~/.gemini/config/plugins/*`; reset `import_manifest.json` | playwright, declared as a nix symlink in `home.file` |
| Copilot | `ai/copilot.nix` | `rm -rf ~/.copilot/installed-plugins`; clear `installedPlugins` and drop the snake_case `installed_plugins` in `config.json` | none |

Removing the Gemini CLI extensions is the critical step. Extensions installed
there are auto-imported into Antigravity when `agy` starts, so removing only
the Antigravity copy lets them re-appear.

The Claude langfuse tag patch (`ai/claude/langfuse.nix`) and the Codex langfuse
plugin install (`ai/codex/langfuse.nix`) are `TEMPORARY` files, designed for
whole-file removal.

Each reconcile also cleans stale `.hm-bak` files and agent-written dated
backups (`settings.json.YYYYMMDD`) in its agent dir. That cannot unblock a
stale `settings.json.hm-bak`, which home-manager's `checkLinkTargets` trips
over before any activation runs, so `rebuild.sh` sweeps `*.hm-bak` under every
agent config dir first. That ordering is also why Antigravity's
`settings.json` is merge-reconciled instead of symlinked.

## History

This repository replaced the retired
[Ansible setup](../../mac-dev-bootstrap/). Each capability moved to a Nix
feature or was removed. `modules/home/legacy.nix` owns the remaining
one-time sweeps, including the `devRootMigration` activation that rewrites
path-keyed state after the `~/Documents/development` to `~/Developer` move.

The remaining migration follow-up is the deliberate design of
`system.defaults`. Its placeholder stays commented in
`modules/darwin/system.nix`.
