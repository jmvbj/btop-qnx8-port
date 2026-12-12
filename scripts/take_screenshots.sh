#!/usr/bin/env bash
# Run each demo scenario long enough to fill the graphs and render color PNGs to docs/screenshots/
# Requires: QEMU running, demo programs deployed. Usage: take_screenshots.sh [seconds per scenario, default 45]
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
SECS="${1:-45}"
shot() { # tag scenario [btop options]
  local tag="$1" keys="$2"; shift 2
  KEYS_FILE="$REPO_ROOT/scripts/scenarios/$keys.keys" "$REPO_ROOT/scripts/deploy_run.sh" "$SECS" "$tag" "$@" | tail -1
}
shot shot_threads threads_mc_burner
shot shot_cores cores
shot shot_server detail_ipc_server
shot shot_client detail_ipc_client
shot shot_rtsafe threads_btop_self --rt-safe
"$REPO_ROOT/scripts/render_screenshots.sh" shot_threads shot_cores shot_server shot_client shot_rtsafe
