{ pkgs, ... }:
{
  programs.zsh.enable = true;
  programs.nh.enable = true; # ns/nstest: build progress (rom) + closure diff (dix)
  services.printing.enable = true;
  environment.systemPackages = with pkgs; [
    brightnessctl
    dix # `dix last`: what the last switch changed
    firefox
  ];
  # Libraries for unpatched binaries once nix-ld is on (roles/workstation.nix or a host);
  # nvidia libs are added by hardware/nvidia.nix
  programs.nix-ld.libraries = with pkgs; [
    stdenv.cc.cc.lib
    zlib
    openssl
  ];
}
