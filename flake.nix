{
  description = "dotfiles";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";

    git-hooks.url = "github:cachix/git-hooks.nix";
    git-hooks.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nix-darwin,
      nix-homebrew,
      home-manager,
      nixpkgs,
      treefmt-nix,
      git-hooks,
      ...
    }:
    let
      inherit (nixpkgs) lib;

      # Derive the login from the environment (impure) so no username is committed.
      # Under `sudo darwin-rebuild`, USER is "root" but sudo exports SUDO_USER as
      # the real invoker; fall back to USER for non-sudo use (e.g. nix flake check).
      user =
        let
          s = builtins.getEnv "SUDO_USER";
        in
        if s != "" then s else builtins.getEnv "USER";

      # Architecture of every machine this repo targets (per-host override in hosts/*.nix).
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
      treefmtEval = treefmt-nix.lib.evalModule pkgs ./treefmt.nix;
      rebuildPkgs = import ./scripts/rebuild { inherit pkgs; };

      # One profile per hosts/<name>.nix - the same discovery rebuild.sh does.
      hostNames = map (lib.removeSuffix ".nix") (
        builtins.attrNames (
          lib.filterAttrs (n: t: t == "regular" && lib.hasSuffix ".nix" n) (builtins.readDir ./hosts)
        )
      );

      mkHost =
        name:
        let
          host = import ./hosts/${name}.nix;
        in
        assert lib.assertMsg (user != "")
          "Could not determine username from $SUDO_USER or $USER - run via rebuild.sh, or set USER, and use --impure.";
        nix-darwin.lib.darwinSystem {
          specialArgs = {
            inherit user;
            profile = name;
          };
          modules = [
            { nixpkgs.hostPlatform = host.system; }
            ./modules/darwin
            host.darwin # homebrew bundles + darwin feature modules this host gets
            nix-homebrew.darwinModules.nix-homebrew
            home-manager.darwinModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "hm-bak";
                extraSpecialArgs = {
                  inherit user;
                  profile = name;
                };
                # Core home config + the home feature modules this host gets.
                users.${user}.imports = [
                  ./modules/home
                  (host.home or { })
                ];
              };
            }
          ];
        };

      # The home.activation entries a profile defines from this repo, joined. home-manager's
      # own are defined in another store path; an inline attrset (hosts/*.nix `home`) has no
      # file, so it counts as the repo's. Each must be the `run <store path>/bin/<name>` line
      # mkReconcile emits, so the result's string context is exactly those scripts.
      reconcileScripts =
        name: cfg:
        let
          inherit (cfg.config.home-manager.users.${user}.home) activation;
          hmOptions = cfg.options.home-manager.users.valueMeta.attrs.${user}.configuration.options;
          fromRepo = d: lib.hasPrefix "${self}/" d.file || !lib.hasPrefix builtins.storeDir d.file;
          # `activation ? n` drops an entry whose definition is an mkIf that came out false.
          names = lib.filter (n: activation ? ${n}) (
            lib.unique (
              lib.concatMap (d: lib.attrNames d.value) (
                lib.filter fromRepo hmOptions.home.activation.definitionsWithLocations
              )
            )
          );
          raw = lib.filter (
            n:
            builtins.match "[[:space:]]*run /nix/store/[^/]+/bin/[^[:space:]]+[[:space:]]*" activation.${n}.data
            == null
          ) names;
        in
        assert lib.assertMsg (
          raw == [ ]
        ) "host ${name}: home.activation entries not built with mkReconcile: ${toString raw}";
        lib.concatMapStrings (n: activation.${n}.data) names;
    in
    {
      darwinConfigurations = lib.genAttrs hostNames mkHost;

      # bootstrap.sh runs the first switch through this so it uses the darwin-rebuild
      # pinned in flake.lock, not whatever the release branch points at that day.
      packages.${system} = {
        darwin-rebuild = nix-darwin.packages.${system}.darwin-rebuild;
        # `rebuild` and its formatter; the root rebuild.sh shim runs `nix run .#rebuild`.
        inherit (rebuildPkgs) rebuild rebuild-format;
      };

      # nix fmt - formats all .nix files via nixfmt
      formatter.${system} = treefmtEval.config.build.wrapper;

      checks.${system} = {
        # nix build .#checks.aarch64-darwin.formatting - fails if any file is not formatted
        formatting = treefmtEval.config.build.check self;
        # nix build .#checks.aarch64-darwin.pre-commit - builds the git hook derivation;
        # `nix develop` installs it into .git/hooks/pre-commit with hermetic Nix store paths.
        pre-commit = git-hooks.lib.${system}.run {
          src = ./.;
          hooks = {
            treefmt = {
              enable = true;
              packageOverrides.treefmt = treefmtEval.config.build.wrapper;
            };
            # Fails when a backticked path in AGENTS.md no longer exists. It shells out to
            # `git check-ignore`, so it needs a working tree and cannot be a runCommand check.
            agents-md-paths = {
              enable = true;
              name = "agents-md-paths";
              entry = "${pkgs.python3}/bin/python3 scripts/test_agents_md.py";
              files = "^AGENTS\\.md$";
              pass_filenames = false;
            };
            statix.enable = true; # check-only anti-pattern lint (no auto-rewrite)
            deadnix.enable = true; # check-only dead-code lint (no --edit)
            shellcheck = {
              enable = true; # rebuild.sh, bootstrap.sh, sync-skills.sh, scripts/*.sh
              # None is a standalone script: cache-purge.sh and scripts/rebuild/*.sh are
              # shebang-less fragments that writeShellApplication wraps and already
              # shellchecks at build time (modules/home/cachepurge, scripts/rebuild);
              # .envrc is direnv's dialect (`use flake`).
              excludes = [
                "cache-purge\\.sh$"
                "^scripts/rebuild/.*\\.sh$"
                "^\\.envrc$"
              ];
            };
          };
        };
        # nix build .#checks.aarch64-darwin.rebuild-format - replays captured `rebuild`
        # streams through the packaged rebuild-format (scripts/rebuild) and diffs against
        # the golden files. `rebuild` itself must never be run by an agent, so this is
        # what proves the formatter.
        rebuild-format = pkgs.runCommand "rebuild-format-golden" { } ''
          export HOME=/Users/tester REBUILD_FORMAT_TIMES=0
          for n in sample edge; do
            ${lib.getExe rebuildPkgs.rebuild-format} < ${./scripts/fixtures}/rebuild-$n.log > $n.out
            diff -u ${./scripts/fixtures}/rebuild-$n.expected $n.out || {
              echo "rebuild-$n: output drifted from the golden file. If intended, regenerate:" >&2
              echo "  HOME=/Users/tester REBUILD_FORMAT_TIMES=0 nix run .#rebuild-format < scripts/fixtures/rebuild-$n.log > scripts/fixtures/rebuild-$n.expected" >&2
              exit 1
            }
          done
          touch $out
        '';
        # nix build .#checks.aarch64-darwin.skills-hub - runs the ~/.agents/skills hub
        # script (modules/home/ai/skills-hub.nix) against a fixture HOME, since it
        # deletes links by policy. @FIXTURE@ becomes the build dir at run time, since
        # the extra dirs are baked into the script as absolute paths.
        skills-hub =
          let
            hub = import ./modules/home/ai/skills-hub.nix { inherit lib; } [
              "@FIXTURE@/extra/"
              "@FIXTURE@/missing"
            ];
            script = pkgs.writeShellApplication { inherit (hub) name text; };
          in
          pkgs.runCommand "skills-hub-check" { } ''
            set -euo pipefail
            export HOME=$PWD/home
            repo=$HOME/.dotfiles-skills/skills hub=$HOME/.agents/skills
            fail() { echo "skills-hub: $*" >&2; exit 1; }
            expect() {
              got="$(ls -A "$hub" | tr '\n' ' ')"
              [ "$got" = "$1 " ] || fail "hub holds '$got', expected '$1 '"
            }
            # A link must name the right target and resolve.
            points() {
              [ "$(readlink "$hub/$1")" = "$2" ] || fail "$1 -> $(readlink "$hub/$1"), expected $2"
              [ -e "$hub/$1" ] || fail "$1 does not resolve"
            }
            sed "s|@FIXTURE@|$PWD|g" ${lib.getExe script} > hub.sh
            chmod +x hub.sh

            mkdir -p "$repo"/{a,b} extra/{A,b,c,notaskill} oldhub "$HOME/.agents"
            touch "$repo"/{a,b}/SKILL.md extra/{A,b,c}/SKILL.md
            ln -s "$PWD/oldhub" "$hub"

            # Migration from a whole-dir link; first source wins, names compared
            # case-insensitively; SKILL.md gates; a trailing slash is dropped.
            ./hub.sh 2> err
            [ -d "$hub" ] && [ ! -L "$hub" ] || fail "hub is not a real directory"
            [ -z "$(ls -A oldhub)" ] || fail "wrote through the old hub link"
            expect "a b c"
            points a "$repo/a"; points b "$repo/b"; points c "$PWD/extra/c"
            grep -q "skills-hub: warning: skill b in $PWD/extra is shadowed by $repo/b" err || fail "no shadow warning"
            grep -q "skills-hub: warning: skill A in $PWD/extra is shadowed by $repo/a" err || fail "no case-clash warning"
            grep -q "skills-hub: warning: skills dir $PWD/missing does not exist" err || fail "no missing-dir warning"

            # An unchanged link is not rewritten; a wrong one is repointed.
            before="$(ls -id "$hub/a")"
            ln -sfn /wrong "$hub/b"
            ./hub.sh 2> err
            [ "$(ls -id "$hub/a")" = "$before" ] || fail "unchanged link a was rewritten"
            points b "$repo/b"

            # Prune undeclared (dot-named too) and deleted-skill links; keep real
            # dirs, but report one that holds a SKILL.md.
            ln -s /nonexistent "$hub/stray"
            ln -s /nonexistent "$hub/.stray"
            mkdir "$hub/.trash" "$hub/planted"
            touch "$hub/planted/SKILL.md"
            rm -rf extra/c
            ./hub.sh 2> err
            expect ".trash a b planted"
            grep -q "skills-hub: warning: $hub/planted is an undeclared skill dir" err || fail "no undeclared-dir warning"
            rm -r "$hub/planted"

            # A real dir under a skill name is left alone, with a warning.
            rm "$hub/a"
            mkdir "$hub/a"
            ./hub.sh 2> err
            [ -d "$hub/a" ] && [ ! -L "$hub/a" ] || fail "real dir a was replaced"
            grep -q "skills-hub: warning: $hub/a exists and is not a link" err || fail "no real-dir warning"
            rmdir "$hub/a"

            # A missing skills checkout warns, and the extra dir takes over a and b.
            rm -rf "$HOME/.dotfiles-skills"
            ./hub.sh 2> err
            grep -q "skills-hub: warning: the skills checkout is missing" err || fail "no missing-checkout warning"
            expect ".trash A b"
            points A "$PWD/extra/A"; points b "$PWD/extra/b"

            # A link named in another case than the winner survives, on both
            # case-sensitive (pruned and relinked) and case-insensitive volumes.
            rm "$hub/A"
            ln -s "$PWD/extra/A" "$hub/a"
            ./hub.sh 2> err
            points A "$PWD/extra/A"
            [ "$(ls -A "$hub" | wc -l)" -eq 3 ] || fail "hub holds $(ls -A "$hub" | tr '\n' ' ')"

            # A file at the hub path warns and exits 0 instead of aborting activation.
            rm -rf "$hub"
            touch "$hub"
            ./hub.sh 2> err
            grep -q "skills-hub: warning: $hub is a file" err || fail "no hub-file warning"
            touch $out
          '';
        # Builds `rebuild` itself, so its build-time shellcheck gates `nix flake check`.
        inherit (rebuildPkgs) rebuild;
        # Claude Code and Codex must run the same hooks (both call scripts/format-hook.sh);
        # drift between the two blocks fails evaluation, so --no-build catches it too.
        agent-hooks =
          assert lib.assertMsg (
            (lib.importJSON ./.claude/settings.json).hooks == (lib.importJSON ./.codex/hooks.json).hooks
          ) ".claude/settings.json and .codex/hooks.json must declare identical hooks";
          pkgs.emptyFile;
        # Re-running `herdr integration install` rewrites these hook commands with a
        # quoted '~/...' path that bash never expands, so the hook silently never runs.
        hook-paths =
          let
            quotedTilde =
              f:
              let
                json = lib.importJSON ./home/ai/settings/${f};
                # antigravity-hooks.json is itself agy's hooks.json, with no `hooks` key.
                hooks = builtins.toJSON (json.hooks or json);
              in
              lib.hasInfix "'~/" hooks || lib.hasInfix "\"~/" hooks;
            unexpanded = lib.filter quotedTilde [
              "claude.json"
              "copilot.json"
              "codex-hooks.json"
              "antigravity-hooks.json"
            ];
          in
          assert lib.assertMsg (unexpanded == [ ])
            "home/ai/settings: a quoted ~/ never expands; use \"$HOME/...\" in the hooks of ${toString unexpanded}";
          pkgs.emptyFile;
        # Every profile's mkReconcile scripts and nothing else, so building this shellchecks
        # each one without building the systems; evaluating it (--no-build) already fails on
        # a raw home.activation string.
        activation = pkgs.writeText "activation-scripts" (
          lib.concatStrings (lib.mapAttrsToList reconcileScripts self.darwinConfigurations)
        );
      }
      # host-<name>: every profile's system closure, so `nix flake check --impure --no-build`
      # evaluates all of them from any machine and a broken hosts/<name>.nix is caught
      # before that machine rebuilds. (Without --no-build these build the full systems.)
      # Module warnings (home-manager's included) fail it; see scripts/check-warnings.sh.
      // lib.mapAttrs' (
        name: cfg:
        lib.nameValuePair "host-${name}" (
          assert lib.assertMsg (
            cfg.config.warnings == [ ]
          ) "host ${name} has module warnings:\n${lib.concatStringsSep "\n" cfg.config.warnings}";
          cfg.system
        )
      ) self.darwinConfigurations;

      # `nix develop` enters this shell and installs .git/hooks/pre-commit via shellHook.
      # NoCC: the default stdenv exports DEVELOPER_DIR/SDKROOT at a nix apple-sdk (no git)
      # and puts xcbuild's xcrun first on PATH, so /usr/bin/git (an xcrun shim) fails with
      # "tool 'git' not found" in everything direnv spawns here (herdr panes, agents).
      # Nothing in this shell compiles, so it needs no C toolchain.
      devShells.${system}.default = pkgs.mkShellNoCC {
        shellHook = self.checks.${system}.pre-commit.shellHook;
        buildInputs = self.checks.${system}.pre-commit.enabledPackages;
      };
    };
}
