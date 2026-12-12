#!/usr/bin/env bash
# Render docs/evidence/<tag>_tty_raw.txt as a color PNG: docs/screenshots/<tag>.png
# Usage: render_screenshots.sh [tag...] (default: all demo scenarios)
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tags=("$@")
[ ${#tags[@]} -gt 0 ] || tags=(baseline final_threads_mc_burner final_detail_ipc_client final_threads_ipc_server final_cores final_rtsafe)
mkdir -p "$REPO_ROOT/docs/screenshots"
for t in "${tags[@]}"; do
  python3 "$REPO_ROOT/scripts/render_png.py" "$REPO_ROOT/docs/evidence/${t}_tty_raw.txt" "$REPO_ROOT/docs/screenshots/${t}.png" "${COLS:-160}" "${ROWS:-45}" "${FONT_SIZE:-15}"
done
