#!/usr/bin/env bash
# 用当前 dist/btop 重跑全部演示场景，生成文本截图证据（docs/evidence/final_*）
# 前提：QEMU 已启动（run_qemu.sh start），演示靶子已部署（deploy_demo.sh start）
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
rc=0
run() { # 标签 秒数 场景 [btop 参数]
  local tag="$1" secs="$2" keys="$3"; shift 3
  COLS="${COLS:-160}" ROWS="${ROWS:-45}" KEYS_FILE="$REPO_ROOT/scripts/scenarios/$keys.keys" \
    "$REPO_ROOT/scripts/deploy_run.sh" "$secs" "$tag" "$@" | tail -1 || rc=1
}
"$REPO_ROOT/scripts/deploy_demo.sh" status > "$REPO_ROOT/docs/evidence/final_pidin_reference.txt" 2>&1
run final_threads_mc_burner 14 threads_mc_burner
run final_detail_ipc_client 12 detail_ipc_client
run final_threads_ipc_server 14 detail_ipc_server
run final_cores 10 cores
run final_rtsafe 14 threads_btop_self --rt-safe
# 80x24 小终端：列与条目必须收缩，不得越界
COLS=80 ROWS=24 run final_small_threads 14 small_threads
COLS=80 ROWS=24 run final_small_cores 14 small_terminal
exit $rc
