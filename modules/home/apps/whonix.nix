# Whonix user side: virt-manager opens qemu:///session; libvirt stops raising rlimits it may not touch
{
  config,
  lib,
  osConfig,
  ...
}:
{
  options.myModules.apps.whonix.enable = lib.mkEnableOption "Whonix (user session)" // {
    default =
      osConfig.myModules.system.whonix.enable && config.home.username == config.myModules.host.user;
  };
  config = lib.mkIf config.myModules.apps.whonix.enable {
    xdg.configFile."libvirt/qemu.conf".text = ''
      max_core = 0
      max_processes = 0
      max_files = 0
    '';
    dconf.settings."org/virt-manager/virt-manager/connections" = {
      autoconnect = [ "qemu:///session" ];
      uris = [
        "qemu:///session"
        "qemu:///system"
      ];
    };
  };
}
