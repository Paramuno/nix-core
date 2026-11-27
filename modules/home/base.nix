# Settings for every HM user. lib/default.nix (mkFlake) imports this, the ags and nix-flatpak
# modules, ai-endpoints.nix and every file under bundles/ and apps/ (core's and the consumer's).
# home.username/homeDirectory come from the NixOS user (HM's NixOS module).
{ lib, ... }:
{
  programs.home-manager.enable = true;
  # nix-flatpak follows the system's services.flatpak.enable; only apps/flatpak.nix turns it on
  services.flatpak.enable = lib.mkDefault false;

  manual.manpages.enable = false;
  manual.html.enable = false;
  manual.json.enable = false;
}
