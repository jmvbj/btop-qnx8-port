#!/usr/bin/env bash
# 开发辅助：同步 Windows 仓库 -> WSL，重新生成指定补丁，构建，并把补丁回写到 Windows 仓库
# 用法：regen_build.sh <Windows 仓库在 WSL 中的路径> [补丁编号...]
set -euo pipefail
SRC="${1:?Windows 仓库路径}"; shift
DST="$HOME/btop-qnx8-port"
bash "$SRC/scripts/dev/sync_to_wsl.sh" "$SRC" "$DST" >/dev/null
find "$DST/qnx_ext" "$DST/demo" -type f -exec sed -i '1s/^\xEF\xBB\xBF//; s/\r$//' {} +
cd "$DST"
for n in "$@"; do python3 scripts/dev/make_patch.py "$n"; done
./scripts/build_qnx.sh 2>&1 | grep -E 'error|warning:|已应用|SUCCESS' || true
[ -f dist/btop ] || { echo "[ERROR] 构建失败" >&2; exit 1; }
cp patches/*.patch "$SRC/patches/"
echo "[OK] 补丁已回写: $(ls patches | tr '\n' ' ')"
