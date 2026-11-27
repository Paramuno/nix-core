#!/usr/bin/env bash
# Fail on app runtime state and personal media paths; --strict (nix-core: public, feeds every host) also
# on /home/<name>/ paths, personal email addresses and tailnet names. Public file: patterns only, never
# literal personal strings; prints file names, never matches. Runs on git-tracked files (pre-commit) or
# the whole tree (flake check). Usage: privacy-check.sh [--strict] [dir]
# (Bracketed chars keep the patterns from matching this file.)
set -euo pipefail
strict=()
if [ "${1:-}" = --strict ]; then
  strict=(-e '/hom[e]/[a-z_][a-z0-9_-]*/' -e '[A-Za-z0-9._%+-]+@(gmail|googlemail|yahoo|hotmail|outlook|proton|protonmail|icloud|gmx|web)\.' -e 'tail[0-9a-f]{6}\.ts\.ne[t]')
  shift
fi
cd "${1:-.}"
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  files() { git ls-files -z; }
else
  files() { find . -type f -print0; }
fi
state='(^|/)(vlc-qt-interface\.conf|vifminfo[^/]*|recently-used\.xbel|[^/]*_history|repomix-output[^/]*)$'
bad=$(
  files | grep -zE "$state" | tr '\0' '\n' || true
  files | xargs -0 -r grep -lsIE -e '/run/medi[a]/[^/[:space:]]+/[^[:space:]]' -e '^\[RecentsMR[L]\]' -e 'filedialog-pat[h]' \
    "${strict[@]}" || true
)
bad=$(sort -u <<<"$bad")
[ -z "$bad" ] || {
  printf 'privacy-check: runtime state or personal paths in:\n%s\n' "$bad" >&2
  exit 1
}
