#!/usr/bin/env bash
# 任务 2.1：克隆官方 qnx-ports/btop 固定提交并按官方 Makefile 交叉编译（不含我们的补丁）
set -euo pipefail
export HOME=/home/xie
source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
BASE_REPO="https://github.com/qnx-ports/btop.git"
BASE_COMMIT="6aaf30bcdb6b7f0e156758bbdc40df9b11ab3a3e"
WORK="${WORK:-$HOME/btop_work/baseline}"

if [ ! -d "$WORK/.git" ]; then
  mkdir -p "$(dirname "$WORK")"
  git clone --filter=blob:none --no-checkout "$BASE_REPO" "$WORK"
fi
cd "$WORK"
git fetch -q origin "$BASE_COMMIT" 2>/dev/null || git fetch -q origin qnx-1.4.6
git checkout -q --detach "$BASE_COMMIT"
echo "[INFO] 基线提交: $(git rev-parse HEAD)"

# 官方 Makefile：PLATFORM=qnx；交叉编译器使用 QNX 的 g++
# 注意：官方 Makefile 的 QNX 分支未定义 _QNX_SOURCE，导致 isatty/kill/getpid 等 POSIX 声明不可见；
# 这里通过 ADDFLAGS 补上（该修正将作为补丁 0001 提交给上游）。
make clean >/dev/null 2>&1 || true
time make -j"$(nproc)" PLATFORM=qnx CXX=ntox86_64-g++ ARCH=x86_64 STRIP=true ADDFLAGS="-D_QNX_SOURCE" 2>&1 | tail -25
echo "--- 产物 ---"
ls -la bin/
file bin/btop
