# Whonix 18 on KVM, the upstream way: rootless qemu:///session VMs with passt networking
# (no Whonix-External/Internal libvirt networks). Images are imported by hand: www.whonix.org/wiki/KVM
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.myModules.system.whonix.enable =
    lib.mkEnableOption "Whonix KVM host (qemu:///session + passt)";

  config = lib.mkIf config.myModules.system.whonix.enable {
    virtualisation.libvirtd = {
      enable = true;
      qemu.swtpm.enable = true;
      onShutdown = "shutdown"; # system VMs: no saved RAM images on disk
    };
    programs.virt-manager.enable = true;
    programs.dconf.enable = true; # HM sets virt-manager's default connection
    users.users.${config.myModules.host.user}.extraGroups = [
      "libvirtd"
      "kvm"
    ];
    environment.systemPackages = with pkgs; [
      (writeShellApplication {
        name = "whonix"; # up/down in order, consoles, Workstation snapshots
        runtimeInputs = [
          libvirt
          virt-manager
        ];
        text = builtins.readFile ../../../static/scripts/whonix.sh;
      })
      passt # session VMs' <interface type='user'><backend type='passt'/>
      signify # signify -Vp derivative.pub -m Whonix-*.sha512sums
    ];
  };
}
