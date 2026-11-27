#!/usr/bin/env bash
# Recover the Icomera captive portal (FlixTrain) when onboard UDP/53 is dead.
# Usage: sudo ./flixtrain-connect.sh [portal-hostname]
set -euo pipefail

PORTAL="${1:-flixtrain.on.icomera.com}"
STATE=/run/flixtrain-portal.state

die() {
  printf '\e[31m!!\e[0m %s\n' "$*" >&2
  exit 1
}
ok() { printf '\e[32m==\e[0m %s\n' "$*"; }
inf() { printf '\e[34m--\e[0m %s\n' "$*"; }

[[ $EUID -eq 0 ]] || die "run with sudo"

# connect: never break the symlink while tailscale is up
if tailscale status >/dev/null 2>&1; then
  echo "!! tailscale up — using resolvectl only, refusing resolv.conf fallback"
  RESOLVCONF_FALLBACK=0
fi

IFACE=$(ip route show default | awk '{print $5; exit}')
GW=$(ip route show default | awk '{print $3; exit}')
[[ -n ${IFACE:-} && -n ${GW:-} ]] || die "no default route - associate with the Wi-Fi first"
inf "iface=$IFACE gw=$GW portal=$PORTAL"

# 1. Self-inflicted failure #1: stale hosts entries hijack the portal hostname.
if grep -qiE 'icomera|ombord' /etc/hosts; then
  die "/etc/hosts has icomera/ombord entries - run flixtrain-cleanup.sh first"
fi

ping -c1 -W2 "$GW" >/dev/null 2>&1 || die "gateway unreachable (L3 down) - ask crew to reboot the unit"
ok "gateway reachable"

# 2. Classify the DNS failure. Probe the portal name: pre-auth it is the only
#    thing inside the walled garden that is guaranteed to resolve.
probe() { dig +short +time=3 +tries=1 "$@" @"$GW" "$PORTAL" 2>/dev/null | grep -qE '^[0-9]+\.'; }
udp=0
tcp=0
probe && udp=1
probe +tcp && tcp=1
inf "udp53=$udp tcp53=$tcp"

if ((udp == 0 && tcp == 0)); then
  die "forwarder is down on both transports - nothing to fix client-side, ask crew"
fi

if ((udp == 0)); then
  inf "UDP/53 broken, forcing TCP"
  resolvectl dns "$IFACE" "$GW"
  resolvectl default-route "$IFACE" yes
  resolvectl flush-caches

  # resolved falls back to TCP on timeout; if it does not, bypass the stub.
  if ! getent hosts "$PORTAL" >/dev/null 2>&1; then
    inf "stub resolver still failing - bypassing with use-vc"
    if [[ -L /etc/resolv.conf ]]; then
      readlink /etc/resolv.conf >"$STATE"
      rm -f /etc/resolv.conf
    fi
    printf 'nameserver %s\noptions use-vc\n' "$GW" >/etc/resolv.conf
  fi
fi

getent hosts "$PORTAL" >/dev/null 2>&1 || die "cannot resolve $PORTAL - portal hostname may have changed"
ok "resolves: $(getent hosts "$PORTAL" | awk '{print $1; exit}')"

# 3. Fetch the portal. It is cloud-hosted with a valid cert, so https is correct
#    here - the pre-auth 403 only applies to the gateway's own MITM vhost.
URL=$(curl -sSL -o /dev/null -w '%{url_effective}' --max-time 15 "https://$PORTAL/" 2>/dev/null) ||
  die "portal unreachable - walled garden may not be open yet, retry in 30s"

ok "portal is up"
echo
echo "  Open this in Firefox, then accept the terms:"
echo "    $URL"
echo
echo "  If Firefox stalls: about:config -> network.trr.mode=5,"
echo "  dom.security.https_only_mode=false, then clear cache at about:networking#dns"
echo
echo "  After the ride: sudo ./flixtrain-cleanup.sh"
