#!/usr/bin/env bash
# Revert every change flixtrain-connect.sh made. Idempotent, safe to run twice.
# Usage: sudo ./flixtrain-cleanup.sh
set -euo pipefail

STATE=/run/flixtrain-portal.state

ok() { printf '\e[32m==\e[0m %s\n' "$*"; }
inf() { printf '\e[34m--\e[0m %s\n' "$*"; }

[[ $EUID -eq 0 ]] || {
  echo "run with sudo" >&2
  exit 1
}

# cleanup: verify, don't just restore
readlink -f /etc/resolv.conf
tailscale dns status | grep -qi 'systemd-resolved' ||
  echo "!! tailscale in direct mode — restart tailscaled after fixing symlink"
getent hosts example.com >/dev/null || echo "!! glibc path still broken"

# 1. Restore the resolv.conf symlink if we replaced it.
if [[ -f $STATE ]]; then
  target=$(cat "$STATE")
  rm -f /etc/resolv.conf
  ln -sf "$target" /etc/resolv.conf
  rm -f "$STATE"
  ok "resolv.conf symlink restored -> $target"
elif [[ ! -L /etc/resolv.conf ]]; then
  inf "resolv.conf is a regular file but no state recorded - inspect manually:"
  inf "  ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf"
else
  ok "resolv.conf untouched"
fi

# 2. Drop per-link DNS overrides. Normally cleared on link-down; force it.
for i in /sys/class/net/*; do
  n=${i##*/}
  [[ $n == lo ]] && continue
  resolvectl revert "$n" >/dev/null 2>&1 || true
done
resolvectl flush-caches >/dev/null 2>&1 || true
ok "per-link DNS reverted, caches flushed"

# 3. Strip portal entries from /etc/hosts. These are the single worst thing to
#    leave behind: they silently break the portal on the next ride.
if grep -qiE 'icomera|ombord' /etc/hosts; then
  cp /etc/hosts "/etc/hosts.pre-flixtrain.$(date +%s)"
  sed -i '/icomera\|ombord/d' /etc/hosts
  ok "removed icomera/ombord entries from /etc/hosts"
else
  ok "/etc/hosts clean"
fi

echo
echo "  Manual step - Firefox about:config:"
echo "    network.trr.mode            = 2"
echo "    dom.security.https_only_mode = true"
echo "    network.dns.disablePrefetch  = false"
