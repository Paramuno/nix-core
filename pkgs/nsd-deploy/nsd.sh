# shellcheck shell=bash
# Deploy hosts of this repo directly and, on personal hosts, lab hosts through the lab's deploy host.
# Settings come from the HM module apps/nsd.nix: NSD_FLAKE NSD_CORE NSD_GROUP NSD_EDITS_CORE
# and, where another repo's hosts are driven from here, NSD_LAB_FLAKE NSD_LAB_GROUP NSD_LAB_VIA.
set -euo pipefail

me=$(uname -n)

usage() {
  local groups=$NSD_GROUP
  [ -z "${NSD_LAB_FLAKE:-}" ] || groups+=" | $NSD_LAB_GROUP"
  cat <<USAGE
nsd [bump] <hosts> [reboot] [-m msg]   deploy; hosts that are off are skipped
nsd status [hosts]                     what each host runs, and whether it needs a reboot
nsd rollback <host>                    previous generation, now

hosts:  names, @tags (this repo's) or $groups (every host), separated by commas or spaces
bump    update flake.lock first (a new nix-core only if its CI passed; NSD_NO_CI=1 skips that)
reboot  for a new driver or kernel: hosts reboot into it, this one only gets it as boot default
-m      commit message for uncommitted lab edits (asked for otherwise)
USAGE
}
die() {
  echo "nsd: $*" >&2
  exit 1
}
join() {
  local IFS=,
  echo "$*"
}

# name<TAB>user<TAB>address<TAB>tags, one deployable host per line
targets() {
  nix eval --json "$1#deployTargets" |
    jq -r 'to_entries[] | [.key, .value.targetUser, .value.targetHost, (.value.tags | join(","))] | @tsv'
}

own_table='' lab_table=''
own=() lab=() # selected host names
load_lab() {
  [ -z "$lab_table" ] || return 0
  [ -d "$NSD_LAB_FLAKE" ] || die "no $NSD_LAB_GROUP checkout at $NSD_LAB_FLAKE"
  lab_table=$(targets "$NSD_LAB_FLAKE") || die "can't read the hosts of $NSD_LAB_FLAKE"
}
add_own() { [[ " ${own[*]} " == *" $1 "* ]] || own+=("$1"); }
add_lab() { [[ " ${lab[*]} " == *" $1 "* ]] || lab+=("$1"); }

# Every selector must match, so a typo stops here and not after half a deploy
resolve() {
  local sel h tags found names
  own_table=$(targets "$NSD_FLAKE") || die "can't read the hosts of $NSD_FLAKE"
  for sel in "$@"; do
    found=''
    while IFS=$'\t' read -r h _ _ tags; do
      if [ "$sel" = "$NSD_GROUP" ] || [ "$sel" = "$h" ] || [[ $sel == @?* && ",$tags," == *",${sel#@},"* ]]; then
        add_own "$h"
        found=1
      fi
    done <<<"$own_table"
    if [ -z "$found" ] && [ -n "${NSD_LAB_FLAKE:-}" ] && [[ $sel != @* ]]; then
      load_lab
      while IFS=$'\t' read -r h _; do
        if [ "$sel" = "$NSD_LAB_GROUP" ] || [ "$sel" = "$h" ]; then
          add_lab "$h"
          found=1
        fi
      done <<<"$lab_table"
    fi
    if [ -z "$found" ]; then
      names=$(cut -f1 <<<"$own_table"$'\n'"$lab_table" | xargs)
      die "no host matches '$sel' (known: $names; frozen hosts can't be deployed)"
    fi
  done
}
# "lab cc3" would deploy all of the lab: refuse instead of guessing
check_overlap() {
  local a g
  for g in "$NSD_GROUP" "${NSD_LAB_GROUP:-}"; do
    [ -n "$g" ] && [[ " $* " == *" $g "* ]] || continue
    for a in "$@"; do
      [ "$a" != "$g" ] || continue
      if { [ "$g" = "$NSD_GROUP" ] && [[ $'\n'$own_table == *$'\n'"$a"$'\t'* || $a == @* ]]; } ||
        { [ "$g" != "$NSD_GROUP" ] && [[ $'\n'$lab_table == *$'\n'"$a"$'\t'* ]]; }; then
        die "'$g' already includes '$a': name one or the other"
      fi
    done
  done
}

# Update every input of <repo> that flake.nix doesn't pin. Leaves flake.lock modified; restores it
# when it brings a new core whose CI didn't pass.
bump_lock() {
  local f=$1 repo rev st i
  nix flake update --flake "$f" || return 1
  if git -C "$f" diff --quiet flake.lock; then
    echo "$f: flake.lock already current"
    return 0
  fi
  # github: inputs lock owner/repo; git+https: inputs only a url
  read -r repo rev < <(jq -r '.nodes.core.locked |
    "\(if .owner then "\(.owner)/\(.repo)" else .url | sub(".*github\\.com/"; "") | sub("(\\.git)?$"; "") end) \(.rev)"' "$f/flake.lock")
  [ "$rev" != "$(git -C "$f" show HEAD:flake.lock | jq -r .nodes.core.locked.rev)" ] || return 0
  [ -z "${NSD_NO_CI:-}" ] || return 0
  for ((i = 1; ; i++)); do
    st=$(curl -fsS "https://api.github.com/repos/$repo/actions/workflows/check.yml/runs?head_sha=$rev&per_page=1" |
      jq -r '.workflow_runs[0] | "\(.status) \(.conclusion)"') || st=''
    [ "$st" != "completed success" ] || return 0
    if [[ -z $st || $st == completed* || $i -ge 40 ]]; then
      git -C "$f" checkout -q flake.lock
      echo "nsd: core ${rev:0:7} CI: ${st:-no answer ($repo)}, not bumping (NSD_NO_CI=1 to override)" >&2
      return 1
    fi
    echo "core CI ${rev:0:7}: $st, waiting..."
    sleep 15
  done
}

# Commit the new flake.lock, naming the inputs that moved: "bump: core, nix-claude-code"
commit_bump() {
  local f=$1 names
  names=$(jq -r --slurpfile old <(git -C "$f" show HEAD:flake.lock) '
    .nodes as $n | $old[0].nodes as $o
    | [.nodes.root.inputs | to_entries[] | select(.value | type == "string")
       | select($n[.value].locked != $o[$o.root.inputs[.key] // ""].locked) | .key]
    | join(", ")' "$f/flake.lock")
  git -C "$f" commit -qm "bump: ${names:-flake.lock}" flake.lock
}

# This repo's hosts: pull, smoke-test here, build all before touching any, apply, smoke-test there
deploy_own() {
  local f=$NSD_FLAKE h user addr here='' up=() down=() remote=()
  git -C "$f" pull -q --ff-only || die "$f: can't fast-forward, sync it by hand"
  git -C "$NSD_CORE" pull -q --ff-only 2>/dev/null || echo "nix-core checkout not pulled (local changes?)"
  if [ -n "$bump" ]; then
    bump_lock "$f" || exit 1
    git -C "$f" diff --quiet flake.lock || commit_bump "$f" || exit 1
  fi
  while IFS=$'\t' read -r h user addr _; do
    [[ " ${own[*]} " == *" $h "* ]] || continue
    if [ "$h" = "$me" ]; then
      up+=("$h") here=1
    elif timeout 15 ssh -n -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$user@$addr" true 2>/dev/null; then
      up+=("$h") remote+=("$h")
    else
      down+=("$h")
    fi
  done <<<"$own_table"
  [ ${#down[@]} -eq 0 ] || echo "skipped, no SSH answer (off, or Tailscale SSH wants a browser check): ${down[*]}"
  [ ${#up[@]} -gt 0 ] || die "none of these hosts is reachable: ${own[*]}"

  nix-smoke || exit 1
  cd "$f" || exit 1
  colmena build --on "$(join "${up[@]}")" || exit 1
  # apply only uses SSH: this host goes through apply-local
  if [ ${#remote[@]} -gt 0 ]; then
    colmena apply ${reboot:+--reboot} --on "$(join "${remote[@]}")" || exit 1
  fi
  if [ -n "$here" ]; then
    colmena apply-local --sudo ${reboot:+boot} || exit 1
  fi
  if [ ${#remote[@]} -gt 0 ]; then
    colmena exec --on "$(join "${remote[@]}")" -- nix-smoke || exit 1
  fi
  if [ -n "$here" ]; then
    if [ -n "$reboot" ]; then
      echo "$me: new generation is the boot default; reboot here, then nix-smoke"
    else
      nix-smoke || exit 1
    fi
  fi
  # A bump is pushed once deployed, including one left over from a failed run
  if [[ $(git log -1 --format=%s) == bump:* ]] && [ "$(git rev-list --count '@{u}..HEAD')" -gt 0 ]; then
    git push -q || echo "bump deployed and committed, push failed: git -C $f push"
  fi
}

# Run nsd on the lab's deploy host. zsh -ic: the login environment (ssh-agent) and older nsd versions.
# Host names come from resolve, never from raw arguments.
on_lab() { ssh -t "$NSD_LAB_VIA" "zsh -ic 'nsd $*'"; }

# Undo a pushed bump, unless the repo needs it to evaluate
revert_bump() {
  local f=$1 rev=$2 a=''
  echo "The bump is already on $NSD_LAB_GROUP's main: hosts that upgrade themselves will pick it up."
  read -rp "Revert it there? Hosts already deployed keep running it. [y/N] " a || true
  [[ $a == [yY]* ]] || {
    echo "kept; undo later: git -C $f revert ${rev:0:7} && git -C $f push"
    return 0
  }
  if ! { git -C "$f" pull -q --rebase origin main && git -C "$f" revert --no-edit "$rev" >/dev/null; }; then
    echo "revert failed, sort it out in $f"
    return 0
  fi
  if nix flake check --no-build "$f"; then
    if git -C "$f" push -q origin main; then echo "reverted on main"; else echo "reverted here, push failed: git -C $f push"; fi
  else
    git -C "$f" reset -q --keep HEAD~1
    echo "not reverted: without the bump the repo no longer evaluates"
  fi
}

# Lab hosts: commit and push here, the lab's deploy host (its tailnet, its keys) pulls and deploys
deploy_lab() {
  local f=$NSD_LAB_FLAKE bumped='' rc=0
  [ "$(git -C "$f" branch --show-current)" = main ] || die "$f: not on main, sort it out by hand"
  ssh -o ConnectTimeout=10 "$NSD_LAB_VIA" true || die "$NSD_LAB_VIA doesn't answer: nothing pushed or deployed"
  if [ -n "$(git -C "$f" status --porcelain)" ]; then
    git -C "$f" status --short
    [ -n "$msg" ] || read -rp "$NSD_LAB_GROUP commit: " msg || true
    [ -n "$msg" ] || die "empty message, nothing committed in $f"
    git -C "$f" add -A
    git -C "$f" commit -qm "$msg" || die "commit failed in $f"
  fi
  git -C "$f" pull -q --rebase origin main || die "$f: rebase onto origin/main failed, resolve it by hand"
  if [ -n "$bump" ]; then bump_lock "$f" || exit 1; fi
  if ! nix flake check --no-build "$f"; then
    git -C "$f" checkout -q flake.lock
    die "check failed: nothing pushed or deployed (your commits are kept in $f)"
  fi
  if ! git -C "$f" diff --quiet flake.lock; then
    commit_bump "$f" || die "commit failed in $f"
    bumped=$(git -C "$f" rev-parse HEAD)
  fi
  git -C "$f" push -q origin main || die "push failed, nothing deployed (commits kept in $f)"
  on_lab "$(join "${lab[@]}")${reboot:+ reboot}" || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "nsd: $NSD_LAB_GROUP deploy failed (exit $rc)" >&2
    [ -z "$bumped" ] || revert_bump "$f" "$bumped"
    exit "$rc"
  fi
}

# Runs on the target: configuration revision, then whether what boots next needs a reboot
# shellcheck disable=SC2016 # expanded on the target
probe='r=$(nixos-version --configuration-revision 2>/dev/null) || r=unknown
p=/nix/var/nix/profiles/system n=current
[ "$(readlink -f $p)" = "$(readlink -f /run/current-system)" ] || n=reboot
for f in kernel initrd kernel-modules; do
  [ "$(readlink $p/$f)" = "$(readlink /run/booted-system/$f)" ] || n=reboot
done
echo "$r $n"'

status_one() {
  local h=$1 dest=$2 out rev need behind=''
  if [ "$h" = "$me" ]; then
    out=$(bash -c "$probe") || out=''
  else
    out=$(timeout 20 ssh -n -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$dest" "$probe" 2>/dev/null) || out=''
  fi
  if [ -z "$out" ]; then
    printf '%-8s off or unreachable\n' "$h"
    return 0
  fi
  read -r rev need <<<"$out"
  if [ "$rev" != unknown ]; then
    behind=$(git -C "$NSD_FLAKE" rev-list --count "${rev%-dirty}..origin/main" 2>/dev/null) || behind='?'
    case $behind in
    0) behind='up to date' ;;
    '?') behind='not in this checkout' ;;
    *) behind="$behind behind main" ;;
    esac
    [[ $rev != *-dirty ]] || behind+=', uncommitted edits'
    rev=${rev:0:7}
  fi
  [ "$need" = reboot ] && need='reboot pending' || need=''
  printf '%-8s %-8s %-32s %s\n' "$h" "$rev" "$behind" "$need"
}
status() {
  local h user addr rc=0
  if [ ${#own[@]} -gt 0 ]; then
    git -C "$NSD_FLAKE" fetch -q origin main || echo "$NSD_FLAKE: fetch failed, comparing with the last known main"
    while IFS=$'\t' read -r h user addr _; do
      [[ " ${own[*]} " != *" $h "* ]] || status_one "$h" "$user@$addr" &
    done <<<"$own_table"
    wait
  fi
  if [ ${#lab[@]} -gt 0 ]; then
    on_lab "status $(join "${lab[@]}")" || rc=$?
    [ "$rc" -eq 0 ] || die "no status from $NSD_LAB_VIA (off, or its nsd is older than \`status\`)"
  fi
}

rollback() {
  local h=${own[0]:-} user addr
  [ $((${#own[@]} + ${#lab[@]})) -eq 1 ] || die "rollback takes one host"
  if [ ${#lab[@]} -eq 1 ]; then
    on_lab "rollback ${lab[0]}"
  elif [ "$h" = "$me" ]; then
    sudo nixos-rebuild switch --rollback && nix-smoke
  else
    IFS=$'\t' read -r _ user addr _ < <(grep "^$h"$'\t' <<<"$own_table")
    ssh -t "$user@$addr" "nixos-rebuild switch --rollback && nix-smoke"
  fi
}

cmd=deploy bump='' reboot='' msg='' sels=()
case ${1:-} in
status | rollback)
  cmd=$1
  shift
  ;;
'' | -h | --help | help)
  usage
  exit 0
  ;;
esac
while [ $# -gt 0 ]; do
  case $1 in
  bump) bump=1 ;;
  reboot) reboot=1 ;;
  -m)
    [ -n "${2:-}" ] || die "-m needs a message"
    msg=$2
    shift
    ;;
  *[!a-z0-9,@-]* | -*) die "unknown argument '$1' (nsd help)" ;;
  *)
    IFS=, read -ra part <<<"$1"
    for p in "${part[@]}"; do [ -z "$p" ] || sels+=("$p"); done
    ;;
  esac
  shift
done
if [ "$cmd" != deploy ] && [ -n "$bump$reboot$msg" ]; then die "$cmd only takes hosts"; fi
if [ ${#sels[@]} -eq 0 ]; then
  [ "$cmd" = status ] || die "which hosts? (nsd help)"
  sels=("$NSD_GROUP")
  [ -z "${NSD_LAB_FLAKE:-}" ] || sels+=("$NSD_LAB_GROUP")
fi
if [ -n "$bump" ] && [ "$NSD_EDITS_CORE" != true ]; then
  die "core is pull-only here, bump from a personal host"
fi
resolve "${sels[@]}"
check_overlap "${sels[@]}"

case $cmd in
status) status ;;
rollback) rollback ;;
deploy)
  if [ -n "$msg" ] && [ ${#lab[@]} -eq 0 ]; then die "-m is only for lab edits; commit this repo yourself first"; fi
  # Subshell: deploy_own changes directory; if it fails the lab isn't touched
  if [ ${#own[@]} -gt 0 ]; then (deploy_own) || exit 1; fi
  if [ ${#lab[@]} -gt 0 ]; then deploy_lab; fi
  ;;
esac
