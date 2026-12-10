#!/usr/bin/env bash
# 把本地脚本拷到 QNX 虚拟机 /tmp 并执行。用法：qnx_exec.sh <本地脚本路径> [参数...]
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
[ $# -ge 1 ] || { echo "用法: $0 <脚本> [参数...]" >&2; exit 2; }
src="$1"; shift
[ -f "$src" ] || { echo "[ERROR] 找不到脚本: $src" >&2; exit 1; }
remote="/tmp/$(basename "$src")"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
sed 's/\r$//' "$src" > "$tmp"
qnx_scp "$tmp" "root@127.0.0.1:$remote" || { echo "[ERROR] scp 失败" >&2; exit 1; }
qnx_ssh "sh $remote $*"
