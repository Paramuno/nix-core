# Primary user from myModules.host.user; keys from the repo's lib/keys.nix (mkFlake keys):
# admins log in as the primary user and root, userOnly as the primary user only.
{ config, pkgs, ... }:
let
  inherit (config.myModules.host) user adminKeys userKeys;
in
{
  users.users.${user} = {
    isNormalUser = true;
    description = user;
    shell = pkgs.zsh;
    extraGroups = [
      "networkmanager"
      "wheel"
    ]; # no "uinput": kanata's service has its own access (SupplementaryGroups)
    packages = [ pkgs.kdePackages.kate ];
    openssh.authorizedKeys.keys = adminKeys ++ userKeys;
  };
  users.users.root.openssh.authorizedKeys.keys = adminKeys;
  systemd.tmpfiles.rules = [ "d /home/${user} 0700 ${user} users - -" ];
}
