#!/usr/bin/env bash
# End-to-end verification: patch check -> build -> start QEMU -> deploy demo programs -> replay scenarios -> assert on the screens
# Log: docs/evidence/verify_all.log; the exit code is the number of failed checks
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
EVID="$REPO_ROOT/docs/evidence"
LOG="$EVID/verify_all.log"
mkdir -p "$EVID"
exec > >(tee "$LOG") 2>&1

fails=0
step() { echo; echo "===== $* ====="; }
ok()   { echo "[PASS] $*"; }
bad()  { echo "[FAIL] $*"; fails=$((fails + 1)); }
expect() { # screen tag, description, regex...
  local tag="$1" what="$2"; shift 2
  local f="$EVID/${tag}_screen.txt" re
  [ -f "$f" ] || { bad "$what: missing $f"; return; }
  for re in "$@"; do
    grep -q -E -- "$re" "$f" || { bad "$what: /$re/ not on the screen"; return; }
  done
  ok "$what"
}

echo "verify_all $(date -u '+%Y-%m-%dT%H:%M:%SZ')  repo=$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo '?')"

step "1 patch guard check"
python3 "$REPO_ROOT/scripts/check_patches.py" && ok "check_patches" || bad "check_patches"

step "2 build btop and the demo programs"
if "$REPO_ROOT/scripts/build_qnx.sh" >/tmp/verify_build.log 2>&1; then ok "build_qnx"; else bad "build_qnx (see /tmp/verify_build.log)"; tail -20 /tmp/verify_build.log; fi
"$REPO_ROOT/scripts/build_demo.sh" >/dev/null && ok "build_demo" || bad "build_demo"
file "$REPO_ROOT/dist/btop" | grep -q 'ldqnx-64.so.2' && ok "output is a QNX x86_64 ELF" || bad "wrong output type"
sha256sum "$REPO_ROOT/dist/btop"

step "3 QEMU"
if "$REPO_ROOT/scripts/run_qemu.sh" status | grep -q running; then ok "QEMU already running"
else "$REPO_ROOT/scripts/run_qemu.sh" start && ok "QEMU started" || bad "QEMU start"; fi
qnx_ssh 'uname -a; pidin info | head -2' || bad "ssh to QNX"

step "4 deploy the demo programs"
"$REPO_ROOT/scripts/deploy_demo.sh" start >/dev/null && ok "deploy_demo" || bad "deploy_demo"
sleep 3

step "5 replay scenarios"
"$REPO_ROOT/scripts/collect_evidence.sh" && ok "all 7 scenarios ran without a crash" || bad "collect_evidence"

step "6 assertions on the screens"
# Busy threads run at 60% duty cycle and may be RUNNING/READY/NANOSLEEP at capture time, so their state is not checked
expect final_threads_mc_burner "T view: pinning, policy, blocked states" \
  'burn_cpu0 +[A-Z]+ +10r +0 +0x1' 'burn_cpu1 +[A-Z]+ +20f +1 +0x2' 'burn_float +[A-Z]+ +10o +[0-3] +all' \
  'lock_waiter +MUTEX .*@0x[0-9a-f]+' 'cond_waiter +CONDVAR'
expect final_detail_ipc_client "detail box: IPC target and Elapsed" \
  'QNX (SEND|REPLY) → ipc_server\([0-9]+\) ch[0-9]+' '[0-9]{2}:[0-9]{2}:[0-9]{2}'
# The server owns two channels: a client blocked in SEND on ch1 (snd 1) and a client waiting for a reply on ch2 (rep 1)
expect final_threads_ipc_server "server: RECEIVE and channel queues" 'RECEIVE on ch[0-9]+' 'ch[0-9]+ snd 1' 'ch[0-9]+ (rcv [0-9]+ )?rep 1'
expect final_cores "C view: threads per core" 'C0 .*burn_cpu0\[mc_burner\][^*]*\*' 'C1 .*burn_cpu1\[mc_burner\][^*]*20f\*'
expect final_rtsafe "--rt-safe: badge and thread priorities" 'QNX rt-safe 5r' 'SIGWAIT +5r'
grep -q -E 'shmem' "$EVID/final_rtsafe_screen.txt" && ok "disks panel shows /dev/shmem" || bad "disks panel lacks /dev/shmem"
# No third-party trademarks in screenshots/video (custom_cpu_name replaces the CPU model)
if grep -l -i 'intel' "$EVID"/final_*_screen.txt >/dev/null 2>&1; then bad "a vendor name appears on a screen"
else grep -q 'QEMU x86_64' "$EVID/final_rtsafe_screen.txt" && ok "CPU name is the neutral QEMU x86_64" || bad "CPU name not replaced"; fi
# Overflow check: every row must start and end with a box character (text past the right border wraps and breaks the next row)
for t in final_threads_mc_burner final_detail_ipc_client final_threads_ipc_server final_cores final_rtsafe; do
  python3 "$REPO_ROOT/scripts/check_screen_borders.py" "$EVID/${t}_screen.txt" 160 >/dev/null && ok "$t borders intact (160x45)" || bad "$t overflow (160x45)"
done
for t in final_small_threads final_small_cores; do
  python3 "$REPO_ROOT/scripts/check_screen_borders.py" "$EVID/${t}_screen.txt" 80 >/dev/null && ok "$t borders intact (80x24)" || bad "$t overflow (80x24)"
done

step "result"
if [ "$fails" -eq 0 ]; then echo "[ALL PASS]"; else echo "[$fails FAILED]"; fi
exit "$fails"
