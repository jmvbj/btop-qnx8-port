#!/usr/bin/env bash
# 开发辅助：同步 Windows 仓库 -> WSL，重新生成指定补丁，构建，并把补丁回写到 Windows 仓库
# 用法：regen_build.sh <Windows 仓库在 WSL 中的路径> [补丁编号...]
# 构建失败或产物未更新时退出码非 0（不再被旧产物掩盖）
set -euo pipefail
SRC="${1:?Windows 仓库路径}"; shift
DST="$HOME/btop-qnx8-port"
bash "$SRC/scripts/dev/sync_to_wsl.sh" "$SRC" "$DST" >/dev/null
find "$DST/qnx_ext" "$DST/demo" -type f -exec sed -i '1s/^\xEF\xBB\xBF//; s/\r$//' {} +
cd "$DST"
for n in "$@"; do python3 scripts/dev/make_patch.py "$n"; done

stamp="$(mktemp)"; log="$(mktemp)"
trap 'rm -f "$stamp" "$log"' EXIT
if ! ./scripts/build_qnx.sh > "$log" 2>&1; then
  echo "[ERROR] build_qnx.sh 失败，日志末尾：" >&2
  grep -E -A4 'error' "$log" | head -40 >&2 || tail -30 "$log" >&2
  exit 1
fi
if [ ! "dist/btop" -nt "$stamp" ] && [ ! "dist/btop" -ef "$stamp" ]; then
  # -nt 精度为秒，兜底再比较一次修改时间
  [ "$(stat -c %Y dist/btop)" -ge "$(stat -c %Y "$stamp")" ] || { echo "[ERROR] dist/btop 未更新" >&2; exit 1; }
fi
grep -E 'warning:|已应用|SUCCESS' "$log" || true
cp patches/*.patch "$SRC/patches/"
echo "[OK] 构建成功，补丁已回写: $(ls patches | tr '\n' ' ')"
