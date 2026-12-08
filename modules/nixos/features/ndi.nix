# NDI over the LAN: OBS + DistroAV, mDNS discovery (avahi opens 5353/udp)
# onDemand: no mDNS/NDI ports at boot; ndi-share.service (waybar custom/ndi) opens them
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.myModules.system.ndi;
  ipt = config.networking.firewall.package;
  # -I opens, -D closes; a firewall reload already flushed them, so -D may fail
  rules =
    op:
    pkgs.writeShellScript "ndi-share-${op}" ''
      for t in ${ipt}/bin/iptables ${ipt}/bin/ip6tables; do
        $t -w ${op} nixos-fw -p tcp --dport 5960:5970 -j nixos-fw-accept
        $t -w ${op} nixos-fw -p udp --dport 5353 -j nixos-fw-accept
      done
    '';
  # avahi runs only inside ndi-share and stops with it
  gated = {
    wantedBy = lib.mkForce [ ];
    partOf = [ "ndi-share.service" ];
  };
in
{
  options.myModules.system.ndi = {
    enable = lib.mkEnableOption "NDI (OBS + DistroAV)";
    onDemand = lib.mkEnableOption "NDI sharing off at boot, toggled by ndi-share.service";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # NDI re-published the SDK under the same unversioned URL; nixpkgs' hash is stale.
        # Drop once nixpkgs has it: nix eval nixpkgs#ndi.src.outputHash (ndi-6 is an alias of ndi)
        nixpkgs.overlays = [
          (_: prev: {
            ndi = prev.ndi.overrideAttrs (old: {
              src = prev.fetchurl {
                inherit (old.src) urls;
                hash = "sha256-GwZsygdtPotJpfHcf793BllnJWgH48teo4fFdBdurOY=";
              };
            });
          })
        ];

        services.avahi = {
          enable = true;
          nssmdns4 = true; # resolve .local
          settings.publish = {
            disable-publishing = false;
            disable-user-service-publishing = false;
            publish-addresses = true;
          };
        };

        environment.systemPackages = [
          (pkgs.wrapOBS {
            plugins = [ pkgs.obs-studio-plugins.distroav ];
          })
        ];
      }

      (lib.mkIf (!cfg.onDemand) {
        networking.firewall.allowedTCPPortRanges = [
          {
            from = 5960;
            to = 5970;
          }
        ];
      })

      (lib.mkIf cfg.onDemand {
        assertions = [
          {
            assertion = !config.networking.nftables.enable;
            message = "ndi.onDemand edits the iptables nixos-fw chain";
          }
        ];

        services.avahi.openFirewall = false; # ndi-share opens 5353
        services.printing.browsed.enable = false; # would pull avahi in at boot

        # requisite: D-Bus/cups activation fails instead of publishing
        systemd.services.avahi-daemon = gated // {
          requisite = [ "ndi-share.service" ];
          after = [ "ndi-share.service" ];
        };
        systemd.sockets.avahi-daemon = gated;

        systemd.services.ndi-share = {
          description = "NDI sharing: mDNS publishing + NDI ports";
          wants = [ "avahi-daemon.service" ];
          after = [ "firewall.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = rules "-I";
            ExecStop = "-${rules "-D"}";
          };
        };

        # Toggle without sudo, from the local active session only
        security.polkit.extraConfig = ''
          polkit.addRule(function(action, subject) {
            if (action.id == "org.freedesktop.systemd1.manage-units" &&
                action.lookup("unit") == "ndi-share.service" &&
                ["start", "stop"].indexOf(action.lookup("verb")) >= 0 &&
                subject.user == "${config.myModules.host.user}" &&
                subject.local && subject.active) {
              return polkit.Result.YES;
            }
          });
        '';
      })
    ]
  );
}
