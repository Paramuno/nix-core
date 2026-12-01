# Host facts, set by lib/default.nix (mkFlake) from hosts/<name>/<name>-meta.nix and its arguments.
# Imported by NixOS and Home Manager so modules never hardcode a user.
{ config, lib, ... }:
let
  inherit (lib) mkOption types;
in
{
  options.myModules.host = {
    name = mkOption {
      type = types.str;
      description = "Host name (directory under hosts/).";
    };
    user = mkOption {
      type = types.str;
      description = "Primary user.";
    };
    tailnet = mkOption {
      type = types.str;
      description = "Tailscale MagicDNS suffix (lib/default.nix).";
    };
    fqdn = mkOption {
      type = types.str;
      default = "${config.myModules.host.name}.${config.myModules.host.tailnet}";
      description = "This host's tailnet name.";
    };
    flakePath = mkOption {
      type = types.str;
      default = "/home/${config.myModules.host.user}/.config/home-manager";
      description = "Local checkout of this host's repo (`ns`).";
    };
    corePath = mkOption {
      type = types.str;
      default = "/home/${config.myModules.host.user}/.config/nix-core";
      description = "Local checkout of nix-core: nvim and ags configs are live symlinks into it.";
    };
    editsCore = lib.mkEnableOption "`nsc` here: core is edited and pushed from this repo's hosts";
    adminKeys = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "SSH keys that may log in as the primary user and root (repo's lib/keys.nix admins).";
    };
    userKeys = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "SSH keys that may log in as the primary user only (lib/keys.nix userOnly).";
    };
  };
}
