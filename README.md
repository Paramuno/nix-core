# nix-core

Shared NixOS + Home Manager modules, static dotfiles, packages and `lib.mkFlake`, consumed as a
flake input by two repos (a personal one and a lab one). Hosts, keys, secrets, tailnets and
per-repo policy (`modules/nixos/base/site.nix`) stay in those repos.

```nix
inputs.core.url = "github:Paramuno/nix-core";
inputs.nixpkgs.follows = "core/nixpkgs";
outputs = inputs: inputs.core.lib.mkFlake {
  inherit inputs;
  root = ./.;
  tailnet = "<tailnet>.ts.net";
  keys = import ./lib/keys.nix;   # admins: authorized_keys of the primary user and root
  packages = import ./pkgs;       # optional: { pkgs, inputs } -> packages
  hyprlandCheckHost = "<host>";   # optional
  flakeDir = ".config/<repo>";    # optional: checkout under ~ (default .config/home-manager)
};
```

`mkFlake` discovers `hosts/<h>/<h>-{meta,config}.nix` + `<h>.nix` and merges the repo's
`modules/nixos/**` and `modules/home/{apps,bundles}/**` with core's (all option-gated).

- nvim and ags configs are live symlinks into `myModules.host.corePath`
  (default `~/.config/nix-core`): keep a checkout there on every host.
- Test a core change before pushing it, from a consumer checkout: `nstest` (or
  `sudo nixos-rebuild switch --flake .#<host> --override-input core ~/.config/nix-core`), then `nsc`.
  Then `nsd bump <hosts>`: locks the consumer to core `main`, deploys, pushes the lock if it worked.
  `nsc` (commit + push to `main`) only exists in repos whose `mkFlake` sets `editsCore = true`;
  elsewhere the core checkout is pull-only.
- How consumers follow core: both track `main`; `flake.lock` is the pin. Ship to the lab with
  `nix flake update core` in ccnix (or merge its weekly lock PR), then `nsd lab`; `nsd bump lab` does it all.
- Deploy: `nsd <hosts|@tag>` (`nsd help`; also `status`, `rollback`). It skips hosts that don't answer SSH,
  deploys the host it runs on with `colmena apply-local` (plain `colmena apply` only uses SSH),
  and runs `nix-smoke` before and after. `nsd <hosts> reboot` for a new driver or kernel.
- `nix-smoke` checks the running generation: failed or restarting units, sshd, tailscale, plus
  whatever enabled modules add (nvidia, ollama, ...). A module adds one with
  `myModules.system.smoke.checks.<name> = "<bash>";` (exit 0 = ok; `empty <cmd>` passes only if
  `<cmd>` prints nothing). Hosts list: `nix eval .#deployTargets` (frozen hosts are left out).

`hosts/test` is evaluation-only (`nix flake check`). Keep this repo free of personal data:
`static/scripts/privacy-check.sh` runs in the pre-commit hook and in `checks`.
