#!/usr/bin/env bash
# 开发辅助：把 Windows 侧仓库（/mnt/d/...）同步到 WSL ext4 目录用于快速构建。
# 不删除目标端多余文件（不使用 --delete），保留 build_work/ 与 dist/ 构建缓存。
# 用法：sync_to_wsl.sh <源目录> <目标目录>
set -euo pipefail
SRC="${1:?源目录}"; DST="${2:?目标目录}"
mkdir -p "$DST"
rsync -rlt --exclude '.git/' --exclude 'build_work/' --exclude 'build_work_ref/' --exclude 'dist/' "$SRC"/ "$DST"/
# Windows 编辑器可能写入 CRLF 或 BOM，统一转换
find "$DST/scripts" "$DST/patches" -type f \( -name '*.sh' -o -name '*.py' -o -name '*.patch' \) -exec sed -i '1s/^\xEF\xBB\xBF//; s/\r$//' {} +
[ -d "$DST/qnx_ext" ] && find "$DST/qnx_ext" "$DST/demo" -type f -exec sed -i '1s/^\xEF\xBB\xBF//; s/\r$//' {} + 2>/dev/null || true
chmod +x "$DST"/scripts/*.sh "$DST"/scripts/dev/*.sh
for f in "$DST"/scripts/*.sh "$DST"/scripts/dev/*.sh; do bash -n "$f" || { echo "[ERROR] 语法错误: $f" >&2; exit 1; }; done
echo "[OK] 已同步 $SRC -> $DST，脚本语法检查通过"
