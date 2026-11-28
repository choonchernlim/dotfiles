# The ~/.agents/skills hub script: a plain function (not a module) from the
# extra skill dirs to mkReconcile's arguments, so ./default.nix activates it
# and flake.nix's `skills-hub` check runs the same text against a fixture.
# Layout and policy: docs/architecture.md#how-symlinks-work.
#
# Non-obvious whys:
#   - a skill is a subdirectory holding SKILL.md, so a source's .git/ or docs
#     never become skills;
#   - real directories are never touched: they are agents' runtime state
#     (.trash/, synced/, .system/) or something a human put there;
#   - an unchanged link is left alone, so a rebuild with nothing new rewrites
#     nothing under running agents;
#   - names are compared case-insensitively, as APFS resolves them, so `Foo`
#     in one source and `foo` in another count as one name;
#   - warn, never fail: a missing source must not abort a system activation,
#     and cloning the repo here is impossible (no ssh on the activation PATH);
#   - the -L guard removes a whole-dir hub link (the previous generation's, or
#     one an installer wrote) so mkdir never writes through it into a checkout
#     or the store. After linkGeneration, which normally removes it first.
{ lib }:

extraDirs: {
  name = "skills-hub";
  after = [ "linkGeneration" ];
  text = ''
    hub="$HOME/.agents/skills"
    [ -L "$hub" ] && rm -f "$hub"
    if [ -e "$hub" ] && [ ! -d "$hub" ]; then
      echo "skills-hub: warning: $hub is a file, not a directory - no skills linked; remove it and run 'rebuild' again" >&2
      exit 0
    fi
    mkdir -p "$hub"

    # First source to provide a name keeps it. The repo resolves through
    # ~/.dotfiles-skills, so sync-skills.sh re-pointing that link needs no rebuild.
    repo="$HOME/.dotfiles-skills/skills"
    [ -d "$repo" ] ||
      echo "skills-hub: warning: the skills checkout is missing - run 'rebuild' again (or ~/.dotfiles/sync-skills.sh) to clone it" >&2
    sources=("$repo" ${lib.escapeShellArgs extraDirs})
    # want: lowercased name -> target; named: lowercased name -> the link's name.
    declare -A want=() named=()
    for src in "''${sources[@]}"; do
      src="''${src%/}"
      if [ ! -d "$src" ]; then
        [ "$src" = "$repo" ] || echo "skills-hub: warning: skills dir $src does not exist, skipped" >&2
        continue
      fi
      for skill in "$src"/*/SKILL.md; do
        [ -f "$skill" ] || continue
        dir="''${skill%/SKILL.md}"
        name="''${dir##*/}"
        key="''${name,,}"
        link="$hub/$name"
        if [ -n "''${want[$key]:-}" ]; then
          echo "skills-hub: warning: skill $name in $src is shadowed by ''${want[$key]}" >&2
          continue
        fi
        want[$key]="$dir"
        named[$key]="$name"
        if [ -e "$link" ] && [ ! -L "$link" ]; then
          echo "skills-hub: warning: $link exists and is not a link, skill $name not linked" >&2
        elif [ "$(readlink "$link" || true)" != "$dir" ]; then
          ln -sfn "$dir" "$link"
        fi
      done
    done

    # Prune every link not declared above, dot-named ones included: a skill
    # deleted at its source, a dropped extra dir, or a hand-made link. This repo
    # owns the hub. An undeclared real skill dir is never deleted, but every
    # agent loads it, so it is reported on each run.
    for link in "$hub"/* "$hub"/.[!.]*; do
      name="''${link##*/}"
      keep="''${named[''${name,,}]:-}"
      if [ -n "$keep" ]; then
        [ "$keep" = "$name" ] && continue
        # Same name in another case: on a case-insensitive volume it is the
        # declared link itself (same inode, not followed), so keep it.
        [ "$(stat -c %i "$link")" = "$(stat -c %i "$hub/$keep" 2>/dev/null || true)" ] && continue
      fi
      if [ -L "$link" ]; then
        rm -f "$link"
      elif [ -f "$link/SKILL.md" ]; then
        echo "skills-hub: warning: $link is an undeclared skill dir - delete it, or move it into a declared source" >&2
      fi
    done
  '';
}
