# myModules.system.desktop: Hyprland session (+ optional SDDM/Plasma fallback)
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.myModules.system.desktop;
in
{
  options.myModules.system.desktop = {
    enable = lib.mkEnableOption "Hyprland desktop";
    plasma.enable = lib.mkEnableOption "SDDM + Plasma 6 fallback session";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # Hyprland >= 0.57 ignores hyprland.conf and starts a generated default Lua
        # config. Fail the build instead of a bare session.
        assertions =
          let
            hm = config.home-manager.users.${config.myModules.host.user}.wayland.windowManager.hyprland;
          in
          [
            {
              assertion = hm.configType == "lua";
              message = "Hyprland >= 0.57 only reads Lua; set HM wayland.windowManager.hyprland.configType = \"lua\".";
            }
          ];

        hardware.graphics = {
          enable = true;
          enable32Bit = true; # Steam/32-bit apps
        };
        environment.sessionVariables.NIXOS_OZONE_WL = "1"; # Electron/Chromium on Wayland
        fonts.packages = [ pkgs.corefonts ]; # system-wide: every user (alle), login screen

        services.xserver = {
          enable = true;
          xkb = {
            layout = "us";
            variant = "";
          };
        };

        programs.hyprland = {
          enable = true;
          xwayland.enable = true;
        };
        # Greeter on Weston, not KWin (Plasma's default): KWin 6.8 can segfault on pointer
        # motion during startup (syncTabletWithMouse), leaving a blank VT after logout.
        services.displayManager.sddm.wayland = {
          enable = true;
          compositor = "weston";
        };
        # The greeter's CursorTheme: KWin brought its own, Weston shows none if it is missing
        environment.systemPackages = [ pkgs.kdePackages.breeze ];
        programs.dconf.enable = true; # the GTK portal cannot start without it
        security.pam.services.hyprlock = { }; # else hyprlock falls back to /etc/pam.d/su
        # One Secret Service per host: KWallet comes with Plasma, else gnome-keyring (PAM-unlocked at login)
        services.gnome.gnome-keyring.enable = lib.mkDefault (!cfg.plasma.enable);

        xdg.portal = {
          enable = true;
          xdgOpenUsePortal = true;
          # xdg-desktop-portal-hyprland comes from programs.hyprland (built against its package)
          extraPortals = with pkgs; [
            xdg-desktop-portal-termfilechooser
            xdg-desktop-portal-gtk
          ];
          config = {
            hyprland = {
              default = [
                "hyprland"
                "gtk"
              ];
              "org.freedesktop.impl.portal.FileChooser" = [ "termfilechooser" ];
              "org.freedesktop.impl.portal.Settings" = [ "gtk" ];
            };
            common.default = [ "gtk" ];
          };
        };
      }
      (lib.mkIf cfg.plasma.enable {
        services.displayManager.sddm.enable = true;
        services.desktopManager.plasma6.enable = true;
      })
    ]
  );
}
