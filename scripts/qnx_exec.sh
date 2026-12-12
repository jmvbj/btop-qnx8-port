#!/usr/bin/env bash
# Copy a local script to /tmp on the QNX VM and run it. Usage: qnx_exec.sh <local script> [args...]
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
[ $# -ge 1 ] || { echo "usage: $0 <script> [args...]" >&2; exit 2; }
src="$1"; shift
[ -f "$src" ] || { echo "[ERROR] script not found: $src" >&2; exit 1; }
remote="/tmp/$(basename "$src")"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
sed 's/\r$//' "$src" > "$tmp"
qnx_scp "$tmp" "root@127.0.0.1:$remote" || { echo "[ERROR] scp failed" >&2; exit 1; }
qnx_ssh "sh $remote $*"
