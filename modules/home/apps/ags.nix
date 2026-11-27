{
  config,
  lib,
  pkgs,
  ...
}:
# The keybind overlay saves label edits to keyboard-layout.json: the primary user gets a live link into
# the core checkout so they land in git; other users (alle) get a read-only store copy.
{
  options.myModules.apps.ags.enable = lib.mkEnableOption "ags";
  config = lib.mkIf config.myModules.apps.ags.enable {
    programs.ags = {
      enable = true;
      extraPackages = with pkgs; [
        gtksourceview3
      ];
    };

    xdg.configFile."ags".source =
      if config.home.username == config.myModules.host.user then
        config.lib.file.mkOutOfStoreSymlink "${config.myModules.host.corePath}/static/ags"
      else
        ../../../static/ags;
  };
}
