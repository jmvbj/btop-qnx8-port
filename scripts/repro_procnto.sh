#!/usr/bin/env bash
# Run the asinfo_stress reproducer on the QNX target and report whether procnto faulted.
# Usage: repro_procnto.sh <info|asinfo> <seconds> [reader_threads]
# Output: docs/evidence/repro_<mode>.txt (progress lines + verdict; console dump appended on a fault)
# If the target faults, the VM is restarted so the next run starts clean.
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
MODE="${1:?usage: repro_procnto.sh <info|asinfo> <seconds> [reader_threads]}"
SECS="${2:?seconds}"; READERS="${3:-3}"
EVID="$REPO_ROOT/docs/evidence"; mkdir -p "$EVID"
OUT="$EVID/repro_${MODE}.txt"
CONSOLE="$QNX_IMG_DIR/output/qemu_console.log"

"$REPO_ROOT/scripts/build_demo.sh" >/dev/null || { echo "[ERROR] build failed" >&2; exit 1; }
qnx_ssh "true" || { echo "[ERROR] target not reachable before the test" >&2; exit 1; }
qnx_scp "$REPO_ROOT/dist/demo/asinfo_stress" root@127.0.0.1:/data/ || exit 1
qnx_ssh "chmod +x /data/asinfo_stress"
base_lines="$(wc -l < "$CONSOLE")"

echo "# repro $(date -u '+%Y-%m-%dT%H:%M:%SZ') mode=$MODE seconds=$SECS readers=$READERS" > "$OUT"
start=$SECONDS
# ServerAlive* makes ssh give up within ~30 s if the target stops answering
ssh "${QNX_SSH_OPTS[@]}" -o ServerAliveInterval=10 -o ServerAliveCountMax=3 -p "$QNX_SSH_PORT" root@127.0.0.1 \
  "/data/asinfo_stress $MODE $SECS $READERS" 2>&1 | tee -a "$OUT"
elapsed=$((SECONDS - start))

sleep 3
if tail -n +"$((base_lines + 1))" "$CONSOLE" | grep -q '^Shutdown'; then
  echo "VERDICT: procnto FAULT after ~${elapsed}s (mode=$MODE)" | tee -a "$OUT"
  echo "# console dump:" >> "$OUT"
  tail -n +"$((base_lines + 1))" "$CONSOLE" | sed -n '/^Shutdown/,$p' >> "$OUT"
  "$REPO_ROOT/scripts/run_qemu.sh" stop >/dev/null
  "$REPO_ROOT/scripts/run_qemu.sh" start | tail -1
elif grep -q '^done' "$OUT"; then
  echo "VERDICT: no fault in ${elapsed}s (mode=$MODE)" | tee -a "$OUT"
else
  echo "VERDICT: run ended without 'done' and without a console dump after ${elapsed}s, check manually" | tee -a "$OUT"
fi
