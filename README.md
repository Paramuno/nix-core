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
};
```

`mkFlake` discovers `hosts/<h>/<h>-{meta,config}.nix` + `<h>.nix` and merges the repo's
`modules/nixos/**` and `modules/home/{apps,bundles}/**` with core's (all option-gated).

- nvim and ags configs are live symlinks into `myModules.host.corePath`
  (default `~/.config/nix-core`): keep a checkout there on every host.
- Test a core change before pushing it, from a consumer checkout: `nstest` (or
  `sudo nixos-rebuild switch --flake .#<host> --override-input core ~/.config/nix-core`), then `nsc`.
- How consumers follow core: the personal repo tracks `main` (its weekly lock PR picks it up);
  the lab repo pins a tag. Release one for the lab: `git tag vYYYY.MM.N && git push --tags`.
- Deploy: `nsd <hosts|@tag>` from the consumer checkout (skips hosts that are off).

`hosts/test` is evaluation-only (`nix flake check`). Keep this repo free of personal data:
`static/scripts/privacy-check.sh` runs in the pre-commit hook and in `checks`.
