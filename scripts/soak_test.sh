#!/usr/bin/env bash
# 长时间运行测试：btop 在 tmux 提供的 160x45 终端中运行 N 分钟，期间
#   - 每 20 秒按键切换视图（进程列表 / T 线程视图并翻页 / C 核视图），模拟真实使用
#   - QNX 中持续创建并退出短命进程，制造"读取时进程退出"的竞态
#   - 每 30 秒采样 btop 是否存活、private_mem、线程数、CPU 占用
# 结果：docs/evidence/soak_samples.txt、soak_summary.txt、soak_final_screen.txt
# 用法：soak_test.sh [分钟，默认 30]    前提：QEMU 已启动，已安装 tmux
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
MIN="${1:-30}"
EVID="$REPO_ROOT/docs/evidence"; mkdir -p "$EVID"
SAMPLES="$EVID/soak_samples.txt"; SUMMARY="$EVID/soak_summary.txt"; SCREEN="$EVID/soak_final_screen.txt"
SESSION=btop_soak
command -v tmux >/dev/null || { echo "[ERROR] 需要 tmux" >&2; exit 1; }

echo "[INFO] 构建并部署（btop、演示靶子、perfsnap）"
"$REPO_ROOT/scripts/build_qnx.sh" >/tmp/soak_build.log 2>&1 || { echo "[ERROR] 构建失败" >&2; exit 1; }
"$REPO_ROOT/scripts/build_demo.sh" >/dev/null || exit 1
"$REPO_ROOT/scripts/deploy_demo.sh" start >/dev/null || exit 1
qnx_scp "$REPO_ROOT/dist/btop" "$REPO_ROOT/dist/demo/perfsnap" root@127.0.0.1:/data/ || exit 1
qnx_ssh "chmod +x /data/btop /data/perfsnap; mkdir -p \$HOME/.config/btop; echo 'custom_cpu_name = \"QEMU x86_64\"' > \$HOME/.config/btop/btop.conf"

# 进程更替：每轮 4 个短命进程（各带 sleep），持续到测试结束
qnx_ssh "slay -f soak_churn >/dev/null 2>&1; echo 'while :; do sleep 0.2 & sleep 0.3 & sleep 0.1 & sleep 0.4 & wait; done' > /data/soak_churn; chmod +x /data/soak_churn; nohup /data/soak_churn >/dev/null 2>&1 &"

tmux kill-session -t "$SESSION" 2>/dev/null
tmux new-session -d -s "$SESSION" -x 160 -y 45 \
  "ssh ${QNX_SSH_OPTS[*]} -tt -p $QNX_SSH_PORT root@127.0.0.1 'TERM=xterm-256color /data/btop --force-utf; echo BTOP_EXITED rc=\$?; sleep 600'"
sleep 6

key() { tmux send-keys -t "$SESSION" "$@"; sleep 0.4; }
# 一轮按键操作，round 决定操作内容
drive() {
  case $(( $1 % 6 )) in
    # 注意：不要发送 Escape，它会打开 btop 主菜单，随后的方向键加回车可能选中 Quit
    0) key Down; key Down; key Enter; key T ;;                      # 选中某进程，打开详情与线程视图
    1) key PageDown; key Down; key End; key Home ;;                 # 线程视图中翻页与跳转
    2) key T; key C ;;                                              # 切到核视图
    3) key C; key f; tmux send-keys -t "$SESSION" -l 'io-sock'; sleep 0.4; key Enter; key Down; key Enter; key T ;;  # io-sock 的 52 个线程
    4) key PageDown; key PageDown; key Up; key T; key Enter ;;      # 翻页后退出视图并关闭详情
    5) key f; key BSpace; key BSpace; key BSpace; key BSpace; key BSpace; key BSpace; key BSpace; key Enter; key Up; key Up ;;  # 清除过滤
  esac
}

