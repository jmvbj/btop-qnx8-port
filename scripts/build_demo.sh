#!/usr/bin/env bash
# 交叉编译演示靶子程序：dist/demo/{ipc_server,ipc_client,mc_burner}
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_sdp
SRC="$REPO_ROOT/demo/qnx_mc_demo.c"
OUT="${OUT_DIR:-$REPO_ROOT/dist}/demo"
mkdir -p "$OUT"
# iso646.h 提供 and/or/not，与 btop 代码风格保持一致
CFLAGS=(-Vgcc_ntox86_64 -O2 -Wall -Wextra -Werror -std=gnu11 -include iso646.h -D_QNX_SOURCE)
for role in server:ipc_server client:ipc_client burner:mc_burner; do
  def="ROLE_$(echo "${role%%:*}" | tr a-z A-Z)"; name="${role##*:}"
  qcc "${CFLAGS[@]}" -D"$def" -o "$OUT/$name" "$SRC"
  echo "[OK] $name"
done
# 开销测量辅助工具
qcc "${CFLAGS[@]}" -o "$OUT/perfsnap" "$REPO_ROOT/demo/perfsnap.c"
echo "[OK] perfsnap"
file "$OUT"/* | cut -c1-120
