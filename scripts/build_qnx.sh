#!/usr/bin/env bash
# btop-qnx8-port 一键构建：
#   克隆官方 qnx-ports/btop 固定提交 -> 复制 qnx_ext/ -> 依次应用 patches/*.patch -> 交叉编译
# 用法：
#   ./scripts/build_qnx.sh                  # 应用全部补丁
#   PATCH_LIMIT=0001 ./scripts/build_qnx.sh # 只应用到 0001（复现基线）
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

BASE_REPO="${BASE_REPO:-https://github.com/qnx-ports/btop.git}"
BASE_COMMIT="${BASE_COMMIT:-6aaf30bcdb6b7f0e156758bbdc40df9b11ab3a3e}"   # qnx-ports/btop 分支 qnx-1.4.6
WORK="${WORK:-$REPO_ROOT/build_work/btop}"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/dist}"
PATCH_LIMIT="${PATCH_LIMIT:-9999}"
JOBS="${JOBS:-$(nproc)}"

load_sdp
command -v ntox86_64-g++ >/dev/null || { echo "[ERROR] 未找到 ntox86_64-g++" >&2; exit 1; }
echo "[INFO] 编译器: $(ntox86_64-g++ --version | head -1)"

# 1) 获取官方基线（固定提交），并把工作区恢复到干净状态
if [ ! -d "$WORK/.git" ]; then
  mkdir -p "$(dirname "$WORK")"
  git clone --filter=blob:none --no-checkout "$BASE_REPO" "$WORK"
fi
git -C "$WORK" fetch -q origin "$BASE_COMMIT" 2>/dev/null || git -C "$WORK" fetch -q origin
git -C "$WORK" checkout -q -f --detach "$BASE_COMMIT"
git -C "$WORK" clean -q -fd -e obj -e bin
echo "[INFO] 基线: $BASE_REPO @ $(git -C "$WORK" rev-parse --short HEAD)"

# 2) 复制新增源文件（只应用到 0002 时为纯修复版基线，不编入 qnx_ext）
if [[ ! "$PATCH_LIMIT" < "0003" ]] && [ -d "$REPO_ROOT/qnx_ext" ] && compgen -G "$REPO_ROOT/qnx_ext/*" >/dev/null; then
  cp "$REPO_ROOT"/qnx_ext/* "$WORK/src/qnx/"
  echo "[INFO] 已复制 qnx_ext/: $(ls "$REPO_ROOT/qnx_ext" | tr '\n' ' ')"
fi

# 3) 依次应用补丁
shopt -s nullglob
for p in "$REPO_ROOT"/patches/*.patch; do
  num="$(basename "$p" | cut -d- -f1)"
  if [[ "$num" > "$PATCH_LIMIT" ]]; then continue; fi
  git -C "$WORK" apply --check "$p" || { echo "[ERROR] 补丁无法干净应用: $(basename "$p")" >&2; exit 1; }
  git -C "$WORK" apply "$p"
  echo "[INFO] 已应用 $(basename "$p")"
done

# 4) 交叉编译
make -C "$WORK" -j"$JOBS" PLATFORM=qnx CXX=ntox86_64-g++ ARCH=x86_64 STRIP=true 2>&1 | tail -15
[ -f "$WORK/bin/btop" ] || { echo "[ERROR] 构建失败，未生成 bin/btop" >&2; exit 1; }

mkdir -p "$OUT_DIR"
cp "$WORK/bin/btop" "$OUT_DIR/btop"
echo "[SUCCESS] 产物:"
ls -la "$OUT_DIR/btop"
file "$OUT_DIR/btop"