pid="$(qnx_ssh 'pidin -p btop -f a | tail -1' | tr -d '\r ')"
[ -n "$pid" ] && [ "$pid" != "pid" ] || { echo "[ERROR] btop 未启动" >&2; tmux capture-pane -p -t "$SESSION" | tail -5; exit 1; }
echo "[INFO] btop pid=$pid，运行 ${MIN} 分钟"
{
  echo "# soak test $(date -u '+%Y-%m-%dT%H:%M:%SZ')  ${MIN} min, 160x45, keys every 20 s, process churn on target"
  echo "# elapsed_s alive private_mem_kib threads cpu_pct_of_1_since_last system_procs"
} > "$SAMPLES"

start=$SECONDS; round=0; last_proc=""; last_mono=""; dead=0
while (( SECONDS - start < MIN * 60 )); do
  drive "$round"; round=$((round + 1))
  sleep 20
  if (( round % 3 != 0 )); then continue; fi   # 约每 60 秒取一次样（每 3 轮）
  snap="$(qnx_ssh "/data/perfsnap $pid 2>/dev/null; pidin info | awk '/Processes/{print \$2}'" | tr -d '\r')"
  line1="$(echo "$snap" | head -1)"; nproc_sys="$(echo "$snap" | tail -1 | tr -d ',')"
  if [[ "$line1" != mono_ns=* ]]; then
    echo "$((SECONDS - start)) DEAD - - - $nproc_sys" | tee -a "$SAMPLES"; dead=1; break
  fi
  eval "$(echo "$line1" | tr ' ' '\n' | sed 's/^/s_/')"
  cpu="-"
  if [ -n "$last_proc" ]; then cpu="$(awk -v a="$last_proc" -v b="$s_proc_ns" -v m="$last_mono" -v n="$s_mono_ns" 'BEGIN{printf "%.2f", 100*(b-a)/(n-m)}')"; fi
  last_proc="$s_proc_ns"; last_mono="$s_mono_ns"
  echo "$((SECONDS - start)) alive $((s_private_mem / 1024)) $s_threads $cpu $nproc_sys" | tee -a "$SAMPLES"
done

tmux capture-pane -p -t "$SESSION" > "$SCREEN"
exited="$(grep -c BTOP_EXITED "$SCREEN")"
tmux kill-session -t "$SESSION" 2>/dev/null
qnx_ssh "slay -f soak_churn btop >/dev/null 2>&1; rm -f /data/soak_churn"

python3 - "$SAMPLES" "$dead" "$exited" > "$SUMMARY" <<'PY'
import sys
rows = [l.split() for l in open(sys.argv[1]) if l[0].isdigit()]
alive = [r for r in rows if r[1] == "alive"]
dead, exited = int(sys.argv[2]), int(sys.argv[3])
print(f"samples: {len(rows)}, alive: {len(alive)}, crashed: {'yes' if dead or exited else 'no'}")
if alive:
    mem = [int(r[2]) for r in alive]
    cpu = [float(r[4]) for r in alive if r[4] != "-"]
    # 去掉前 5 个样本（预热、首次分配）后比较首尾内存
    steady = mem[5:] if len(mem) > 10 else mem
    print(f"private_mem KiB: first {mem[0]}, min {min(mem)}, max {max(mem)}, last {mem[-1]}")
    print(f"steady-state growth (after sample 5): {steady[-1] - steady[0]} KiB over {len(steady)} samples")
    print(f"threads: {sorted(set(r[3] for r in alive))}")
    if cpu:
        print(f"btop cpu % of one CPU: min {min(cpu):.2f}, avg {sum(cpu)/len(cpu):.2f}, max {max(cpu):.2f}")
    print(f"system processes seen: min {min(int(r[5]) for r in alive)}, max {max(int(r[5]) for r in alive)}")
PY
cat "$SUMMARY"
python3 "$REPO_ROOT/scripts/check_screen_borders.py" "$SCREEN" 160 | tee -a "$SUMMARY"
