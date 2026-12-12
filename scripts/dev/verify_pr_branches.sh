#!/usr/bin/env bash
# Check the PR branches: PR-1 builds alone; PR-1 + PR-2 build together and pass a smoke test on QNX
# Usage: verify_pr_branches.sh <local clone of the fork> <evidence directory>
set -euo pipefail
FORK="${1:?fork clone path}"; EVID="${2:?evidence directory}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../common.sh
source "$REPO_ROOT/scripts/common.sh"
load_sdp
W="$(mktemp -d /tmp/prcheck.XXXX)"
git clone -q "$FORK" "$W/btop"
cd "$W/btop"
git config user.name prcheck; git config user.email prcheck@localhost

build() {
  make clean >/dev/null 2>&1 || true
  if make -j"$(nproc)" PLATFORM=qnx CXX=ntox86_64-g++ ARCH=x86_64 STRIP=true > "$W/build.log" 2>&1 && [ -f bin/btop ]; then
    echo "[PASS] build $1: $(sha256sum bin/btop | cut -c1-16)"
  else
    echo "[FAIL] build $1"; grep -m5 -E 'error' "$W/build.log"; return 1
  fi
}

git checkout -q origin/qnx-fix-build-sdp800
build "PR-1 (qnx-fix-build-sdp800)"

git checkout -q -b combo origin/qnx-fix-build-sdp800
git cherry-pick origin/qnx-fix-proc-state-elapsed >/dev/null
build "PR-1 + PR-2"
BTOP_BIN="$W/btop/bin/btop" EVID_DIR="$EVID" "$REPO_ROOT/scripts/deploy_run.sh" 8 pr_combo | tail -2
echo "[INFO] work directory $W (temporary)"
