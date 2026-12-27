# `nsd`: deploy this repo's hosts and, where `lab` is set, another repo's through its deploy host.
# `nsd help` for usage; script: pkgs/nsd-deploy/nsd.sh
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;
  inherit (config.myModules) host;
  cfg = config.myModules.apps.nsd;
in
{
  options.myModules.apps.nsd = {
    enable = lib.mkEnableOption "nsd" // {
      default = config.home.username == host.user;
    };
    group = mkOption {
      type = types.str;
      default = "all";
      description = "Word for every host of this repo: `nsd <group>`.";
    };
    lab = mkOption {
      type = types.nullOr (
        types.submodule {
          options = {
            group = mkOption {
              type = types.str;
              default = "lab";
              description = "Word for every host of that repo.";
            };
            flakePath = mkOption {
              type = types.str;
              description = "Local checkout of that repo.";
            };
            via = mkOption {
              type = types.str;
              description = "ssh host that deploys it.";
            };
          };
        }
      );
      default = null;
      description = "Second repo whose hosts are deployed from here, over ssh.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      (pkgs.nsd-deploy.override {
        env = {
          NSD_FLAKE = host.flakePath;
          NSD_CORE = host.corePath;
          NSD_GROUP = cfg.group;
          NSD_EDITS_CORE = lib.boolToString host.editsCore;
        }
        // lib.optionalAttrs (cfg.lab != null) {
          NSD_LAB_FLAKE = cfg.lab.flakePath;
          NSD_LAB_GROUP = cfg.lab.group;
          NSD_LAB_VIA = cfg.lab.via;
        };
      })
    ];
  };
}
