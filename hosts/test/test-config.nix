# Exercises the shared NixOS modules (workstation role: desktop, plasma, kanata, NDI, nix-ld)
{
  system.stateVersion = "26.05";
  boot.loader.systemd-boot.enable = true;
  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };
  myModules.roles.workstation.enable = true;
}
