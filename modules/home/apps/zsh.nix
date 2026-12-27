{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:
let
  inherit (config.myModules.host)
    name
    user
    flakePath
    corePath
    ;
  vc = "/run/current-system/sw/bin/veracrypt";
in
{
  options.myModules.apps.zsh.enable = lib.mkEnableOption "zsh";
  config = lib.mkIf config.myModules.apps.zsh.enable {
    home.sessionVariables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
    };

    programs.zsh = {
      enable = true;
      dotDir = "${config.xdg.configHome}/zsh";

      oh-my-zsh = {
        enable = true;
        plugins = [
          "fasd"
        ];
        theme = "";
      };

      syntaxHighlighting.enable = true;
      history.path = "${config.xdg.stateHome}/zsh-history/.zsh_history"; # HM creates the dir

      # hm-session-vars.sh is sourced by HM's own .zshenv
      initContent = ''
        source "$HOME/.config/shell/init.zsh"

        # Load zsh-autocomplete LAST to ensure it hooks everything correctly
        source ${pkgs.zsh-autocomplete}/share/zsh-autocomplete/zsh-autocomplete.plugin.zsh

        # Reclaim Up/Down arrows from zsh-autocomplete (CSI and application mode)
        bindkey '^[[A' up-line-or-search
        bindkey '^[OA' up-line-or-search
        bindkey '^[[B' down-line-or-search
        bindkey '^[OB' down-line-or-search

        # Reclaim <C-s> from autocomplete
        bindkey '^S' fzf-history-widget

        # Reclaim these fasd bindings, this removes the Alt-l closing shell bug
        bindkey -r '^[l' '^[j' '^[k' '^[h'
      ''
      # nsc [msg]: commit everything in nix-core and push it to main, prompting for the message if
      # not given. Only in repos with mkFlake's editsCore (personal); lab hosts keep core pull-only.
      + lib.optionalString (config.home.username == user && config.myModules.host.editsCore) ''

        nsc() {
          local c=${corePath} msg="$*"
          [ -n "$(git -C $c status --porcelain)" ] || { echo "nix-core: nothing to commit"; return 1; }
          [ "$(git -C $c branch --show-current)" = main ] || { echo "nix-core: not on main, sort it out by hand"; return 1; }
          [ -n "$msg" ] || read -r "msg?nix-core commit: "
          [ -n "$msg" ] || { echo "nix-core: empty message, nothing committed"; return 1; }
          git -C $c add -A && git -C $c commit -qm "$msg" || return
          git -C $c pull -q --rebase origin main || { echo "nix-core: rebase onto origin/main failed, resolve it by hand"; return 1; }
          git -C $c push -q origin main && echo "nix-core: pushed to main" ||
            echo "nix-core: committed here, push failed (undo: git -C $c reset HEAD~1)"
        }
      '';

      shellAliases = {
        nd = "zellij delete-session '${name}' --force";
      }
      # Rebuild this host (stages everything). nh builds as you, shows the
      # closure diff, sudo only to activate; sudo -v asks up front (5 min cache).
      # nstest: same, but against the local nix-core checkout instead of the locked core (test before nsc).
      // lib.optionalAttrs (config.home.username == user) {
        ns = "sudo -v && cd ${flakePath} && git add -A && nh os switch . -H ${name} && cd -";
        nstest = "sudo -v && cd ${flakePath} && git add -A && git -C ${corePath} add -A && nh os switch . -H ${name} --override-input core ${corePath} && cd -";
        lh = "lazygit -p ${flakePath}";
        rn = "cd ${flakePath} && nix run nixpkgs#repomix"; # repo context for LLMs
      }
      # VeraCrypt vault (pass → sudo rule in modules/nixos/features/veracrypt.nix; argv must match it)
      // lib.optionalAttrs (osConfig.myModules.system.veracrypt.enable or false) {
        obmount = "pass show obsidian-vault | sudo -n ${vc} --text --non-interactive --stdin --fs-options=nosuid,nodev --mount $HOME/.local/share/vault_container.md $HOME/vault && setsid -f obsidian >/dev/null 2>&1";
        obunmount = "sudo -n ${vc} -t -d";
      };
    };

    # nix config > .zshenv > .zshrc > shell/init.zsh > modules.zsh
    xdg.configFile."shell".source = ../../../static/shell;
  };
}
