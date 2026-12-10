#!/usr/bin/env bash
# 任务 5.2：在全新目录克隆公开仓库并一键构建，验证可复现
# 用法：clean_clone_build.sh <新目录（必须不存在）> [仓库 URL]
set -euo pipefail
D="${1:?新目录}"; URL="${2:-https://github.com/jmvbj/btop-qnx8-port.git}"
[ ! -e "$D" ] || { echo "[ERROR] $D 已存在，请换一个目录" >&2; exit 1; }
git clone -q "$URL" "$D"
cd "$D"
echo "[INFO] 提交: $(git log --oneline -1)"
python3 scripts/check_patches.py | tail -1
./scripts/build_qnx.sh 2>&1 | tail -3
./scripts/build_demo.sh | tail -1
sha256sum dist/btop
echo "[OK] 干净目录构建成功: $D"
