# whonix: Whonix VMs in qemu:///session. Gateway starts first and stops last; Workstation snapshots are
# taken while it's shut off, and `snap` keeps the newest $KEEP.
GW=Whonix-Gateway
WS=Whonix-Workstation
KEEP=2

v() { virsh -q -c qemu:///session "$@"; }
state() { v domstate "$1"; }
start() { [ "$(state "$1")" = running ] || v start "$1"; }
stop() {
  [ "$(state "$1")" = "shut off" ] && return
  v shutdown "$1"
  echo "$1: waiting for shutdown (confirm its dialog if one opened)"
  for _ in $(seq 60); do
    [ "$(state "$1")" = "shut off" ] && return
    sleep 2
  done
  echo "$1 still running after 2 min" >&2
  return 1
}
console() {
  if [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]; then
    virt-manager --connect qemu:///session --show-domain-console "$1"
  else
    echo "no display; from another host: virt-manager -c 'qemu+ssh://$USER@$(hostname)/session'"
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
  stop "$WS"
  stop "$GW"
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
