# All AI-agent configuration, one self-contained unit per agent: its symlinks,
# MCP registration, plugins, env vars, and reconcile sweeps live together, even
# where that duplicates a definition across agents. Shared *sources* stay
# deduplicated in home/ai/ (AGENTS.md, settings/) and in the skills repo; only
# their per-agent declarations repeat. Hosts import this directory; all hosts
# get all agents.
#
# The invariant every agent's reconcile enforces: nix owns all agent plugins,
# extensions, and MCP servers. Anything installed out-of-band is removed on the
# next rebuild; to keep something, declare it here.
#
# Skills hub - the ONE agent-agnostic declaration in this directory:
#   ~/.agents/skills is a real directory of per-skill links (./skills-hub.nix)
#   into live (out-of-store) directories: the skills repo first, then each host's
#   dotfiles.skills.extraDirs. The skills repo lives beside this one;
#   sync-skills.sh clones or pulls it before every switch and owns the
#   ~/.dotfiles-skills link, the same way rebuild.sh owns ~/.dotfiles. Not a
#   flake input: skill edits stay live, and the sync reuses this machine's git
#   auth. Codex, Copilot and OpenCode discover ~/.agents/skills natively and
#   therefore declare no skills link of their own: a second link would surface
#   every skill twice (Codex documents that same-named skills are not merged).
#   Claude and Antigravity do not read ~/.agents, so each links its own skills
#   dir at the hub - never at a source directly, so the hub stays the single
#   place to look.
#
# playwrightMcp (duplicated per agent, on purpose - change every copy):
#   command is an absolute nix-store npx, not bare "npx". node comes only from
#   mise's interactive-shell hook, which agents' MCP child processes don't
#   inherit, so a PATH-based lookup fails there (codex: "No such file or
#   directory" exec'ing "npx"). ${pkgs.nodejs}/bin/npx resolves everywhere,
#   including work-atdj (no mise), without putting node on the interactive
#   PATH: pkgs.nodejs is referenced only here, never added to home.packages.
#   The package is pinned to an exact version: it runs with browser and file
#   access, and `@latest` would change what runs on each rebuild, outside
#   flake.lock. Bump every copy together.
#
# Agent CLIs are called by absolute /opt/homebrew/bin path, never `command -v`:
# home-manager's activation PATH is hermetic (nix-store bash/coreutils/grep/
# sed/jq only) and a PATH lookup silently no-ops.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  mkReconcile = import ../lib/reconcile.nix { inherit pkgs lib; };
in

{
  imports = [
    ./claude
    ./codex
    ./antigravity.nix
    ./copilot.nix
    ./opencode.nix
  ];

  options.dotfiles.skills.extraDirs = lib.mkOption {
    # Not in the store: a store path is read-only, so skill edits would not be live.
    type = lib.types.listOf (
      lib.types.pathWith {
        absolute = true;
        inStore = false;
      }
    );
    default = [ ];
    example = [ "/Users/me/work-skills" ];
    description = "Extra directories whose <name>/SKILL.md subdirectories are linked into ~/.agents/skills after the skills repo's; on a name clash the earlier source wins. Every skill there becomes instructions for all agents, so list only directories you trust.";
  };

  config.home.activation.skillsHub = mkReconcile (
    import ./skills-hub.nix { inherit lib; } config.dotfiles.skills.extraDirs
  );
}
