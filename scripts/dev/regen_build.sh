#!/usr/bin/env bash
# Development helper: sync the Windows checkout to WSL, regenerate the given patches, build, and copy the patches back
# Usage: regen_build.sh <Windows checkout as seen from WSL> [patch numbers...]
# Exits non-zero if the build fails or the binary was not updated (a stale binary no longer hides failures)
set -euo pipefail
SRC="${1:?Windows checkout path}"; shift
DST="$HOME/btop-qnx8-port"
bash "$SRC/scripts/dev/sync_to_wsl.sh" "$SRC" "$DST" >/dev/null
find "$DST/qnx_ext" "$DST/demo" -type f -exec sed -i '1s/^\xEF\xBB\xBF//; s/\r$//' {} +
cd "$DST"
for n in "$@"; do python3 scripts/dev/make_patch.py "$n"; done

stamp="$(mktemp)"; log="$(mktemp)"
trap 'rm -f "$stamp" "$log"' EXIT
if ! ./scripts/build_qnx.sh > "$log" 2>&1; then
  echo "[ERROR] build_qnx.sh failed, end of log:" >&2
  grep -E -A4 'error' "$log" | head -40 >&2 || tail -30 "$log" >&2
  exit 1
fi
if [ ! "dist/btop" -nt "$stamp" ] && [ ! "dist/btop" -ef "$stamp" ]; then
  # -nt has one-second resolution; compare modification times as a fallback
  [ "$(stat -c %Y dist/btop)" -ge "$(stat -c %Y "$stamp")" ] || { echo "[ERROR] dist/btop was not updated" >&2; exit 1; }
fi
grep -E 'warning:|applied|SUCCESS' "$log" || true
cp patches/*.patch "$SRC/patches/"
echo "[OK] build succeeded, patches copied back: $(ls patches | tr '\n' ' ')"
