#!/usr/bin/env bash
# Use the lab's Edge0 (cc1 or cc2) from any LAN computer with pi (Linux, macOS, WSL/Git Bash). See ccnix's docs/EDGE0.md.
#   edge0-connect.sh up [cc1|cc2]      install pi if missing, tunnel to that server (default cc2),
#                                      start edge0 if idle, add its pi provider
#   edge0-connect.sh down [cc1|cc2]    close the tunnel (edge0 keeps running for others)
#   edge0-connect.sh status [cc1|cc2]
# Env overrides: EDGE0_HOST (<server>.local; an IP if .local doesn't resolve) EDGE0_USER (alle) PI_VERSION (1.6.0)
# Needs Node.js >= 22.19 (pi's requirement); pi goes to ~/.local via npm, no sudo.
set -euo pipefail

name=${2:-cc2}
case $name in # ports match myModules.ai.edge0Servers in ccnix's base/site.nix
cc1) port=18001 rport=8010 ;; # cc1's JupyterHub holds 8000-8001
cc2) port=18000 rport=8000 ;;
*) echo "unknown server '$name': cc1 or cc2" >&2; exit 2 ;;
esac
host=${EDGE0_HOST:-$name.local}
user=${EDGE0_USER:-alle}
dest="$user@$host"
sock="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/edge0-tunnel-$port.sock"
url="http://localhost:$port/v1"
models="$HOME/.pi/agent/models.json"
pi_version=${PI_VERSION:-1.6.0} # same pin as pkgs/pi-coding-agent.nix

tunnel_up() { ssh -S "$sock" -O check "$dest" 2>/dev/null; }
answering() { curl -fsS --max-time 5 "$url/models" >/dev/null 2>&1; }

ensure_pi() {
  if ! command -v node >/dev/null || ! command -v npm >/dev/null; then
    echo "node/npm not found: install Node.js 22.19+ (nodejs.org or your package manager), then rerun" >&2
    exit 1
  fi
  if ! node -e 'const [a, b] = process.versions.node.split(".").map(Number); process.exit(a > 22 || (a === 22 && b >= 19) ? 0 : 1)'; then
    echo "Node.js $(node -v) is too old for pi: need 22.19+" >&2
    exit 1
  fi
  if command -v pi >/dev/null || [ -x "$HOME/.local/bin/pi" ]; then return; fi
  echo "pi: not found, installing @earendil-works/pi-coding-agent@$pi_version into ~/.local"
  npm install --global --prefix "$HOME/.local" "@earendil-works/pi-coding-agent@$pi_version"
  case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) echo "pi: add ~/.local/bin to PATH (~/.bashrc or ~/.zshrc): export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
  esac
}

add_provider() {
  # ccnix/hm hosts: Home Manager owns the file and already has the edge0-<host> endpoints
  if [ -L "$models" ] && [[ $(readlink "$models") == /nix/store/* ]]; then
    echo "pi: $models is managed by Nix; nothing to add"
    return
  fi
  command -v node >/dev/null || {
    echo "pi: node not found; add the provider by hand (docs/EDGE0.md)" >&2
    return 1
  }
  mkdir -p "$(dirname "$models")"
  MODELS="$models" URL="$url" NAME="$name" node -e '
    const fs = require("fs"), f = process.env.MODELS;
    const old = fs.existsSync(f) ? fs.readFileSync(f, "utf8") : "";
    const j = old ? JSON.parse(old) : {};
    j.providers = j.providers || {};
    j.providers["edge0-" + process.env.NAME] = {
      baseUrl: process.env.URL, api: "openai-completions", apiKey: "none",
      models: [{ id: "edge0_145b", name: `Edge0 145B (${process.env.NAME})`, contextWindow: 131072,
                 supportsTools: true, supportsImages: false }],
    };
    const out = JSON.stringify(j, null, 2) + "\n";
    if (out === old) { console.log(`pi: edge0-${process.env.NAME} provider already present`); process.exit(0); }
    if (old) fs.copyFileSync(f, f + ".bak");
    fs.writeFileSync(f, out);
    console.log(`pi: added edge0-${process.env.NAME} to ` + f + (old ? " (backup: models.json.bak)" : ""));
  '
}

case "${1:-up}" in
up)
  ensure_pi
  if ! tunnel_up; then
    echo "tunnel: localhost:$port → $host:$rport (password of $user)"
    ssh -fNM -S "$sock" -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 \
      -L "$port:localhost:$rport" "$dest"
  fi
  if ! answering; then
    echo "edge0 not running on $host; starting it (1-2 min)"
    ssh -S "$sock" "$dest" edge0 start # reuses the tunnel's login
  fi
  add_provider
  if answering; then echo "ready: pi → /model → Edge0 145B ($name)"; else
    echo "edge0 not answering: $0 status $name; on $host: edge0 status" >&2
    exit 1
  fi
  ;;
down)
  if tunnel_up; then
    ssh -S "$sock" -O exit "$dest" 2>/dev/null
    echo "tunnel closed (edge0 still runs on $host; '$0 stop-server $name' only if nobody needs it)"
  else
    echo "no tunnel"
  fi
  ;;
stop-server)
  ssh "$dest" edge0 stop
  ;;
status)
  command -v pi >/dev/null && echo "pi: $(command -v pi)" || echo "pi: not on PATH"
  tunnel_up && echo "tunnel: up (localhost:$port)" || echo "tunnel: down"
  answering && echo "edge0: answering" || echo "edge0: not reachable"
  ;;
*)
  echo "usage: $0 [up|down|status|stop-server] [cc1|cc2]" >&2
  exit 2
  ;;
esac
