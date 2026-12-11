#!/usr/bin/env bash
# 测量 QNX 视图带来的 CPU 开销：基线（patches 0001-0002，无新功能）对比完整版（全部补丁）
#
# 方法：在 160x45 伪终端中运行 btop（默认 2000ms 刷新），预热 WARM 秒后用 perfsnap 取一次快照，
#       DUR 秒后再取一次。快照为纳秒级：
#         proc_ns          btop 自身 utime+stime
#         procnto_work_ns  procnto 非空闲线程 sutime 之和（QNX 的 /proc devctl 在这里处理，
#                          不记在调用者身上；包含系统中所有进程引起的内核工作）
#         idle_ns          各 CPU 空闲线程 sutime 之和
# 前提：QEMU 已启动，演示靶子已部署（deploy_demo.sh start），保证各轮系统负载一致
# 输出：docs/evidence/perf_overhead.txt
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
WARM="${WARM:-10}"; DUR="${DUR:-60}"; REPEAT="${REPEAT:-2}"
EVID="$REPO_ROOT/docs/evidence"; OUT="$EVID/perf_overhead.txt"
BASE_DIR="$REPO_ROOT/build_work/dist_base"
mkdir -p "$EVID"

echo "[INFO] 构建基线（0001-0002）、完整版与 perfsnap..."
PATCH_LIMIT=0002 WORK="$REPO_ROOT/build_work/btop_base" OUT_DIR="$BASE_DIR" "$REPO_ROOT/scripts/build_qnx.sh" >/tmp/perf_build_base.log 2>&1 \
  || { echo "[ERROR] 基线构建失败，见 /tmp/perf_build_base.log" >&2; exit 1; }
"$REPO_ROOT/scripts/build_qnx.sh" >/tmp/perf_build_full.log 2>&1 || { echo "[ERROR] 完整版构建失败" >&2; exit 1; }
"$REPO_ROOT/scripts/build_demo.sh" >/dev/null || { echo "[ERROR] build_demo 失败" >&2; exit 1; }
qnx_scp "$REPO_ROOT/dist/demo/perfsnap" root@127.0.0.1:/data/perfsnap && qnx_ssh "chmod +x /data/perfsnap" || exit 1

# 运行一次，输出 "btop_% procnto_work_% busy_%"（均为占一个 CPU 的百分比）
measure() { # 二进制 [场景文件]
  local bin="$1" keys="${2:-}"
  qnx_scp "$bin" root@127.0.0.1:/data/btop_perf || return 1
  qnx_ssh "chmod +x /data/btop_perf; mkdir -p \$HOME/.config/btop; echo 'custom_cpu_name = \"QEMU x86_64\"' > \$HOME/.config/btop/btop.conf"
  local remote="rm -f /tmp/perf_a /tmp/perf_b; export TERM=xterm-256color; \
( sleep $WARM; P=\$(pidin -p btop_perf -f a | tail -1); /data/perfsnap \$P > /tmp/perf_a; sleep $DUR; /data/perfsnap \$P > /tmp/perf_b; slay -f -s TERM btop_perf >/dev/null 2>&1 ) & \
/data/btop_perf --force-utf; echo; echo PERF_A \$(cat /tmp/perf_a); echo PERF_B \$(cat /tmp/perf_b)"
  local cmdfile; cmdfile="$(mktemp)"; printf '%s' "$remote" > "$cmdfile"
  local ssh_cmd="ssh ${QNX_SSH_OPTS[*]} -tt -p $QNX_SSH_PORT root@127.0.0.1"
  {
    if [ -n "$keys" ]; then
      while read -r d k; do
        [ -z "$d" ] || [[ "$d" == \#* ]] && continue
        sleep "$d"
        # shellcheck disable=SC2059
        if [[ "$k" == *\\* ]]; then printf "$k"; else for ((i = 0; i < ${#k}; i++)); do printf '%s' "${k:i:1}"; sleep 0.05; done; fi
      done < <(sed 's/\r$//' "$keys")
    fi
    sleep $((WARM + DUR + 5))
  } | script -q -e -c "stty rows 45 cols 160; $ssh_cmd \"\$(cat $cmdfile)\"" /dev/null > /tmp/perf_raw.txt 2>&1
  rm -f "$cmdfile"
  grep -a -E '^PERF_[AB]' /tmp/perf_raw.txt | tr -d '\r' > /tmp/perf_snap.txt
  python3 "$REPO_ROOT/scripts/dev/perf_calc.py" /tmp/perf_snap.txt "${ncpu:-4}"
}

ncpu="$(qnx_ssh 'pidin info' | grep -c '^Processor')"
{
  echo "# btop CPU overhead on QNX 8.0 (QEMU/KVM, ${ncpu} vCPUs, demo load running, update_ms=2000)"
  echo "# $(date -u '+%Y-%m-%dT%H:%M:%SZ')  warm-up ${WARM}s, measured over ${DUR}s, nanosecond CPU times via devctl (demo/perfsnap.c)"
  echo "# threads on the system: $(qnx_ssh 'pidin info' | awk '/Threads/{print $4}')"
  echo "# btop%    = btop's own utime+stime, % of one CPU"
  echo "# procnto% = procnto non-idle threads (QNX handles /proc devctl there), % of one CPU, includes work caused by all processes"
  echo "# busy%    = all CPUs busy (from idle threads), % of one CPU; the demo load alone is about 180%"
  printf '%-40s %8s %9s %8s\n' "variant" "btop%" "procnto%" "busy%"
} > "$OUT"
run_case() { # 标签 二进制 [场景]
  local r; r="$(measure "$2" "${3:-}")"
  printf '%-40s %8s %9s %8s\n' "$1" $r | tee -a "$OUT"
}
for n in $(seq 1 "$REPEAT"); do
  run_case "baseline (0001-0002), process list #$n" "$BASE_DIR/btop"
  run_case "full (0001-0006), process list #$n"     "$REPO_ROOT/dist/btop"
done
run_case "full, T view of io-sock (52 threads)" "$REPO_ROOT/dist/btop" "$REPO_ROOT/scripts/scenarios/threads_io_sock_scroll.keys"
run_case "full, C per-core view"                "$REPO_ROOT/dist/btop" "$REPO_ROOT/scripts/scenarios/cores.keys"
qnx_ssh "rm -f /data/btop_perf"
echo "[OK] 结果写入 $OUT"
