# v007 Spec - Extra Skill Dirs

## Shared understanding

`~/.agents/skills` is one home-manager directory symlink into the skills repo checkout, so no other directory can add user-level skills. A host can have its own dir of skills that must reach every agent at user level without moving into the skills repo.

- A host declares extra dirs with `dotfiles.skills.extraDirs = [ "/abs/path" ]`, the same pattern as `dotfiles.claude.model`.
- `~/.agents/skills` becomes a real directory. A `mkReconcile` activation links each `<source>/<name>/` that holds a `SKILL.md`, taking the skills repo first and then `extraDirs` in order. Skill edits stay live. A new skill dir needs a `rebuild`.
- Removal: a skill deleted at its source leaves a dangling link, which agents skip. The next rebuild prunes every top-level symlink that is not in the computed set. Real dirs (`.trash/`, `synced/`, `.system/`) are never touched.
- Collisions: the first source wins. Every shadowed copy prints a warning, and activation never fails.

## Assumptions

- Each extra dir is laid out like the repo's `skills/`: its immediate subdirs are skills. (unconfirmed - default)
- A missing extra dir prints a warning and is skipped. (default)
- Paths are absolute strings. A host that needs `$HOME` can write its `home` as a `{ config, ... }:` module. (default)
- The user adds the actual `extraDirs` entry on the other host; this change sets no host value.

## Definition of done

- With `extraDirs = []`, the hub holds exactly the skills repo's skills.
- With `extraDirs` set, its skills appear beside them in every agent, and a name clash keeps the repo copy and warns.
- A skill removed at its source disappears immediately, and its link is pruned on the next rebuild. Undeclared symlinks are pruned. Real dirs survive.
- The old symlink hub migrates on the first switch with no manual step.
- All static checks pass, and the docs and invariants describe the new layout.
