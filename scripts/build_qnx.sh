#!/usr/bin/env bash
# One-shot build of btop-qnx8-port:
#   clone qnx-ports/btop at a pinned commit -> copy qnx_ext/ -> apply patches/*.patch in order -> cross-compile
# Usage:
#   ./scripts/build_qnx.sh                  # all patches
#   PATCH_LIMIT=0002 ./scripts/build_qnx.sh # only up to 0002: the official port with the two fixes
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

BASE_REPO="${BASE_REPO:-https://github.com/qnx-ports/btop.git}"
BASE_COMMIT="${BASE_COMMIT:-6aaf30bcdb6b7f0e156758bbdc40df9b11ab3a3e}"   # qnx-ports/btop branch qnx-1.4.6
WORK="${WORK:-$REPO_ROOT/build_work/btop}"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/dist}"
PATCH_LIMIT="${PATCH_LIMIT:-9999}"
JOBS="${JOBS:-$(nproc)}"

load_sdp
command -v ntox86_64-g++ >/dev/null || { echo "[ERROR] ntox86_64-g++ not found" >&2; exit 1; }
echo "[INFO] compiler: $(ntox86_64-g++ --version | head -1)"

# 1) Get the official baseline at the pinned commit and reset the work tree
if [ ! -d "$WORK/.git" ]; then
  mkdir -p "$(dirname "$WORK")"
  git clone --filter=blob:none --no-checkout "$BASE_REPO" "$WORK"
fi
git -C "$WORK" fetch -q origin "$BASE_COMMIT" 2>/dev/null || git -C "$WORK" fetch -q origin
git -C "$WORK" checkout -q -f --detach "$BASE_COMMIT"
git -C "$WORK" clean -q -fd -e obj -e bin
echo "[INFO] baseline: $BASE_REPO @ $(git -C "$WORK" rev-parse --short HEAD)"

# 2) Copy the new sources (not when stopping at 0002: that is the fixes-only baseline)
if [[ ! "$PATCH_LIMIT" < "0003" ]] && [ -d "$REPO_ROOT/qnx_ext" ] && compgen -G "$REPO_ROOT/qnx_ext/*" >/dev/null; then
  cp "$REPO_ROOT"/qnx_ext/* "$WORK/src/qnx/"
  echo "[INFO] copied qnx_ext/: $(ls "$REPO_ROOT/qnx_ext" | tr '\n' ' ')"
fi

# 3) Apply the patches in order
shopt -s nullglob
for p in "$REPO_ROOT"/patches/*.patch; do
  num="$(basename "$p" | cut -d- -f1)"
  if [[ "$num" > "$PATCH_LIMIT" ]]; then continue; fi
  git -C "$WORK" apply --check "$p" || { echo "[ERROR] patch does not apply cleanly: $(basename "$p")" >&2; exit 1; }
  git -C "$WORK" apply "$p"
  echo "[INFO] applied $(basename "$p")"
done

# 4) Cross-compile
make -C "$WORK" -j"$JOBS" PLATFORM=qnx CXX=ntox86_64-g++ ARCH=x86_64 STRIP=true 2>&1 | tail -15
[ -f "$WORK/bin/btop" ] || { echo "[ERROR] build failed, no bin/btop" >&2; exit 1; }

mkdir -p "$OUT_DIR"
cp "$WORK/bin/btop" "$OUT_DIR/btop"
echo "[SUCCESS] output:"
ls -la "$OUT_DIR/btop"
file "$OUT_DIR/btop"
