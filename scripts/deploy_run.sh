#!/usr/bin/env bash
# 部署 dist/btop 到 QNX 虚拟机并做冒烟测试（--version + 在真实 TTY 中运行 N 秒不崩溃）
# 用法：deploy_run.sh [秒数，默认 5] [证据文件前缀，默认 baseline] [额外 btop 参数...]
# 说明：QNX 的 stty 不能设置窗口尺寸，因此在宿主侧用 script(1) 创建 COLSxROWS 的伪终端，
#       由 ssh 把窗口尺寸传给 QNX 端的 pty。
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
SECS="${1:-5}"; TAG="${2:-baseline}"; shift 2 2>/dev/null || true
EXTRA="$*"
EVID="${EVID_DIR:-$REPO_ROOT/docs/evidence}"
COLS="${COLS:-160}"; ROWS="${ROWS:-45}"
BIN="${BTOP_BIN:-$REPO_ROOT/dist/btop}"
mkdir -p "$EVID"

[ -f "$BIN" ] || { echo "[ERROR] 找不到 $BIN，先运行 build_qnx.sh" >&2; exit 1; }
qnx_scp "$BIN" root@127.0.0.1:/data/btop || { echo "[ERROR] scp 失败" >&2; exit 1; }
echo "[INFO] 已部署到 /data/btop"

# 截图与视频不得出现第三方商标：用 btop 自带的 custom_cpu_name 把 CPU 型号显示为中性名称
# （CPU_NAME= 留空则显示真实型号）
CPU_NAME="${CPU_NAME-QEMU x86_64}"
if [ -n "$CPU_NAME" ]; then
  qnx_ssh "mkdir -p \$HOME/.config/btop && echo 'custom_cpu_name = \"$CPU_NAME\"' > \$HOME/.config/btop/btop.conf" \
    || { echo "[ERROR] 写入目标机 btop.conf 失败" >&2; exit 1; }
else
  qnx_ssh "rm -f \$HOME/.config/btop/btop.conf"
fi

echo "== --version =="
qnx_ssh "chmod +x /data/btop; /data/btop --version" 2>&1 | tee "$EVID/${TAG}_version.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || { echo "[ERROR] --version 失败" >&2; exit 1; }

echo "== 在 ${COLS}x${ROWS} TTY 中运行 ${SECS}s =="
# btop 在前台占用 TTY；后台计时器到点检查 btop 是否存活并发送 SIGTERM
REMOTE="rm -f /tmp/btop_alive; export TERM=xterm-256color; \
( sleep $SECS; if pidin -f aN | grep -q ' btop'; then echo ALIVE > /tmp/btop_alive; fi; slay -f -s TERM btop >/dev/null 2>&1 ) & \
/data/btop --force-utf $EXTRA; echo; echo BTOP_EXIT=\$?; cat /tmp/btop_alive 2>/dev/null"
cmdfile="$(mktemp)"; trap 'rm -f "$cmdfile"' EXIT
printf '%s' "$REMOTE" > "$cmdfile"
ssh_cmd="ssh ${QNX_SSH_OPTS[*]} -tt -p $QNX_SSH_PORT root@127.0.0.1"

# 按键注入：KEYS_FILE 指向场景文件，每行"延迟秒 按键"，按键支持 printf 转义（\r 回车，\e[B 下箭头）；# 开头为注释
feed_keys() {
  local d k
  if [ -n "${KEYS_FILE:-}" ]; then
    [ -f "$KEYS_FILE" ] || { echo "[ERROR] 找不到场景文件 $KEYS_FILE" >&2; return 1; }
    while read -r d k; do
      [ -z "$d" ] || [[ "$d" == \#* ]] && continue
      sleep "$d"
      if [[ "$k" == *\\* ]]; then
        # shellcheck disable=SC2059
        printf "$k"                      # 含转义的特殊键（回车、方向键）整体发送
      else
        local i                          # 普通文本逐字符发送，否则 btop 会把整串当作一个按键
        for ((i = 0; i < ${#k}; i++)); do printf '%s' "${k:i:1}"; sleep 0.05; done
      fi
    done < <(sed 's/\r$//' "$KEYS_FILE")
  fi
  sleep $((SECS + 3))   # 保持输入端打开，直到远端计时器结束 btop
}
feed_keys | script -q -e -c "stty rows $ROWS cols $COLS; $ssh_cmd \"\$(cat $cmdfile)\"" /dev/null \
  > "$EVID/${TAG}_tty_raw.txt" 2>&1
grep -a -o -E 'BTOP_EXIT=[0-9]+|ALIVE|Terminal size too small' "$EVID/${TAG}_tty_raw.txt" | tee "$EVID/${TAG}_smoke.txt"
echo "[INFO] 原始终端输出 $(wc -c < "$EVID/${TAG}_tty_raw.txt") 字节 -> ${TAG}_tty_raw.txt"

if command -v python3 >/dev/null && python3 -c 'import pyte' 2>/dev/null; then
  python3 "$REPO_ROOT/scripts/render_tty.py" "$EVID/${TAG}_tty_raw.txt" "$EVID/${TAG}_screen.txt" "$COLS" "$ROWS"
fi

if grep -q ALIVE "$EVID/${TAG}_smoke.txt" && ! grep -q 'too small' "$EVID/${TAG}_smoke.txt"; then
  echo "[OK] 冒烟测试通过：btop 在 ${COLS}x${ROWS} TTY 中运行 ${SECS}s 未崩溃"
else
  echo "[FAIL] 冒烟测试未通过"; exit 1
fi
