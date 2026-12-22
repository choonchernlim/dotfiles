<!--
Purpose: Records runtime behaviors that can surprise maintainers and their safe response.
Type: reference
-->

# Gotchas

Audience: maintainers diagnosing rebuild, runtime-state, or tool-discovery behavior.

Known quirks and non-obvious behavior in this repo.

**Homebrew cleanup is `"zap"` on every profile.**
`modules/darwin/homebrew/default.nix` sets `homebrew.onActivation.cleanup = "zap"` - packages not declared in `modules/darwin/homebrew/{common,work,personal,work-atdj}.nix` are removed automatically on each switch. Declared lists are the single source of truth; there is no manual `brew uninstall` step.

**Docker CLI plugins come from Homebrew.**

- Ownership: [Docker toolchain](architecture.md#docker-toolchain)
- Reconcile: exposes Homebrew's plugin directory and removes only a broken
  per-user Buildx link
- Verification: `docker buildx version` succeeds after `rebuild`

**`rebuild` refuses a profile that doesn't match this machine.**
Each switch records its profile in `/etc/dotfiles-profile`. A mismatched
explicit profile aborts unless `--force` is present because zap can remove
host-specific packages. The first `bootstrap.sh` call therefore requires a
profile argument.

**Determinate Nix can take over `/etc/zshrc`.**
After a macOS update resets `/etc/zshrc`, a file holding only the Determinate
`# Nix ... # End Nix` hook can end up where the nix-darwin symlink was.
`modules/darwin/system.nix` lists that file's hash in `knownSha256Hashes`, so
activation moves it to `/etc/zshrc.before-nix-darwin` and restores the symlink.
That move replaces the Apple original kept under that name, so the nix-darwin
uninstaller would restore only the hook. If `rebuild` aborts with "Unexpected
files in /etc" on `/etc/zshrc` again, check that the file holds nothing but
that hook. Then add its `shasum -a 256 /etc/zshrc` to `knownSha256Hashes`.

**The Claude `reviewer` subagent's model can be silently overridden.**
`model: opus` in `home/ai/agents/claude/reviewer.md` beats the
`CLAUDE_CODE_SUBAGENT_MODEL=sonnet` that `home/ai/settings/claude.json` sets,
unless `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` is also set. `CLAUDE_CODE_EFFORT_LEVEL`
beats its `effort: high`. Setting either of those two variables downgrades every
review pass, and so does a `model` passed on the spawn call.

**AI-agent plugins and extensions are nix-managed.**
Anything installed outside this repo (via `claude plugin install`, `codex plugin add`, `agy plugin import`, `gemini extensions install`, etc.) is removed on the next `rebuild`. To keep a plugin, declare it in nix - for Claude that means `enabledPlugins` plus the matching `extraKnownMarketplaces` entry (an HTTPS git URL) in `home/ai/settings/claude.json`, which the reconcile reads as its keep-set and `claudePlugins` installs from on rebuild. A plugin without a marketplace entry fails at eval. Plugins that need sign-in (Figma) still need a one-time browser login (`/mcp`, select the server, Authenticate); it survives rebuilds. See [AI Agent Plugin Reconcile](architecture.md#ai-agent-plugin-reconcile) for details.

**Skills live in one hub: `~/.agents/skills`.**
The [architecture guide](architecture.md#how-symlinks-work) owns the link
layout. Never add another Codex, Copilot, or OpenCode skills link because it
would list each skill twice.

Skills are authored in the separate skills repo, which `sync-skills.sh` checks
out beside this one. `rebuild` pulls the checkout only when it is on `main`, so
a skill developed on a branch is left alone. A conflicting pull is recovered the
same way as the dotfiles pull: backup branch, then reset to upstream.

Codex owns `~/.codex/skills/.system/`; Nix leaves that directory alone. If
Copilot stops following the hub, its fallback belongs in
`modules/home/ai/copilot.nix`.

**A new skill directory needs a `rebuild`; a skill edit or deletion does not.**
The hub is a real directory of links into live directories, so edits apply at
once, but a new skill has no link until the `skillsHub` reconcile runs. A
deleted skill disappears at once because its link dangles, and the next
`rebuild` prunes the link. The reconcile also prunes
any link it did not declare, including one made by hand. Add other skill
directories through `dotfiles.skills.extraDirs` in the host profile instead,
and list only directories you trust: every skill in them becomes instructions
for all agents. A real skill directory placed in the hub is never deleted, but
`rebuild` warns about it on every run.

**A skill name in two sources is served from the first one.**
The skills repo wins, then `extraDirs` in order, and `rebuild` prints a
`shadowed by` warning for every losing copy. Delete a skill at its source, not
from inside an agent: an agent that removes only the hub link gets it back on
the next `rebuild`, and one that deletes through the link removes the source.

**Missing skills-repo skills mean the skills checkout is missing.**
A switch that bypassed `sync-skills.sh` leaves every agent without the skills
repo's skills, and the `skillsHub` activation prints a warning. Run `rebuild`
again. A missing `extraDirs` entry is skipped with its own warning.

**Rolling back past the per-skill hub leaves `~/.agents/skills.hm-bak`.**
Generations before it declared `~/.agents/skills` as one link, so home-manager
moves the real hub directory aside to `skills.hm-bak` before linking. It holds
only agents' runtime state (`.trash/`, `synced/`) and any undeclared skill dirs.
Delete it after rolling forward again.

**`rebuild` runs the logic from the tree as it was before the pull.**
The `rebuild.sh` shim builds `scripts/rebuild/` with `nix run` first, then the
command pulls the repo. A change to the rebuild logic itself therefore takes
effect on the run after the one that pulled it; `darwin-rebuild` still evaluates
the post-pull flake. A new file under `scripts/rebuild/` must be `git add`ed
before it is visible to `nix run`.

**home-manager never removes a managed symlink whose path becomes a directory.**
Link cleanup skips an old path when that relative path still exists, including
as a directory. A directory-link to per-file-link conversion can therefore
write through the stale link into the repository.

Remove the old link in an activation ordered before `linkGeneration`.
`modules/home/legacy.nix` handles the known stale `~/.codex/skills` link.

**`home/ai/AGENTS.md` is my personal agent policy.**
It installs for Claude, Codex, Copilot, OpenCode, and Antigravity. If you clone this repo, edit or delete it - you'd silently inherit my agent instructions. Keep it agent-neutral: name Claude-only slash commands (e.g. `/simplify`) as examples next to a generic step, never as the only instruction.

**The shared Claude model is set only in `home/ai/settings/claude.json`.**
Per-host exceptions go through `dotfiles.claude.model` in `hosts/<name>.nix` (the `personal` host sets `opus`), which appends `--model` to the `claude` zsh alias - never edit the shared file per host, it is a live symlink every host reads. The flag only reaches shell launches: IDE extensions and anything exec'ing the binary directly still get the settings value.
`ANTHROPIC_MODEL` is deliberately not exported by nix: the env var overrides the settings `model` key and used to make that key dead. If `/model` reports an env override, something outside this repo is setting it.

**The shell setup is deliberately minimal.**
Nixpkgs supplies autosuggestions and highlighting, while Starship supplies the
prompt. The retained aliases are `rebuild`, `personal_claude`, and the
Langfuse wrappers. Mise replaces nvm and sdkman.

**`rebuild` reports a harmless `options.json` warning** - an upstream nixpkgs bug in home-manager's man-page generation; the build succeeds. See "Every rebuild emits one `options.json` warning" below for details and the one-line workaround.

**`rebuild` auto-syncs the repo before applying.** `rebuild.sh` runs `git pull --rebase --autostash` when on `main` (skipped with a notice on any other branch) so a machine always applies the latest committed config. Autostash means uncommitted edits survive the pull. If the pull conflicts, `scripts/git-sync.sh` saves everything local (unpushed commits, uncommitted and untracked files) to a `rebuild-backup/<timestamp>` branch, then hard-resets to upstream so the rebuild applies the remote's state instead of blocking. Recover with `git log rebuild-backup/<timestamp>` and `git checkout rebuild-backup/<timestamp> -- <path>` or `git cherry-pick`. If the fetch itself fails (offline, no access) there is nothing to reset to, so the rebuild aborts.

**Neovim bootstraps on first launch** - clones plugins from GitHub; needs network once.

**An agent replacing its Nix-symlinked config file can abort `rebuild`.**
An atomic runtime write can replace a managed symlink with a regular file.
During the next rebuild, `checkLinkTargets` tries to back it up before
relinking. An existing `.hm-bak` makes that safety check abort.

`antigravitySettings` merge-reconciles agy's known writable files (`settings.json`, `hooks.json`).
`rebuild.sh` removes stale agent backups before home-manager checks targets.
Apply the merge-reconcile pattern when another tool must write a managed file.
Do not use `force = true`, because it discards runtime-owned values.

**Every rebuild emits one `options.json` warning.**
`warning: Using 'builtins.derivation' to create a derivation named 'options.json' that references the store path '/nix/store/...-source' without a proper context.`
This is harmless and the build succeeds. It is an upstream nixpkgs bug in
`nixos/lib/make-options-doc`, surfaced by home-manager's man-page generation
([nixpkgs#485682](https://github.com/NixOS/nixpkgs/issues/485682),
[home-manager#7935](https://github.com/nix-community/home-manager/issues/7935)).
Adding `manual.manpages.enable = false;` to `modules/home/default.nix` silences
it; that is intentionally not done, pending an upstream fix. Every *other*
warning is a real regression - investigate it before committing.

The `rebuild` summary shows it as one line, `⚠ 1 known warning: options.json
(upstream)`, and the full text stays in the log. Any other warning prints in full
under an "unknown warning - investigate before committing" note, so the
invariant above still bites. Before a rebuild, `scripts/check-warnings.sh` (also
run in CI) fails on the same unknown warnings, and the `host-<name>` flake checks
fail on module warnings.

**An inline `home-manager.sharedModules` module needs `_file`.**
Without it, its `home.activation` entries look defined by home-manager itself, so
the `activation` flake check skips them and a raw activation string there goes
unnoticed. `modules/darwin/homebrew/default.nix` and `modules/darwin/quicklook.nix`
set `_file = ./<this file>;` for this reason.

**`rebuild` output goes through a formatter.**
`rebuild.sh` tees the raw stream to `~/.cache/dotfiles/rebuild-<timestamp>.log`
and pipes it through `rebuild-format` (`scripts/rebuild/`), so the summary is grouped and
short. Because the stream is piped, Nix's live progress bar is gone; the
formatter draws a `⏳ <phase>  <elapsed>` status line in its place, paused during
the sync and homebrew phases so it never erases a `sudo` password prompt (a cask
upgrade still can if the cache lapses). Homebrew lists each upgrade or install as it starts
instead of a timer. `rebuild -v` prints the raw stream instead. On failure the last 40 raw lines and the log path are
printed. See [Rebuild Output](architecture.md#rebuild-output).

Any background process the inner run starts must detach its stdio
(`>/dev/null 2>&1 &`), as the `sudo` keepalive loop does. Otherwise it inherits
the pipe, the formatter never sees end of input, and `rebuild` hangs after the
switch finishes.

**`set -e` reaches into `rebuild`'s background loop and `EXIT` trap.**
A `( ... ) &` subshell inherits errexit and dies on its first failing command.
Errexit also applies inside an `EXIT` trap: any failing command there aborts
the trap and becomes the script's exit status, even when the script already
exited with another code. So best-effort commands in the keepalive loop and the
cleanup trap end in `|| true`. Otherwise a dead keepalive loop makes the trap's
`kill` fail, and a fully successful switch reports `❌ home failed (exit 1)`.

**The sudo credential cache is global, not per terminal.**
`rebuild` prompts once, up front. By default sudo caches per tty and runs each
command in a new pty, so brew's cask sudo, inside darwin-rebuild's nested
`sudo --user`, missed that cache and prompted again.
`modules/darwin/system.nix` sets `Defaults:<user> timestamp_type=global` so one
prompt covers the whole run. The tradeoff: during a rebuild and for 5 minutes
after any sudo anywhere, any process running as you can `sudo -n` with no
prompt or Touch ID dialog. That includes every terminal, AI agents in their
panes and the commands they run, editor extensions, and MCP servers. Check it
with `sudo -v && sudo sudo -u "$USER" sudo -n true && echo cached`. The first
rebuild that applies this still prompts during homebrew, because its up-front
`sudo -v` ran under the old per-tty rule.

**Homebrew variables for `brew bundle` go in `homebrew.onActivation.extraEnv`.**
`environment.variables` never reaches the bundle run: nix-darwin starts the
activation script under `env -i` and then runs `brew` through
`sudo --preserve-env=PATH`. It only covers interactive `brew`, so the hint,
analytics, and new-casks blocks kept printing on every rebuild until the same
variables were also set in `extraEnv`.

**Install herdr plugins through `modules/home/herdr.nix`, not `herdr plugin install`.**
The plugin checkouts and `plugins.json` land in the gitignored part of
`home/.config/herdr/` (`~/.config/herdr` is a symlink into this repo), so a
hand install exists on one host only. Add the plugin to the `plugins` list
instead (with its plugin `id`); every rebuild installs the pinned commit and
enables it. A failed install or a missing `/opt/homebrew/bin/herdr` does not fail
the rebuild but prints a `herdr-plugins-setup:` line on stderr, so check the
rebuild output on a host where a plugin is missing. herdr records absolute paths,
so after a move (such as the dev root move) `herdr plugin list` warns `manifest
unavailable`; the next rebuild reinstalls or relinks the affected plugins. The
rebuild also uninstalls or unlinks every plugin that is not declared, so a hand
install is removed on the next rebuild. Local plugins under
`home/herdr-plugins/` are linked (`herdr plugin link`), not installed: every
subdirectory with a `herdr-plugin.toml` is linked under its manifest `id`. A
local manifest is snapshotted into
`plugins.json` at link time, so bump its `version` after editing it (see
[architecture](architecture.md)). The `worktreeinclude` hook runs in the background, so a very large include set may still be copying
when an agent starts; `herdr plugin log list --plugin dotfiles.worktreeinclude`
shows what it copied.

**`herdr-worktree-clean` keeps branches and skips dirty worktrees.**
It removes every linked worktree of the current repo, including ones not open
in herdr, but never a branch, so `git branch -D` is still yours to run. It
skips the worktree that contains the current directory or is this shell's herdr
workspace (run it from the main checkout's workspace), and any worktree with
uncommitted or untracked changes or a detached HEAD holding commits on no branch
(`--force` removes those and loses that work). Ignored files such as `.env` are
always removed with their worktree. It exits 1 when it skipped or failed to
remove anything.

**reviewr's own auto-open skips plain workspaces and a repo's main space.**
`reviewr-autoopen` fills that gap, but only for workspaces created after it is
linked: in an older workspace without the pane, run the `reviewr: open pane`
action once. It always splits right and ignores reviewr's `toggle_placement`,
`toggle_direction`, and `auto_open` settings, so change the hook if you change
those. `herdr plugin log list --plugin dotfiles.reviewr-autoopen` shows what it
opened.

**herdr's "done" sound can play while a Claude background shell still runs.**
herdr reads Claude's state from the screen, and its rules count background
agents and MCP tasks as working but not background shells, so a turn that ends
with a shell running looks finished. A local
`~/.config/herdr/agent-detection/claude.toml` could change that, but it shadows
herdr's updated rules, and a session that leaves a dev server running would never
count as finished. When a sound looks wrong, run `herdr agent explain <pane_id>`
to see which rule matched.

**Re-running `herdr integration install` breaks the committed hooks.**
It rewrites `settings/claude.json`, `settings/copilot.json`, and `settings/codex-hooks.json` with a single-quoted
`'~/...'` path, which bash never expands (exit 127, so the hook silently never
runs). The `hook-paths` flake check fails on it. Restore `bash "$HOME/..."` and
review the diff of the vendored script under `home/ai/hooks/`. The rest of `home/.config/herdr/` is runtime state and stays
ignored. To refresh the scripts when `herdr integration status` reports them
outdated, install into a throwaway home (`HOME=$(mktemp -d) herdr integration
install <agent>`) and copy only the `.sh` file into `home/ai/hooks/<agent>/`
(agy: install `antigravity-cli`, copy into `home/ai/hooks/antigravity/`;
opencode: copy `plugins/`, `herdr-opencode/`, `herdr-tui-session.js`, and
`cli.json` into `home/ai/hooks/opencode/`).

**`home/ai/settings/opencode.json` needs a rebuild, unlike the rest of `home/`.**
nix merges it with the playwright MCP entry, whose command is a nix-store path,
and writes the result as `~/.config/opencode/opencode.json`, so it is not a live
symlink.

**Antigravity (agy) reads global config only from `~/.gemini/config/`.**
Rules (`AGENTS.md`), skills, agents, plugins, and `hooks.json` live there.
`~/.gemini/antigravity-cli/` keeps only `settings.json` and runtime state, and
agy ignores an `ANTIGRAVITY.md` there. Telemetry is an account setting
(`/config`), not a `settings.json` key. Permission rules take absolute paths
with no globs, so agy's file tools are denied `~/.ssh` and `~/.gnupg` but no
rule can cover every `.env` file. As with Claude's `Read` rules, shell commands
are not covered.

**Homebrew owns agy updates; never run `agy update`.**
The `antigravity-cli` cask installs `/opt/homebrew/bin/agy` as a command wrapper
that disables agy's self-update. `agy update` replaces that wrapper with a real
binary, and `brew bundle` then fails with "already a Command Wrapper". The
`extraActivation` in `modules/darwin/homebrew/common.nix` removes such a stray binary
(a regular file that is not a `#!` script) before the homebrew step, so a
rebuild recovers on its own.

**Each agent denies `~/.ssh`, `~/.gnupg`, and `.env` files its own way.**
Claude uses `permissions.deny`. Codex uses the `[permissions.dotfiles]` profile
that `codexConfig` appends to `config.toml`; it is an OS sandbox rule, so it
covers shell commands too, and it wins over the `sandbox_mode` key Codex writes.
opencode uses `permission.read`. Copilot has no read rule kind, so a
`PreToolUse` hook (`home/ai/hooks/copilot/deny-secret-reads.sh`) exits 2 to deny
any tool call whose path or command names one of them. That guard catches
accidents, not an agent set on reading a secret: Copilot has no sandbox, and a
denylist on shell text misses globs, quoting tricks, and indirection. Copilot
denies a tool call whose hook fails, so the hook command skips the script
while its link is missing (`settings.json` is live; the link needs a rebuild).
A Codex sandbox flag (`-s`, `--sandbox`, `--full-auto`) replaces the profile and
drops its deny rules for that session.

**Every agent runs Playwright MCP tools without asking.**
Claude allows `mcp__playwright__*`, opencode `playwright_*`, and agy
`mcp(playwright/*)`. Codex sets `default_tools_approval_mode = "approve"` on
its playwright MCP table. Copilot keeps no approvals in a settings key, so
only the `copilot` alias passes `--allow-tool=playwright`; a `copilot` started
outside zsh still asks. The allow covers `browser_run_code_unsafe`, which runs
arbitrary JavaScript in the MCP server's Node process: it is code execution as
you, outside every agent sandbox and secret-deny rule above.

**Codex has no command allowlist, unlike Claude.**
A Codex execpolicy rule with `decision = "allow"` runs the command outside the
sandbox, which would switch off the `[permissions.dotfiles]` deny rules for
it. `npm test` or `pytest` can run any code in the project. Under
workspace-write, Codex already runs sandboxed commands without asking.

**Every herdr hook runs from `/`.**
The vendored herdr scripts run `python3` from a heredoc or `-c`, which imports
modules from the working directory first. A repo with a `json.py` at its root
would run code at session start, outside any agent sandbox. So every hook
command starts with `cd / &&`. Keep that prefix when restoring a hook after
`herdr integration install`.

**Codex skips a changed hook until you trust it.**
After `~/.codex/hooks.json` or the herdr script changes, run `/hooks` once in
Codex and approve the herdr `SessionStart` hook. Codex records the trust in
`config.toml`, which the rebuild upsert leaves alone.

**herdr worktrees need their own mise trust root.**
herdr checks out worktrees under `~/.herdr/worktrees/<repo>/<name>`, outside
`~/Developer`, so mise prompts `mise trust` for each new worktree's
`.mise.toml`. `home/.config/mise/config.toml` lists `~/.herdr/worktrees` in
`trusted_config_paths` (live, no rebuild; `~` expands per user, so every host
that has mise and herdr gets it).

**Keep checkouts out of `~/Documents`, `~/Desktop`, and `~/Downloads`.**
macOS privacy protection (TCC) grants these folders per app. A process
detached from the terminal, such as the herdr server, is checked as itself
rather than as WezTerm, so it and every pane it starts get `Operation not
permitted` on any path that resolves into them. That includes the
live-symlinked configs: the mise and starship configs resolve through
`~/.dotfiles` into the checkout. A Full Disk Access grant for herdr is not a
fix, because Homebrew's ad-hoc-signed binary lands at a new path with a new
signature on every upgrade. Code lives in `~/Developer`.

**WezTerm Option+Left/Right types `;3D` instead of jumping a word.**
WezTerm encodes Option+arrow as xterm `ESC[1;3D`/`ESC[1;3C`, which zsh and
most line editors leave unbound, so the tail lands as literal text.
`home/.config/wezterm/wezterm.lua` rebinds them with `SendKey` to Alt-b/Alt-f
(live, no rebuild), the word jump every readline-style editor binds, matching
Terminal.app. Cmd+Left/Right (line start/end in IDEs) is unbound in WezTerm, so
the same file sends Ctrl-a/Ctrl-e, like iTerm2's "Natural Text Editing". Fix
these there rather than with a zsh `bindkey`, which would cover only the shell
prompt.

**VS Code's terminal shows prompt icons as boxes unless it uses a Nerd Font.**
Its default font (Menlo) lacks the starship glyphs; VS Code draws only the
powerline arrows itself. `home/vscode/settings.json` sets
`terminal.integrated.fontFamily` to Hack Nerd Font, like WezTerm. It is
live-linked to `~/Library/Application Support/Code/User/settings.json`, so
settings changed in VS Code's UI land in the repo; `keybindings.json` is linked
the same way. The first rebuild on a host that already has either file (or a
`~/Library/Application Support/biome/biome.json`) moves it to `<name>.hm-bak`;
merge anything worth keeping into the repo copy.

**VS Code extensions are nix-managed too.**
`modules/home/vscode.nix` installs the `dotfiles.vscode.extensions` list and
uninstalls everything else on each `rebuild`, so an extension installed from
the VS Code UI is gone next time. Declare it in the base list, or for one host
in `hosts/<host>.nix` (`dotfiles.vscode.extensions = [ "publisher.name" ];`).
Pylance is deliberately absent: ty is the Python language server. Installing
`ms-python.python` pulls Pylance in through its extension pack, and the same
reconcile removes it.

**VS Code extension installs need the Zscaler CA exported by the reconcile.**
`code` is node, and the hermetic activation env lacks the `NODE_EXTRA_CA_CERTS`
session variable, so behind Zscaler every marketplace call during `rebuild` fails
with "unable to get local issuer certificate". `vscode.nix` therefore exports it
itself, taking the path from `home.sessionVariables.NODE_EXTRA_CA_CERTS` (set in
`zscaler.nix`); renaming that variable silently drops the export.

**Zed extensions are declared in its own settings file.**
`home/zed/settings.json` is live-linked to `~/.config/zed/settings.json`, like
VS Code's. Its `auto_install_extensions` block is the declared list: Zed
installs a missing extension on launch, and each `rebuild` deletes any other
directory under `~/Library/Application Support/Zed/extensions/installed/` (Zed
has no uninstall CLI), so one installed from Zed's UI is gone next time unless
it is added there. Dev extensions (symlinks) are left alone. An unreadable file
or an empty list skips the prune. The agent panel's agents (`agent_servers`)
come from the ACP registry; Zed downloads and updates them itself, and each
uses that agent's own login and config.

**Never add a Zed SSH connection or MCP token from Zed's UI.**
Like VS Code's SAS profile (below), it lands in the published repo copy:
Remote Projects writes `ssh_connections` (hosts, users, paths), and an MCP
server dialog writes its `env` or `Authorization` header into
`context_servers`. Put them in a project's `.zed/settings.json`, or reference
an environment variable instead of the token. "Always allow" choices for Zed's
own agent are saved here too, and apply on every host after a commit.

**Global git settings come back on every rebuild.**
`modules/home/git.nix` sets `rerere.enabled`, and `zscaler.nix` sets
`http.sslcainfo` on Zscaler hosts, in `~/.gitconfig` with `git config --global`
on each rebuild. Turning one off by hand lasts only until the next rebuild, so
change it in its module instead. The rest of `~/.gitconfig`, such as your
identity and `includeIf` rules, stays yours.

**Never add a SAS connection profile from the user-level command.**
Like any UI change (above), it lands in the published repo copy, here with the
SAS server's host and user. Put `SAS.connectionProfiles` in the SAS project's
`.vscode/settings.json` instead. SSH key auth needs `SSH_AUTH_SOCK` and the
key loaded with `ssh-add`.

**Biome formats JS/TS in every repo, not only Biome ones.**
It is the global default formatter. A repo without its own Biome config uses
the fallback `home/biome/biome.json`, linked to
`~/Library/Application Support/biome/`; Biome's built-in default would indent
with tabs. The fallback always indents with spaces (it overrides a root
`.editorconfig`'s `indent_style`) and takes indent size, line endings, and the
final newline from that `.editorconfig`. A Prettier repo sets
`"editor.defaultFormatter": "esbenp.prettier-vscode"` in its
`.vscode/settings.json`, and in Zed a `formatter` override in its
`.zed/settings.json`. ESLint repos show Biome's diagnostics next to ESLint's.

**Dev root move: `~/Documents/development` to `~/Developer`.**
On each host, quit agents and IDEs, then:

```sh
herdr server stop
mv ~/Documents/development ~/Developer
~/Developer/github/dotfiles/rebuild.sh <profile>
```

Run the first rebuild by full path: the `rebuild` alias resolves through
`~/.dotfiles`, which dangles until `rebuild.sh` re-points it (and
`sync-skills.sh` re-points `~/.dotfiles-skills`). The `devRootMigration`
activation in `modules/home/legacy.nix` then rewrites the path-keyed state:
`~/.gitconfig` `includeIf` conditions, Claude Code projects, prompt history and
per-project memory folders, Codex `config.toml` tables, git worktree links, and
direnv approvals (only those that still match the `.envrc` content). Each step
shows as a `devroot` row in the rebuild summary; a `⚠ devroot` row means the
move is pending or both roots exist. Not migrated: herdr workspaces (the
running server overwrites `session.json`; recreate them) and IDE recent
projects (reopen from the new path). Once every host has moved, delete
`devRootMigration` and drop `~/Documents/development` from the mise
`trusted_config_paths`.

**The repo devShell must stay `mkShellNoCC`.**
The default `mkShell` stdenv exports `DEVELOPER_DIR` and `SDKROOT` at a nix
apple-sdk and puts xcbuild's `xcrun` first on `PATH`. direnv carries that into
everything started in this directory (herdr panes, agents), where `/usr/bin/git`,
an `xcrun` shim, then fails with `error: tool 'git' not found`. After changing
the devShell, run `direnv reload` and open a new pane; existing processes keep
the old environment.

**Colima's disk is sparse and grows until trimmed; ClickHouse system logs were the bulk.**
`~/.colima/_lima/_disks/colima/datadisk` only grows on the Mac; freed space inside
the VM returns to macOS after `fstrim` (the guest has a weekly `fstrim.timer`).
ClickHouse keeps its own telemetry tables (`system.trace_log`, `text_log`, ...)
forever by default; they reached ~17G against ~175M of real Langfuse data, so
`clickhouse-logs.xml` removes them. Log sections the image does not know are
ignored, so re-check with `SELECT name FROM system.tables WHERE name LIKE '%_log'`
after an image upgrade. The override only stops new writes. Its bind-mount source is the repo
checkout via `~/.dotfiles`, never a `~/.config` link: those resolve into `/nix/store`,
which the colima VM cannot see, and dockerd fails with `mkdir ...: file exists`.
One-time cleanup: drop existing tables by hand (`DROP TABLE system.trace_log SYNC`),
truncate the old files in the `langfuse_clickhouse_logs` volume, then
`docker builder prune -a` and `colima ssh -- sudo fstrim -av`. `docker image prune -a`
also frees space but forces re-pulls through the Zscaler proxy. Shrinking the disk
itself needs `colima delete --data`, which wipes the gitea and langfuse volumes.
`colima.nix` runs two launchd agents (logs in `~/Library/Logs/colima.prune*.log`).
Weekly (Sunday 03:00) it prunes build cache, dangling images and stopped
containers older than 7 days, then fstrims. Monthly (1st, 04:00) it also runs
`image prune -a` for images unused for 30 days, which are re-pulled through the
Zscaler proxy when needed. Volumes are never touched.

**`rebuild` deletes `node_modules`, `.venv` and `venv` of idle projects in `~/Developer`.**
`cache-purge --auto` runs on every rebuild. A dependency dir
goes when nothing in its project (the enclosing git repo, else the folder holding it; `.git` included) changed for
14 days and a manifest sits beside it (`package.json`; `pyproject.toml`,
`requirements*.txt`, `setup.py`, `Pipfile` or `uv.lock`). Without a manifest the dir
is kept. Reinstall as the project says (`npm install`, `uv sync`,
`pip install -r requirements.txt`). A dir with a fresh install, or any recent edit
in its project, stays. The npm, pip3, yarn, bun, go build and go module caches are wiped
only once nothing in them changed for 14 days (npm never updates file times on a read, so "changed" means nothing was downloaded; the Go module cache is judged by the Go build cache instead, which every `go build` touches); uv and pnpm prune every rebuild. Preview
with `cache-purge` (dry run, lists every dir), skip one rebuild with
`CACHE_PURGE=off rebuild`.

**uv's cache prune fails while any `uv run` is alive.**
uv holds its cache lock for the whole life of a `uv run`, and a dev server started with it can run for weeks. `cache-purge` then waits 5 seconds, gives up and reports `GC failed: uv (cache locked)`; it never uses `--force`, which prunes a cache in use. Stop the process (find it with `lsof ~/.cache/uv/.lock`) and the next rebuild prunes.

**`rebuild` also deletes old JetBrains settings and logs, Xcode build and device data, and the Camera Raw cache.**
No tool garbage-collects these. `cache-purge` deletes each one only once nothing in it has changed for 14 days, and only under these rules:

- **JetBrains settings:** a version folder in `~/Library/Application Support/JetBrains` goes only when a newer version of the same product sits beside it and no installed IDE uses it (each app's `product-info.json` names its folder; Spotlight finds the apps, with `/Applications`, `~/Applications` and Toolbox apps checked as a fallback). A folder that holds scratch files or database consoles is kept, but its `plugins` folder (reinstallable, and most of its size) still goes once that is idle. Settings you declined to import into the newer version go with it, so keep the old IDE installed while you still need them.
- **JetBrains logs:** each version folder in `~/Library/Logs/JetBrains`.
- **Xcode DerivedData:** each project folder; the next build recreates it.
- **Xcode DeviceSupport:** the iOS, watchOS, tvOS and visionOS `DeviceSupport` folders hold one folder per device model and OS build, written once at the first connect and never touched again, so age alone cannot tell which one is in use. The newest OS build per model is always kept; older builds go. Xcode copies them again only from a device still on that build, so a second device of the same model kept on an older iOS gets its symbols re-copied on each connect after a purge.
- **Adobe Camera Raw:** the cache goes only as a whole folder, because its chunks share an index, and never while Lightroom, Photoshop, Bridge, After Effects or DNG Converter is running.

While you use Lightroom, the Camera Raw cache never goes 14 days unchanged, so cap it instead in Lightroom Classic > Settings > Performance > Camera Raw Cache Settings. Its prefs file is binary, so nix cannot set the cap.

Simulators are never deleted automatically: Xcode reports a simulator as unavailable also when the selected Xcode lacks its runtime (a beta installed beside stable), and deleting it takes its app data. When you know a runtime is really gone, run `xcrun simctl delete unavailable` by hand.
