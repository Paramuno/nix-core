{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:
let
  # VeraCrypt vault widget only where the vault exists
  vault = osConfig.myModules.system.veracrypt.enable or false;
  bluetooth = osConfig.hardware.bluetooth.enable;
  # Scan 15 s: dell reconnects paired BLE keyboards only during a scan
  btScan = "${osConfig.hardware.bluetooth.package}/bin/bluetoothctl --timeout 15 scan on >/dev/null 2>&1";
  # rfkill, not BlueZ power: stays off across reboots and resume (systemd-rfkill)
  btToggle = pkgs.writeShellScript "bt-toggle" ''
    bt=${osConfig.hardware.bluetooth.package}/bin/bluetoothctl rf=${pkgs.util-linux}/bin/rfkill
    if timeout 2 $bt show | grep -q 'Powered: yes'; then
      $rf block bluetooth
    else
      $rf unblock bluetooth && $bt power on >/dev/null 2>&1 && ${btScan}
    fi
  '';
  ndi = osConfig.myModules.system.ndi.onDemand or false; # NDI sharing switch
  ndiStatus = pkgs.writeShellScript "ndi-status" ''
    if systemctl is-active --quiet ndi-share; then
      echo '{"text":"NDI","class":"on","tooltip":"NDI sharing on: mDNS + ports 5960-5970"}'
    else
      echo '{"text":"NDI","class":"off","tooltip":"NDI sharing off"}'
    fi
  '';
  ndiToggle = pkgs.writeShellScript "ndi-toggle" ''
    systemctl is-active --quiet ndi-share && v=stop || v=start
    systemctl "$v" ndi-share
    pkill -RTMIN+9 waybar
  '';
in
{
  options.myModules.apps.waybar.enable = lib.mkEnableOption "waybar";
  config = lib.mkIf config.myModules.apps.waybar.enable {
    home.packages = [
      pkgs.pwvucontrol # volume widget on-click
    ]
    ++ lib.optional bluetooth pkgs.overskride; # bluetooth widget right-click
    programs.waybar = {
      enable = true;
      settings = {
        mainBar = {
          position = "top";
          layer = "top";
          exclusive = false;
          height = 49;
          "margin-left" = 5;
          "margin-right" = 5;
          spacing = 4;

          include = [
            "~/.config/waybar/modules.json"
          ];

          modules-left = [
            "hyprland/window"
          ];

          modules-center = [
            "hyprland/workspaces"
          ];

          modules-right = [
            "pulseaudio"
          ]
          ++ lib.optional bluetooth "bluetooth"
          ++ [
            "network"
            "tray" # Proton VPN
          ]
          ++ lib.optional vault "custom/vault"
          ++ lib.optional ndi "custom/ndi"
          ++ [
            "battery"
            "clock"
          ];
        }
        // lib.optionalAttrs bluetooth {
          bluetooth = {
            on-click = "${btToggle}";
            on-click-middle = btScan;
            on-click-right = "overskride";
          };
        }
        // lib.optionalAttrs ndi {
          "custom/ndi" = {
            exec = "${ndiStatus}";
            return-type = "json";
            interval = 5;
            on-click = "${ndiToggle}";
            signal = 9;
          };
        };
      };
    };

    # Mix static modules.json and other files with the declarative config above
    xdg.configFile."waybar" = {
      source = ../../../static/waybar;
      recursive = true;
    };
  };
}
