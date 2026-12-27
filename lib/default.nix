# nix-core library. `mkFlake` builds a repo's flake outputs from its hosts/ and modules/ plus core's:
# host discovery, NixOS + Home Manager wiring, colmena, devShell, packages and checks.
# A host is hosts/<name>/<name>-meta.nix plus <name>-config.nix (NixOS) and <name>.nix (HM).
# Host facts reach modules as `config.myModules.host.*`; `inputs` (core's overlaid by the repo's)
# is the only specialArg.
{ inputs }:
let
  coreInputs = inputs;
  coreRoot = ../.;
in
{
  mkFlake =
    {
      inputs, # the repo's flake inputs (`{ }` for core itself)
      root, # the repo's flake root: ./.
      tailnet, # Tailscale MagicDNS suffix; deployment.targetHost defaults to <name>.<tailnet>
      keys ? {
        admins = [ ];
      }, # lib/keys.nix: `admins` log in as the primary user and root, `userOnly` as the primary user only
      packages ? _: { }, # { pkgs, inputs } -> local packages, added to pkgs.<name>
      hyprlandCheckHost ? null, # host whose Hyprland config `nix flake check` parses
      editsCore ? false, # this repo's hosts get `nsc` (commit + push core); elsewhere core is pull-only
      flakeDir ? ".config/home-manager", # this repo's checkout, relative to the primary user's home
      extraOutputs ? _: { }, # { pkgs, lib, inputs, nixosConfigurations } -> outputs, merged recursively
      system ? "x86_64-linux",
    }:
    let
      allInputs = coreInputs // inputs; # the repo's self/nixpkgs/... win
      inherit (allInputs.nixpkgs) lib;
      isCore = toString root == toString coreRoot;

      # One nixpkgs policy for NixOS and the devShell
      nixpkgsArgs = {
        config.allowUnfree = true;
        overlays = [
          allInputs.nur.overlays.default
          (
            final: _:
            import (coreRoot + "/pkgs") {
              pkgs = final;
              inputs = allInputs;
            }
            // packages {
              pkgs = final;
              inputs = allInputs;
            }
          )
        ];
      };
      pkgs = import allInputs.nixpkgs ({ inherit system; } // nixpkgsArgs);

      # Every .nix file under <sub> in core and the repo, in listFilesRecursive order
      # (path components compared one by one), so both trees merge as if they were one.
      cmp =
        a: b:
        if a < b then
          -1
        else if a > b then
          1
        else
          0;
      filesUnder =
        base: sub:
        let
          dir = base + "/${sub}";
        in
        lib.optionals (builtins.pathExists dir) (
          map (path: {
            inherit path;
            key = lib.splitString "/" (lib.removePrefix "${toString dir}/" (toString path));
          }) (builtins.filter (lib.hasSuffix ".nix") (lib.filesystem.listFilesRecursive dir))
        );
      tree =
        sub:
        map (f: f.path) (
          lib.sort (a: b: lib.compareLists cmp a.key b.key < 0) (
            filesUnder coreRoot sub ++ lib.optionals (!isCore) (filesUnder root sub)
          )
        );

      mkHost =
        name:
        lib.recursiveUpdate { deployment.targetHost = "${name}.${tailnet}"; } (
          import (root + "/hosts/${name}/${name}-meta.nix")
        )
        // {
          inherit name;
        };

      hosts = lib.mapAttrs (name: _: mkHost name) (
        lib.filterAttrs (
          name: type: type == "directory" && builtins.pathExists (root + "/hosts/${name}/${name}-meta.nix")
        ) (builtins.readDir (root + "/hosts"))
      );

      facts = host: {
        myModules.host = {
          inherit (host) name user;
          inherit tailnet editsCore;
          flakePath = "/home/${host.user}/${flakeDir}";
          adminKeys = keys.admins;
          userKeys = keys.userOnly or [ ];
        };
      };

      # Every HM user (primary + lab users) gets the option-gated module tree
      homeTree = {
        imports = [
          allInputs.ags.homeManagerModules.default # before anything references programs.ags
          allInputs.nix-flatpak.homeManagerModules.nix-flatpak
          (coreRoot + "/modules/home/ai-endpoints.nix")
          (coreRoot + "/modules/home/base.nix")
        ]
        ++ tree "modules/home/bundles"
        ++ tree "modules/home/apps";
      };

      # Shared by nixosSystem and colmena. modules/nixos: every file is option-gated, except base/.
      nixosModules = host: [
        (coreRoot + "/modules/common/host.nix")
        (facts host)
        (root + "/hosts/${host.name}/${host.name}-config.nix")
        { imports = tree "modules/nixos"; }
        {
          networking.hostName = host.name;
          system.configurationRevision = allInputs.self.rev or allInputs.self.dirtyRev or null; # `nsd status`
          nixpkgs = {
            hostPlatform = host.system;
            inherit (nixpkgsArgs) config overlays;
          };
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            backupFileExtension = "backup";
            extraSpecialArgs.inputs = allInputs;
            sharedModules = [
              (coreRoot + "/modules/common/host.nix")
              (facts host)
              homeTree
            ];
            users.${host.user}.imports = [ (root + "/hosts/${host.name}/${host.name}.nix") ];
          };
        }
        allInputs.agenix.nixosModules.default
        allInputs.disko.nixosModules.disko
        allInputs.home-manager.nixosModules.home-manager
      ];

      # What lib.nixosSystem injects but colmena's own evaluator doesn't, so
      # `colmena apply` builds the same system as `nixos-rebuild switch`.
      colmenaShim = {
        system.nixos = {
          versionSuffix = ".${
            lib.substring 0 8 allInputs.nixpkgs.lastModifiedDate
          }.${allInputs.nixpkgs.shortRev}";
          revision = allInputs.nixpkgs.rev;
        };
        nixpkgs.flake.source = allInputs.nixpkgs.outPath;
      };

      nixosConfigurations = lib.mapAttrs (
        _: host:
        lib.nixosSystem {
          specialArgs.inputs = allInputs;
          modules = nixosModules host;
        }
      ) hosts;

      run =
        name: deps: cmd:
        pkgs.runCommand "check-${name}" { nativeBuildInputs = deps; } ''
          cd ${root}
          ${cmd}
          touch $out
        '';
    in
    lib.recursiveUpdate
      {
        # `direnv allow` / `nix develop`: editor tooling for the repo
        devShells.${system}.default = pkgs.mkShell {
          name = "dotfiles-shell";
          packages = with pkgs; [
            tree-sitter
            nil # Nix
            nixfmt
            kdlfmt
            statix
            deadnix
            lua-language-server # Lua
            stylua
            vscode-langservers-extracted # JSON / YAML / HTML
            yaml-language-server
            marksman # markdown
            taplo # TOML
            bash-language-server # Bash / Shell scripts
            shfmt
            prettier # Generic formatters
            gitleaks # .githooks/pre-commit
          ];
          shellHook = ''
            # gitleaks + nixfmt pre-commit, in every clone
            [ ! -d .githooks ] || git config core.hooksPath .githooks
          '';
        };

        # `nix fmt`
        formatter.${system} = pkgs.nixfmt-tree;

        # `nix flake check`: lint, format, secret scan, privacy, Hyprland config.
        # (nixosConfigurations are evaluated by flake check itself.)
        checks.${system} = {
          format = run "format" [ pkgs.nixfmt ] "find . -name '*.nix' -exec nixfmt --check {} +";
          deadnix = run "deadnix" [ pkgs.deadnix ] "deadnix --fail --no-lambda-arg .";
          statix = run "statix" [ pkgs.statix ] "statix check .";
          gitleaks = run "gitleaks" [
            pkgs.gitleaks
          ] "gitleaks dir --no-banner --redact --exit-code 1 .";
          # core's script for every repo; --strict for core itself (public, feeds every host)
          privacy =
            run "privacy" [ ]
              "bash ${coreRoot + "/static/scripts/privacy-check.sh"}${lib.optionalString isCore " --strict"}";
        }
        // lib.optionalAttrs isCore {
          nsd = run "nsd" [ pkgs.shellcheck ] "shellcheck pkgs/nsd-deploy/nsd.sh";
        }
        // lib.optionalAttrs (hyprlandCheckHost != null) {
          # Parse the host's real Hyprland config (hyprland.lua + sources.lua) with the locked Hyprland
          hyprland-config =
            let
              host = nixosConfigurations.${hyprlandCheckHost}.config;
              hm = host.home-manager.users.${host.myModules.host.user};
            in
            pkgs.runCommand "check-hyprland-config" { nativeBuildInputs = [ pkgs.hyprland ]; } ''
              export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR XDG_CONFIG_HOME=$TMPDIR/.config
              mkdir -p $XDG_CONFIG_HOME && cp -r ${coreRoot + "/static/hypr"} $XDG_CONFIG_HOME/hypr && chmod -R u+w $XDG_CONFIG_HOME
              cp ${coreRoot + "/static/hypr-sources.lua"} $XDG_CONFIG_HOME/hypr/sources.lua
              cp ${
                pkgs.writeText "hyprland.lua" hm.xdg.configFile."hypr/hyprland.lua".text
              } $XDG_CONFIG_HOME/hypr/hyprland.lua
              Hyprland --verify-config -c $XDG_CONFIG_HOME/hypr/hyprland.lua 2>&1 | tee log
              grep -q '^config ok' log
              touch $out
            '';
        };

        # `nix build .#<name>` for core's and the repo's pkgs/
        packages.${system} =
          import (coreRoot + "/pkgs") {
            inherit pkgs;
            inputs = allInputs;
          }
          // packages {
            inherit pkgs;
            inputs = allInputs;
          };

        # nixosConfigurations.<host> for every hosts/<host>/<host>-meta.nix
        inherit nixosConfigurations;

        # What `nsd` resolves names/@tags against and SSH-checks before calling colmena; meta only,
        # so it's cheap to evaluate. Frozen hosts are left out, as in colmenaHive.
        deployTargets = lib.mapAttrs (_: host: {
          inherit (host.deployment) targetHost;
          targetUser = host.deployment.targetUser or "root";
          tags = host.deployment.tags or [ ];
        }) (lib.filterAttrs (_: host: !(host.frozen or false)) hosts);

        # `colmena apply --on @tag`; same module list as nixosConfigurations.
        # Hosts with `frozen = true` in their meta are left out, so no apply can touch them.
        colmenaHive = allInputs.colmena.lib.makeHive (
          {
            meta = {
              nixpkgs = allInputs.nixpkgs.legacyPackages.${system}; # config/overlays come from the modules
              specialArgs.inputs = allInputs;
            };
          }
          // lib.mapAttrs (_: host: {
            imports = nixosModules host ++ [ colmenaShim ];
            inherit (host) deployment;
          }) (lib.filterAttrs (_: host: !(host.frozen or false)) hosts)
        );
      }
      (extraOutputs {
        inherit pkgs lib nixosConfigurations;
        inputs = allInputs;
      });
}
