#!/usr/bin/env bash
# Replay all demo scenarios with the current dist/btop and record text screenshots (docs/evidence/final_*)
# Requires: QEMU running (run_qemu.sh start) and the demo programs deployed (deploy_demo.sh start)
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
rc=0
run() { # tag seconds scenario [btop options]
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
# 80x24 terminal: columns and items must shrink instead of overflowing
COLS=80 ROWS=24 run final_small_threads 14 small_threads
COLS=80 ROWS=24 run final_small_cores 14 small_terminal
exit $rc
