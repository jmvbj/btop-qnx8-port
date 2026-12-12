#!/usr/bin/env bash
# Cross-compile the demo programs: dist/demo/{ipc_server,ipc_client,mc_burner,perfsnap,asinfo_stress}
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_sdp
SRC="$REPO_ROOT/demo/qnx_mc_demo.c"
OUT="${OUT_DIR:-$REPO_ROOT/dist}/demo"
mkdir -p "$OUT"
# iso646.h provides and/or/not, matching btop's code style
CFLAGS=(-Vgcc_ntox86_64 -O2 -Wall -Wextra -Werror -std=gnu11 -include iso646.h -D_QNX_SOURCE)
for role in server:ipc_server client:ipc_client burner:mc_burner; do
  def="ROLE_$(echo "${role%%:*}" | tr a-z A-Z)"; name="${role##*:}"
  qcc "${CFLAGS[@]}" -D"$def" -o "$OUT/$name" "$SRC"
  echo "[OK] $name"
done
# Helper for overhead measurements
qcc "${CFLAGS[@]}" -o "$OUT/perfsnap" "$REPO_ROOT/demo/perfsnap.c"
echo "[OK] perfsnap"
# Minimal reproducer for the procnto fault seen in soak tests
qcc "${CFLAGS[@]}" -o "$OUT/asinfo_stress" "$REPO_ROOT/demo/asinfo_stress.c"
echo "[OK] asinfo_stress"
file "$OUT"/* | cut -c1-120
