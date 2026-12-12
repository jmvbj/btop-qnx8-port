#!/usr/bin/env bash
# Soak test: btop runs for N minutes in a 160x45 terminal provided by tmux, while
#   - keys every 20 s switch views (process list / T thread view with paging / C per-core view), like real use
#   - the target keeps creating and ending short-lived processes, to hit "process exits while being read"
#   - about every 60 s btop's liveness, private_mem, thread count and CPU use are sampled
# Output: docs/evidence/<tag>_samples.txt, <tag>_summary.txt, <tag>_final_screen.txt (tag: SOAK_TAG, default soak)
# Usage: soak_test.sh [minutes, default 30]    Requires: QEMU running, tmux installed
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
MIN="${1:-30}"
EVID="$REPO_ROOT/docs/evidence"; mkdir -p "$EVID"
TAG="${SOAK_TAG:-soak}"   # SOAK_TAG=soak_base PATCH_LIMIT=0002 tests the official port with fixes only
SAMPLES="$EVID/${TAG}_samples.txt"; SUMMARY="$EVID/${TAG}_summary.txt"; SCREEN="$EVID/${TAG}_final_screen.txt"
BIN_DIR="${OUT_DIR:-$REPO_ROOT/dist}"
SESSION="btop_${TAG}"
command -v tmux >/dev/null || { echo "[ERROR] tmux is required" >&2; exit 1; }

echo "[INFO] building and deploying (btop, demo programs, perfsnap)"
"$REPO_ROOT/scripts/build_qnx.sh" >/tmp/soak_build.log 2>&1 || { echo "[ERROR] build failed" >&2; exit 1; }
"$REPO_ROOT/scripts/build_demo.sh" >/dev/null || exit 1
"$REPO_ROOT/scripts/deploy_demo.sh" start >/dev/null || exit 1
qnx_scp "$BIN_DIR/btop" "$REPO_ROOT/dist/demo/perfsnap" root@127.0.0.1:/data/ || exit 1
qnx_ssh "chmod +x /data/btop /data/perfsnap; mkdir -p \$HOME/.config/btop; echo 'custom_cpu_name = \"QEMU x86_64\"' > \$HOME/.config/btop/btop.conf"

# Process churn: 4 short-lived processes per round until the test ends
# The churn script runs as "sh", so slay cannot find it by name: keep its pid in a file instead
qnx_ssh "[ -f /data/soak_churn.pid ] && kill \$(cat /data/soak_churn.pid) 2>/dev/null; echo 'while :; do sleep 0.2 & sleep 0.3 & sleep 0.1 & sleep 0.4 & wait; done' > /data/soak_churn; chmod +x /data/soak_churn; nohup /data/soak_churn >/dev/null 2>&1 & echo \$! > /data/soak_churn.pid"

tmux kill-session -t "$SESSION" 2>/dev/null
tmux new-session -d -s "$SESSION" -x 160 -y 45 \
  "ssh ${QNX_SSH_OPTS[*]} -tt -p $QNX_SSH_PORT root@127.0.0.1 'TERM=xterm-256color /data/btop --force-utf; echo BTOP_EXITED rc=\$?; sleep 600'"
sleep 6

key() { tmux send-keys -t "$SESSION" "$@"; sleep 0.4; }
# One round of keys; the round number selects what to do
drive() {
  case $(( $1 % 6 )) in
    # Never send Escape: it opens btop's main menu, and the arrows + Enter that follow can select Quit
    0) key Down; key Down; key Enter; key T ;;                      # select a process, open details and the thread view
    1) key PageDown; key Down; key End; key Home ;;                 # page and jump in the thread view
    2) key T; key C ;;                                              # switch to the per-core view
    3) key C; key f; tmux send-keys -t "$SESSION" -l 'io-sock'; sleep 0.4; key Enter; key Down; key Enter; key T ;;  # io-sock's 52 threads
    4) key PageDown; key PageDown; key Up; key T; key Enter ;;      # page, then leave the view and close the details
    5) key f; key BSpace; key BSpace; key BSpace; key BSpace; key BSpace; key BSpace; key BSpace; key Enter; key Up; key Up ;;  # clear the filter
  esac
}

pid="$(qnx_ssh 'pidin -p btop -f a | tail -1' | tr -d '\r ')"
[ -n "$pid" ] && [ "$pid" != "pid" ] || { echo "[ERROR] btop did not start" >&2; tmux capture-pane -p -t "$SESSION" | tail -5; exit 1; }
echo "[INFO] btop pid=$pid, running ${MIN} minutes"
{
  echo "# soak test $(date -u '+%Y-%m-%dT%H:%M:%SZ')  ${MIN} min, 160x45, keys every 20 s, process churn on target"
  echo "# elapsed_s alive private_mem_kib threads cpu_pct_of_1_since_last system_procs"
} > "$SAMPLES"

start=$SECONDS; round=0; last_proc=""; last_mono=""; dead=0; unreachable=0
while (( SECONDS - start < MIN * 60 )); do
  drive "$round"; round=$((round + 1))
  sleep 20
  if (( round % 3 != 0 )); then continue; fi   # sample about every 60 s (every 3 rounds)
  # Retry SSH up to 3 times; "SSH_OK" proves the target answered, so a missing mono_ns= line means btop is gone
  snap=""
  for _try in 1 2 3; do
    snap="$(qnx_ssh "echo SSH_OK; /data/perfsnap $pid 2>/dev/null; pidin info | awk '/Processes/{print \$2}'" | tr -d '\r')"
    [[ "$snap" == SSH_OK* ]] && break
    sleep 10
  done
  if [[ "$snap" != SSH_OK* ]]; then
    echo "$((SECONDS - start)) UNREACHABLE - - - -" | tee -a "$SAMPLES"; unreachable=1; break
  fi
  snap="$(echo "$snap" | tail -n +2)"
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
if (( unreachable )); then
  echo "[WARN] target unreachable over SSH; check $QNX_IMG_DIR/output/qemu_console.log for a kernel dump" >&2
else
  qnx_ssh "kill \$(cat /data/soak_churn.pid) 2>/dev/null; slay -f btop >/dev/null 2>&1; rm -f /data/soak_churn /data/soak_churn.pid"
fi

python3 - "$SAMPLES" "$dead" "$exited" "$unreachable" > "$SUMMARY" <<'PY'
import sys
rows = [l.split() for l in open(sys.argv[1]) if l[0].isdigit()]
alive = [r for r in rows if r[1] == "alive"]
dead, exited, unreachable = int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
print(f"samples: {len(rows)}, alive: {len(alive)}, btop crashed: {'yes' if dead or exited else 'no'}, "
      f"target unreachable: {'yes' if unreachable else 'no'}")
if alive:
    mem = [int(r[2]) for r in alive]
    cpu = [float(r[4]) for r in alive if r[4] != "-"]
    # compare first and last memory after dropping 5 warm-up samples (graph history fills up)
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
