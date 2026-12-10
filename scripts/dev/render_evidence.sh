#!/usr/bin/env bash
# 把 docs/evidence/<TAG>_tty_raw.txt 渲染为 <TAG>_screen.txt
# 用法：render_evidence.sh <TAG> [cols] [rows]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="${1:-baseline}"; COLS="${2:-160}"; ROWS="${3:-45}"
python3 -c 'import pyte' 2>/dev/null || { echo "[ERROR] 缺少 python3-pyte，请 apt-get install python3-pyte" >&2; exit 1; }
python3 "$REPO_ROOT/scripts/render_tty.py" "$REPO_ROOT/docs/evidence/${TAG}_tty_raw.txt" "$REPO_ROOT/docs/evidence/${TAG}_screen.txt" "$COLS" "$ROWS"
