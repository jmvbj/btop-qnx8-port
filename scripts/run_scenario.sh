#!/usr/bin/env bash
# Drive btop on the QNX VM with a scenario file and save the screen to docs/evidence/<tag>_screen.txt
# Usage: run_scenario.sh <scenario> [seconds, default 12] [tag, default: scenario name]
#   scenario file: scripts/scenarios/<scenario>.keys
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
NAME="${1:?scenario name}"; SECS="${2:-12}"; TAG="${3:-$NAME}"
export KEYS_FILE="$REPO_ROOT/scripts/scenarios/$NAME.keys"
"$REPO_ROOT/scripts/deploy_run.sh" "$SECS" "$TAG"
