#!/usr/bin/env bash
# Install QNX SDP 8.0 from the command line (needs a myQNX account; the password is read hidden and never stored)
# Requires: QNX Software Center installed to ~/qnx/qnxsoftwarecenter with qnx-setup-*-linux.run
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
CLT="${QSC_CLT:-$HOME/qnx/qnxsoftwarecenter/qnxsoftwarecenter_clt}"
DEST="${SDP_DEST:-$HOME/qnx800}"
BASELINE="${SDP_BASELINE:-com.qnx.qnx800}"
LOGDIR="${LOGDIR:-$HOME/qnx_dl}"
LOG="$LOGDIR/install_sdp.log"
mkdir -p "$LOGDIR"

[ -x "$CLT" ] || { echo "[ERROR] $CLT not found" >&2; exit 1; }

read -r -p "myQNX user (e-mail): " MYQNX_USER
read -r -s -p "myQNX password (not echoed): " MYQNX_PASS
echo

run_clt() { "$CLT" -myqnx.user "$MYQNX_USER" -myqnx.password "$MYQNX_PASS" "$@"; }

echo "[1/4] testing connections..."
run_clt -testConnections 2>&1 | tee -a "$LOG" | tail -15

echo "[2/4] syncing and activating license keys..."
run_clt -syncLicenseKeys 2>&1 | tee -a "$LOG" | tail -10
run_clt -activateAll 2>&1 | tee -a "$LOG" | tail -10
run_clt -listLicenseKeys 2>&1 | tee -a "$LOG" | tail -10
# If it still says "License key is not activated": -addLicenseKey <License Key from your certificate>, then -activateAll

echo "[3a/4] mirroring the package index..."
run_clt -mirrorBaseline qnx800 2>&1 | tee -a "$LOG" | tail -10

echo "[3b/4] listing accessible SDP 8.0 baselines..."
run_clt -listAccessible 2>&1 | tee "$LOGDIR/accessible.txt" | grep -i -E "qnx800|8\.0" | head -20 || true

echo "[4/4] installing baseline $BASELINE to $DEST ..."
run_clt -installBaseline "$BASELINE" -destination "$DEST" 2>&1 | tee -a "$LOG" | tail -30

unset MYQNX_PASS
if [ -f "$DEST/qnxsdp-env.sh" ]; then
  echo "[OK] $DEST/qnxsdp-env.sh exists"
else
  echo "[FAIL] qnxsdp-env.sh not found, see $LOG" >&2; exit 1
fi
