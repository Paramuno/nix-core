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
  tree = "bash ${../../../static/scripts/readme-tree-update.sh}"; # writes the repo's docs/TREE.md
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
      + lib.optionalString (config.home.username == user) ''

        # nsc [msg]: commit everything in nix-core and publish it, prompting for the message if not given.
        # Straight to main where this host may (your account, dell); otherwise (lab deploy key) as a lab/
        # branch, printing the PR link.
        nsc() {
          local c=${corePath} cur b msg="$*"
          [ -n "$(git -C $c status --porcelain)" ] || { echo "nix-core: nothing to commit"; return 1; }
          [ -n "$msg" ] || read -r "msg?nix-core commit: "
          [ -n "$msg" ] || { echo "nix-core: empty message, nothing committed"; return 1; }
          git -C $c add -A && git -C $c commit -qm "$msg" || return
          cur=$(git -C $c branch --show-current)
          if [ "$cur" != main ]; then
            git -C $c push -q origin "$cur" && echo "nix-core: updated $cur (its PR picks it up)"
          elif ! git -C $c pull -q --rebase origin main; then
            echo "nix-core: rebase onto origin/main failed, resolve it by hand"; return 1
          elif git -C $c push -q origin main 2>/dev/null; then
            echo "nix-core: pushed to main"
          else
            b=lab/$(hostname)-$(date +%m%d-%H%M)
            git -C $c switch -qc "$b" && git -C $c branch -qf main origin/main && git -C $c push -qu origin "$b" &&
              echo "nix-core: open, wait for green, squash-merge: https://github.com/Paramuno/nix-core/compare/main...$b?expand=1"
          fi
        }

        # ncs: back to main once a lab/ branch's PR is merged (GitHub deletes merged branches), then pull.
        # Fails while the PR is still open, which stops nsu.
        ncs() {
          local c=${corePath} cur
          git -C $c fetch -q --prune origin || return
          cur=$(git -C $c branch --show-current)
          if [ "$cur" != main ]; then
            if git -C $c rev-parse -q --verify "origin/$cur" >/dev/null; then
              echo "nix-core: $cur not merged yet (merge its PR, then rerun)"; return 1
            fi
            [ -z "$(git -C $c status --porcelain)" ] || { echo "nix-core: uncommitted changes on $cur"; return 1; }
            git -C $c switch -q main && git -C $c branch -qD "$cur"
          fi
          git -C $c merge -q --ff-only origin/main 2>/dev/null || echo "nix-core: local main differs from origin, not pulled"
        }

        # nsu: ncs, pull the host repo, lock to core's latest commit, rebuild, then commit and push only
        # flake.lock, titled with the newest core commit's subject (body: every core commit it pulls in).
        nsu() {
          local f=${flakePath} c=${corePath} old new
          ncs || return
          git -C $f restore --staged --worktree flake.lock # left by an interrupted nsu; redone below
          git -C $f pull -q --ff-only || { echo "$f: can't fast-forward, sync it by hand"; return 1; }
          old=$(git -C $f show HEAD:flake.lock | jq -r .nodes.core.locked.rev)
          (cd $f && nix flake update core && ${tree} && git add -A &&
            nixos-rebuild switch --sudo --flake .#${name}) || return
          nix-smoke || { echo "lock not pushed. Undo: sudo nixos-rebuild switch --rollback"; return 1; }
          new=$(jq -r .nodes.core.locked.rev $f/flake.lock)
          [ "$old" = "$new" ] && { echo "core unchanged"; return; }
          git -C $f commit -q -m "core: $(git -C $c log -1 --format=%s $new)" \
            -m "$(git -C $c log --format='core %h %s' $old..$new 2>/dev/null || echo "core $new")" -- flake.lock &&
            { git -C $f push -q && echo "lock bump pushed" || echo "lock bump committed, push failed"; }
        }

        # nsd <colmena --on targets>: smoke-test this host, build every target here before touching
        # any, apply, then smoke-test them. Undo one: colmena exec --on <h> -- nixos-rebuild switch --rollback
        nsd() {
          local on=''${1:?usage: nsd dell,imac | @tag}
          nix-smoke && (cd ${flakePath} && colmena build --on "$on" &&
            colmena apply --on "$on" && colmena exec --on "$on" -- nix-smoke)
        }
      '';

      shellAliases = {
        nd = "zellij delete-session '${name}' --force";
      }
      # Rebuild this host (regenerates docs/TREE.md, stages everything). --sudo: evaluate and build as you
      # (one fetch cache, yours), sudo only to activate.
      # nstest: same, but against the local nix-core checkout instead of the locked core (test before pushing).
      // lib.optionalAttrs (config.home.username == user) {
        ns = "cd ${flakePath} && ${tree} && git add -A && nixos-rebuild switch --sudo --flake .#${name} && cd -";
        nstest = "cd ${flakePath} && ${tree} && git add -A && git -C ${corePath} add -A && nixos-rebuild switch --sudo --flake .#${name} --override-input core ${corePath} && cd -";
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
