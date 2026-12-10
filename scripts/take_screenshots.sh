#!/usr/bin/env bash
# 长时间运行各演示场景（让曲线画满），并渲染彩色 PNG 到 docs/screenshots/
# 前提：QEMU 已启动，演示靶子已部署；用法：take_screenshots.sh [每个场景秒数，默认 45]
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
SECS="${1:-45}"
shot() { # 标签 场景 [btop 参数]
  local tag="$1" keys="$2"; shift 2
  KEYS_FILE="$REPO_ROOT/scripts/scenarios/$keys.keys" "$REPO_ROOT/scripts/deploy_run.sh" "$SECS" "$tag" "$@" | tail -1
}
shot shot_threads threads_mc_burner
shot shot_cores cores
shot shot_server detail_ipc_server
shot shot_client detail_ipc_client
shot shot_rtsafe threads_btop_self --rt-safe
"$REPO_ROOT/scripts/render_screenshots.sh" shot_threads shot_cores shot_server shot_client shot_rtsafe
