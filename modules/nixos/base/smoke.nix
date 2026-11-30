# `nix-smoke`: post-switch health check of the running generation. Modules add their own
# checks; nsu runs it before pushing a lock, nsd before and after a colmena rollout.
# In a check, `empty <cmd>` passes only if <cmd> succeeds and prints nothing.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.myModules.host) user;
  inherit (config.myModules.system.smoke) checks;
in
{
  options.myModules.system.smoke.checks = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    default = { };
    description = "Name -> bash command; passes on exit 0, its output is shown on failure.";
  };

  config = {
    myModules.system.smoke.checks = {
      "system units" = "empty systemctl --failed --no-legend --plain";
      "restart loops" = "empty systemctl list-units --state=auto-restart --no-legend --plain";
      "${user} units" = ''
        systemctl -q is-active "user@$(id -u ${user}).service" || exit 0 # not logged in
        if [ "$(id -u)" = 0 ]; then set -- -M ${user}@; fi
        empty systemctl --user "$@" --failed --no-legend --plain
      '';
      sshd = "systemctl is-active sshd";
      tailscale = ''s=$(tailscale status --json | jq -r .BackendState); echo "$s"; [ "$s" = Running ]'';
    };

    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "nix-smoke";
        # SC2016: checks are single-quoted on purpose. SC2329: `empty` is called from inside them
        excludeShellChecks = [
          "SC2016"
          "SC2329"
        ];
        runtimeInputs = with pkgs; [
          bash
          coreutils
          curl
          gnused
          jq
          config.services.tailscale.package
          config.systemd.package
        ];
        text = ''
          fail=0
          empty() {
            local o
            o=$("$@") || return
            [ -z "$o" ] || { echo "$o"; return 1; }
          }
          export -f empty
          check() {
            local out
            if out=$(bash -c "$2" 2>&1); then
              printf '  ok  %s\n' "$1"
            else
              printf 'FAIL  %s\n' "$1"
              [ -z "$out" ] || printf '%s\n' "$out" | sed 's/^/      /'
              fail=1
            fi
          }
          echo "$(uname -n): $(readlink /run/current-system)"
          ${lib.concatStrings (
            lib.mapAttrsToList (n: c: "check ${lib.escapeShellArg n} ${lib.escapeShellArg c}\n") checks
          )}
          for f in kernel initrd kernel-modules; do
            if [ "$(readlink /run/booted-system/$f)" != "$(readlink /run/current-system/$f)" ]; then
              echo "note: $f changed since boot, reboot to test it"
              break
            fi
          done
          exit "$fail"
        '';
      })
    ];
  };
}
