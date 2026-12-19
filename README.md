<!--
Purpose: Entry point for the managed Mac setup, its profiles, commands, and guides.
Type: readme-project
-->

# Dotfiles

Personal Mac configuration managed with nix-darwin and home-manager.

## Table of Contents

- [Introduction](#introduction)
- [Profiles](#profiles)
- [Getting Started](#getting-started)
- [Resources](#resources)

## Introduction

This repository is the source of truth for three Apple Silicon Mac profiles.
It installs tools, reconciles mutable configuration, and links editable files.

| Area | Managed Behavior |
| --- | --- |
| macOS | Settings, Touch ID for sudo (one prompt per rebuild), fonts, and QuickLook plugins |
| Shell | zsh, Starship, completions, and syntax assistance |
| Toolchains | mise with Java, Node.js, and Terraform |
| Cloud | gcloud configuration and components |
| Developer tools | Neovim, WezTerm, VS Code and Zed settings and extensions, Biome, nixd, ripgrep, fd, fzf, jq, lazygit, Git tooling, and global Git settings (rerere) |
| AI agents | Shared policy, skills, plugins, MCP servers, a high-effort `reviewer` subagent, and tracing |
| Containers | Colima with Homebrew-managed Docker, Buildx, and Compose plugins |
| Local services | Gitea and Langfuse through Docker Compose |
| Credentials | Keychain registry storage and the GCP Artifact Registry helper |
| Corporate network | Host and Colima trust for the Zscaler certificate |
| Maintenance | Formatting, pre-commit checks, and automatic cache cleanup |

## Profiles

Every profile shares a common base: macOS defaults, Homebrew, zsh, git settings, gcloud, AI agents, colima, docker, VS Code, QuickLook, cache-purge (stale tool and app caches, superseded IDE settings and Xcode device symbols, and the dependencies of idle projects in `~/Developer`). Each adds a bit more on top:

| Profile     | Adds beyond the common base               |
|-------------|-------------------------------------------|
| `work`      | mise, Zed, herdr plugins (reviewr in every repo workspace, `.worktreeinclude` copy for new worktrees), `herdr-worktree-clean`, gitea, Langfuse, Zscaler cert trust |
| `personal`  | mise, Zed, herdr plugins and `herdr-worktree-clean` (same as `work`), Langfuse, Claude on Opus via `dotfiles.claude.model` (shared default: opusplan) |
| `work-atdj` | gitea, Zscaler cert trust (no mise)       |

See [docs/architecture.md](docs/architecture.md) for the full per-host module breakdown.

## Getting Started

### Prerequisites

- Apple Silicon Mac (Intel: set `system = "x86_64-darwin"` in `hosts/<profile>.nix`)
- Nothing else - `bootstrap.sh` installs Nix

### Installation

```sh
mkdir -p ~/Developer/github && cd ~/Developer/github
git clone https://github.com/choonchernlim/dotfiles.git
cd dotfiles
./bootstrap.sh work       # or: ./bootstrap.sh personal / ./bootstrap.sh work-atdj
```

Keep the checkout out of `~/Documents`, `~/Desktop`, and `~/Downloads`. macOS
privacy protection blocks detached processes such as the herdr server from
those folders. See [Gotchas](docs/gotchas.md).

`bootstrap.sh` does five things in order:
1. Installs Determinate Nix (skips if already installed)
2. Symlinks this repo to `~/.dotfiles` (required before the first build)
3. Clones the [skills repo](https://github.com/choonchernlim/skills) beside this one and symlinks it to `~/.dotfiles-skills`
4. Runs the first `darwin-rebuild switch` using the nix-darwin revision pinned in `flake.lock`
5. Installs the git pre-commit hooks via direnv (`.envrc` runs `use flake . --impure`)

The switch records the profile in `/etc/dotfiles-profile`. Use `rebuild` for
later changes. In a new terminal, direnv requests one `direnv allow` after
the first `cd` into the repository. This protects the hook's Nix store
closure from garbage collection.

On a fresh host, create the local service containers once. Gitea is on `work`
and `work-atdj`; Langfuse is on `work` and `personal`:

```sh
gitea-up      # work, work-atdj
langfuse-up   # work, personal
```

### Verification

```sh
nix flake check --impure --no-build   # evaluates every profile, not just this machine's
nix build --impure .#checks.aarch64-darwin.activation # shellchecks every activation script
scripts/check-warnings.sh             # no new evaluation warnings
nix build --impure .#darwinConfigurations.work.system --dry-run
```

CI (`.github/workflows/check.yml`) runs the checks from `AGENTS.md` "Commands" on every push to `main` and every pull request.

### Daily Use

```sh
rebuild         # apply changes to this machine's recorded profile (alias for ./rebuild.sh)
rebuild work    # same, and errors out if this machine is recorded as a different profile
rebuild -v      # print the raw stream instead of the grouped summary
nix fmt         # format all .nix files (also fires automatically on Claude and Codex edits)
```

Only run `rebuild` when changing a package list, system default, or `.nix` config. Editing files under `home/` takes effect immediately - they're live-symlinked into place.

`rebuild` prints a short grouped summary. The complete raw output of every run is kept in `~/.cache/dotfiles/` (newest 10), and a failure prints its last lines and the log path. See [Rebuild Output](docs/architecture.md#rebuild-output).

Agent skills live in the separate [skills repo](https://github.com/choonchernlim/skills). `rebuild` clones it beside this checkout, or pulls its latest commit, and links each of its skills live into `~/.agents/skills`. Edit and commit skills there.

To add skills from another directory on one host, list it in that host's profile. Each subdirectory with a `SKILL.md` is linked next to the skills repo's skills after the next `rebuild`:

```nix
# hosts/<host>.nix: `home` as a function module, so the path follows the user's home
home =
  { config, ... }:
  {
    imports = [ ... ];
    dotfiles.skills.extraDirs = [ "${config.home.homeDirectory}/Developer/skills-atdj" ];
  };
```

`hosts/work-atdj.nix` is a working example.

The [rebuild safety rules](docs/gotchas.md) cover profile checks, repository
synchronization (a conflicting pull is saved to a `rebuild-backup/*` branch and
reset to upstream), and stale agent backups.

## Resources

| Resource | What It Answers |
| --- | --- |
| [Architecture](docs/architecture.md) | How profiles, modules, links, Docker plugins, and checks fit together |
| [Gotchas](docs/gotchas.md) | Which runtime-written files and lifecycle behaviors need care |
| [Implementation guardrails](docs/implementation_guardrails.md) | How to audit, implement, verify, and hand off a change |
