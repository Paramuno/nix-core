{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.myModules.system.kanata.enable = lib.mkEnableOption "kanata key remapper (system service)";

  config = lib.mkIf config.myModules.system.kanata.enable {
    services.kanata = {
      enable = true;
      package = pkgs.kanata.override { withCmd = true; };
      keyboards.default = {
        # overrides the module's `devices`: exclude keyboards in the file's defcfg
        configFile = ../../../static/kanata/config-nixos.kbd;
        port = 10000; # TCP for hyprkan; module sets the matching network sandbox
      };
    };
  };
}
