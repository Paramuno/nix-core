# Shared local packages: overlay pkgs.<name> and flake packages.<system>.* (lib/default.nix).
# Consumers add their own through mkFlake's `packages`.
# Prebuilt upstream binaries carry a `-bin` suffix (nixpkgs has a different `pureref`).
{ pkgs, ... }:
{
  mpv-clipboard = pkgs.callPackage ./mpv-clipboard.nix { };
  pi-coding-agent = pkgs.callPackage ./pi-coding-agent { };
  pureref-bin = pkgs.callPackage ./pureref-bin.nix { };
}
