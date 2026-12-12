#!/usr/bin/env bash
# Deploy the demo programs to /data/demo on the QNX VM and start them. Usage: deploy_demo.sh [start|stop|status]
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
ACTION="${1:-start}"
if [ "$ACTION" = start ]; then
  [ -f "$REPO_ROOT/dist/demo/ipc_server" ] || { echo "[ERROR] run build_demo.sh first" >&2; exit 1; }
  # QNX does not allow overwriting a running executable, so stop the old demo processes first
  qnx_ssh "mkdir -p /data/demo; slay -f ipc_client ipc_server mc_burner >/dev/null 2>&1; sleep 1" || exit 1
  tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
  sed 's/\r$//' "$REPO_ROOT/demo/run_demo.sh" > "$tmp"
  qnx_scp "$REPO_ROOT"/dist/demo/* "root@127.0.0.1:/data/demo/" || exit 1
  qnx_scp "$tmp" "root@127.0.0.1:/data/demo/run_demo.sh" || exit 1
  qnx_ssh "chmod +x /data/demo/*"
fi
qnx_ssh "sh /data/demo/run_demo.sh $ACTION"
