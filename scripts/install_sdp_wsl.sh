#!/usr/bin/env bash
# 通过命令行安装 QNX SDP 8.0（需要 myQNX 账号；密码仅隐藏输入，不落盘）
# 前提：已运行 qnx-setup-*-linux.run 安装 QNX Software Center 到 ~/qnx/qnxsoftwarecenter
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
CLT="${QSC_CLT:-$HOME/qnx/qnxsoftwarecenter/qnxsoftwarecenter_clt}"
DEST="${SDP_DEST:-$HOME/qnx800}"
BASELINE="${SDP_BASELINE:-com.qnx.qnx800}"
LOGDIR="${LOGDIR:-$HOME/qnx_dl}"
LOG="$LOGDIR/install_sdp.log"
mkdir -p "$LOGDIR"

[ -x "$CLT" ] || { echo "[ERROR] 找不到 $CLT" >&2; exit 1; }

read -r -p "myQNX 账号（邮箱）: " MYQNX_USER
read -r -s -p "myQNX 密码（输入时不显示）: " MYQNX_PASS
echo

run_clt() { "$CLT" -myqnx.user "$MYQNX_USER" -myqnx.password "$MYQNX_PASS" "$@"; }

echo "[1/4] 测试网络连接..."
run_clt -testConnections 2>&1 | tee -a "$LOG" | tail -15

echo "[2/4] 同步并激活账号许可..."
run_clt -syncLicenseKeys 2>&1 | tee -a "$LOG" | tail -10
run_clt -activateAll 2>&1 | tee -a "$LOG" | tail -10
run_clt -listLicenseKeys 2>&1 | tee -a "$LOG" | tail -10
# 若仍提示 "License key is not activated"：用 -addLicenseKey <证书上的 License Key> 手动添加后再 -activateAll

echo "[3a/4] 同步软件包索引..."
run_clt -mirrorBaseline qnx800 2>&1 | tee -a "$LOG" | tail -10

echo "[3b/4] 列出可访问的 SDP 8.0 基线..."
run_clt -listAccessible 2>&1 | tee "$LOGDIR/accessible.txt" | grep -i -E "qnx800|8\.0" | head -20 || true

echo "[4/4] 安装基线 $BASELINE 到 $DEST ..."
run_clt -installBaseline "$BASELINE" -destination "$DEST" 2>&1 | tee -a "$LOG" | tail -30

unset MYQNX_PASS
if [ -f "$DEST/qnxsdp-env.sh" ]; then
  echo "[OK] $DEST/qnxsdp-env.sh 存在"
else
  echo "[失败] 未找到 qnxsdp-env.sh，请查看 $LOG" >&2; exit 1
fi
