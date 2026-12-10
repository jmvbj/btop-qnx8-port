#!/usr/bin/env bash
# 在 QNX 虚拟机上按场景文件驱动 btop 并保存终端截图到 docs/evidence/<tag>_screen.txt
# 用法：run_scenario.sh <场景名> [运行秒数，默认 12] [标签，默认与场景名相同]
#   场景文件：scripts/scenarios/<场景名>.keys
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
NAME="${1:?场景名}"; SECS="${2:-12}"; TAG="${3:-$NAME}"
export KEYS_FILE="$REPO_ROOT/scripts/scenarios/$NAME.keys"
"$REPO_ROOT/scripts/deploy_run.sh" "$SECS" "$TAG"
