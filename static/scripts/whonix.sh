# whonix: Whonix VMs in qemu:///session. Gateway starts first; `down` asks both VMs at once (each shows
# LXQt's leave dialog in its window). Workstation snapshots are taken shut off; `snap` keeps the newest $KEEP.
GW=Whonix-Gateway
WS=Whonix-Workstation
KEEP=2

v() { virsh -q -c qemu:///session "$@"; }
state() { v domstate "$1"; }
start() { [ "$(state "$1")" = running ] || v start "$1"; }
running() { v list --name | grep -x -e "$GW" -e "$WS" || true; }
console() {
  if [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]; then
    virt-manager --connect qemu:///session --show-domain-console "$1"
  else
    echo "no display; from another host: virt-manager -c 'qemu+ssh://$(id -un)@$HOSTNAME/session'"
  fi
}
ws_off() {
  [ "$(state "$WS")" = "shut off" ] || {
    echo "$WS is running: whonix down" >&2
    exit 1
  }
}

case "${1:-}" in
up)
  start "$GW"
  start "$WS"
  console "$WS"
  ;;
down)
  mapfile -t on < <(running)
  for d in "${on[@]}"; do
    console "$d"
    v shutdown "$d"
  done
  [ ${#on[@]} -gt 0 ] && echo "click Shut Down in: ${on[*]}"
  for _ in $(seq 90); do
    [ -z "$(running)" ] && exit 0
    sleep 2
  done
  echo "still running after 3 min: $(running | xargs)" >&2
  exit 1
  ;;
0) console "$GW" ;;
1) console "$WS" ;;
snap)
  ws_off
  v snapshot-create-as "$WS" "clean-$(date +%F-%H%M)" "known good" && echo "snapshot: $(v snapshot-current --name "$WS")"
  v snapshot-list "$WS" --name | sed -n '/^clean-/p' | sort | head -n -"$KEEP" |
    while read -r s; do v snapshot-delete "$WS" "$s"; done
  ;;
snaps) v snapshot-list "$WS" ;;
revert)
  ws_off
  v snapshot-revert "$WS" "${2:---current}" # newest unless a name is given
  ;;
*)
  echo "usage: whonix up | down | 0 (gateway) | 1 (workstation) | snap | snaps | revert [name]" >&2
  exit 1
  ;;
esac
