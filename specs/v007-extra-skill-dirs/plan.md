# v007 Plan

- [x] Record the spec and plan pair → verify: both files exist and `refs/grill-me/v7` is reserved
- [x] Split `modules/home/ai/default.nix` into `options`/`config` and add `options.dotfiles.skills.extraDirs` (`listOf (pathWith { absolute = true; inStore = false; })`, default `[]`) → verify: `nix flake check --impure --no-build` passes
- [x] Replace `home.file.".agents/skills"` and `skillsHubCheck` with one `skillsHub` mkReconcile (after `linkGeneration`): remove an old hub symlink, `mkdir -p`, link first-wins from the repo then `extraDirs`, warn on shadowed names and missing sources, skip a real dir of the same name, prune undeclared top-level symlinks → verify: `nix build --impure --no-link .#checks.aarch64-darwin.activation` passes
- [x] Leave `~/.claude/skills` and `~/.gemini/config/skills` as dir links to the hub; fix their comments only if they mislead → verify: the comments read correctly
- [x] Fixture test → verify: the hub holds `a b c` (b from the repo) with a shadow warning, `notaskill` and a stray link are gone, `.trash/` is kept, `c` is pruned after deletion, a real dir is left alone, and a missing checkout or extra dir warns and exits 0
  - Revised after /simplify (altitude review): the one-off run became a lasting `skills-hub` flake check. The script moved into `modules/home/ai/skills-hub.nix` so the module and the check run the same text, and a mutation (prune disabled) makes the check fail.
- [x] Prefix the hub's messages with `skills-hub: `, add a `format.sh` case, and update the rebuild fixtures → verify: `rebuild-format` shows them as `⚠ skills` rows, not unknown warnings
- [x] Update `AGENTS.md` (table row and hub invariant), `README.md`, `docs/architecture.md`, and `docs/gotchas.md` → verify: grep finds no wording that claims a single dir link
- [x] Review fixes: `skills-hub:` prefix, `pathWith` type, docs dedup (simplify); undeclared real skill dirs warned, dot links pruned, formatter strips control characters, trust note (security); case-insensitive names, a file at the hub path warns, trailing slash dropped, rollback gotcha, absolute fixture paths plus unchanged/wrong/case-variant link cases (bugs) → verify: `skills-hub` check passes, and fails with the prune or the inode guard removed
- [x] Run `nix fmt`, `nix flake check --impure --no-build`, the activation build, and `scripts/check-warnings.sh`, then the review passes (simplify, cohesion, bugs, security) → verify: all green, findings fixed or listed
- [ ] Show the diff for approval and hand over the post-rebuild checklist (I never rebuild) → verify: the user approves

## Files touched

- `modules/home/ai/default.nix`: the new option and the `skillsHub` activation
- `modules/home/ai/skills-hub.nix`: the hub script (new)
- `flake.nix`: the `skills-hub` check
- `scripts/rebuild/format.sh`, `scripts/fixtures/rebuild-{edge,sample}.{log,expected}`: the `skills-hub:` summary rows
- `sync-skills.sh`, `bootstrap.sh`: comments only
- `modules/home/ai/claude/default.nix`, `modules/home/ai/antigravity.nix`: comments only, if needed
- `AGENTS.md`, `README.md`, `docs/architecture.md`, `docs/gotchas.md`
- `specs/v007-extra-skill-dirs/spec.md` and `plan.md`
