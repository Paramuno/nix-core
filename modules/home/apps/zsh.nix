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
      ''
      + lib.optionalString (config.home.username == user) ''

        # nsd [bump] <hosts> [reboot]: deploy from this host. Pulls this repo and the core checkout, finds which
        # targets answer SSH (off, e.g. cc2 while nixlab runs: skipped and listed), smoke-tests here,
        # builds every target here before touching any, applies (this host via apply-local, colmena
        # apply only uses SSH), smoke-tests them. <hosts>: names and @tags, comma-separated.
        # reboot: for driver/kernel bumps; new generation as boot default, remotes reboot and are waited for.
        # bump (editsCore hosts, after nsc): lock this repo to core main first, only if core CI passed on
        # that commit (waits while it runs; NSD_NO_CI=1 skips); the lock commit is pushed only once the deploy succeeds.
        # Undo one: colmena exec --on <h> -- nixos-rebuild switch --rollback
        nsd() {
          local f=${flakePath} bump= bumped=
          [ "$1" = bump ] && { bump=1; shift; }
          local sel=''${1:?usage: nsd [bump] <hosts|@tag> [reboot]} mode=''${2:-} me=$(hostname) h u t
          local -a up down remote
          [[ -z $mode || $mode == reboot ]] || { echo "usage: nsd [bump] <hosts|@tag> [reboot]"; return 1; }
          git -C $f pull -q --ff-only || { echo "$f: can't fast-forward, sync it by hand"; return 1; }
          git -C ${corePath} pull -q --ff-only 2>/dev/null || echo "nix-core checkout not pulled (local changes?)"
          if [ -n "$bump" ]; then
            ${lib.boolToString config.myModules.host.editsCore} || { echo "nsd: core is pull-only here, bump from a personal host"; return 1; }
            nix flake update core --flake $f || return
            if git -C $f diff --quiet flake.lock; then
              echo "core unchanged"
            else
              local repo rev st i
              # github: inputs lock owner/repo; git+https: inputs only a url
              read -r repo rev < <(jq -r '.nodes.core.locked |
                "\(if .owner then "\(.owner)/\(.repo)" else .url | sub(".*github\\.com/"; "") | sub("(\\.git)?$"; "") end) \(.rev)"' $f/flake.lock)
              for i in {1..40}; do
                [ -n "$NSD_NO_CI" ] && break
                st=$(${lib.getExe pkgs.curl} -fsS "https://api.github.com/repos/$repo/actions/workflows/check.yml/runs?head_sha=$rev&per_page=1" |
                  jq -r '.workflow_runs[0] | "\(.status) \(.conclusion)"')
                [ "$st" = "completed success" ] && break
                [[ -z $st || $st == completed* || $i == 40 ]] && {
                  echo "nsd: core ''${rev:0:7} CI: ''${st:-no answer ($repo)}, not bumping (NSD_NO_CI=1 to override)"
                  git -C $f checkout -q flake.lock
                  return 1
                }
                echo "core CI ''${rev:0:7}: $st, waiting..." && sleep 15
              done
              git -C $f commit -qm "core: bump" flake.lock && bumped=1 || return
            fi
          fi
          while read -r h u t; do
            if [ "$h" = "$me" ]; then
              up+=("$h")
            elif timeout 15 ssh -n -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$u@$t" true 2>/dev/null; then
              up+=("$h") remote+=("$h")
            else
              down+=("$h")
            fi
          done < <(nix eval --json "$f#deployTargets" | jq -r --arg s "$sel" '
            to_entries[] | select(.key as $k | .value.tags as $tags | any($s | split(",")[];
              if startswith("@") then (.[1:] as $t | $tags | index($t)) != null else . == $k end))
            | "\(.key) \(.value.targetUser) \(.value.targetHost)"')
          (( ''${#down} )) && echo "skipped, no SSH answer (off, or Tailscale SSH wants a browser check): ''${down[*]}"
          (( ''${#up} )) || { echo "nsd: nothing reachable matches $sel"; return 1; }
          nix-smoke || return
          (
            cd $f || exit
            colmena build --on "''${(j:,:)up}" || exit
            if (( ''${#remote} )); then colmena apply ''${mode:+--reboot} --on "''${(j:,:)remote}" || exit; fi
            if (( ''${up[(Ie)$me]} )); then colmena apply-local --sudo ''${mode:+boot} || exit; fi
            if (( ''${#remote} )); then colmena exec --on "''${(j:,:)remote}" -- nix-smoke || exit; fi
            if (( ''${up[(Ie)$me]} )); then
              if [ -n "$mode" ]; then echo "$me: new generation is the boot default; reboot here, then nix-smoke"; else nix-smoke; fi
            fi
          ) || return
          if [ -n "$bumped" ]; then
            git -C $f push -q || echo "$f: core bump deployed and committed, push failed: git -C $f push"
          fi
        }
      '';

      shellAliases = {
        nd = "zellij delete-session '${name}' --force";
      }
      # Rebuild this host (regenerates docs/TREE.md, stages everything). nh builds as you, shows the
      # closure diff, sudo only to activate; sudo -v asks up front (5 min cache).
      # nstest: same, but against the local nix-core checkout instead of the locked core (test before nsc).
      // lib.optionalAttrs (config.home.username == user) {
        ns = "sudo -v && cd ${flakePath} && ${tree} && git add -A && nh os switch . -H ${name} && cd -";
        nstest = "sudo -v && cd ${flakePath} && ${tree} && git add -A && git -C ${corePath} add -A && nh os switch . -H ${name} --override-input core ${corePath} && cd -";
        lh = "lazygit -p ${flakePath}";
        ca = "cd ${flakePath} && colmena apply";
        co = "cd ${flakePath} && colmena apply --on";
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
