#!/usr/bin/env bash
# 一键验证：补丁检查 -> 构建 -> 启动 QEMU -> 部署演示靶子 -> 重放场景 -> 断言截图内容
# 日志：docs/evidence/verify_all.log；任何一步失败时退出码非 0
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
expect() { # 截图标签 说明 正则...
  local tag="$1" what="$2"; shift 2
  local f="$EVID/${tag}_screen.txt" re
  [ -f "$f" ] || { bad "$what：缺少 $f"; return; }
  for re in "$@"; do
    grep -q -E -- "$re" "$f" || { bad "$what：截图中未找到 /$re/"; return; }
  done
  ok "$what"
}

echo "verify_all $(date -u '+%Y-%m-%dT%H:%M:%SZ')  repo=$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo '?')"

step "1 补丁宏保护检查"
python3 "$REPO_ROOT/scripts/check_patches.py" && ok "check_patches" || bad "check_patches"

step "2 构建 btop 与演示靶子"
if "$REPO_ROOT/scripts/build_qnx.sh" >/tmp/verify_build.log 2>&1; then ok "build_qnx"; else bad "build_qnx（见 /tmp/verify_build.log）"; tail -20 /tmp/verify_build.log; fi
"$REPO_ROOT/scripts/build_demo.sh" >/dev/null && ok "build_demo" || bad "build_demo"
file "$REPO_ROOT/dist/btop" | grep -q 'ldqnx-64.so.2' && ok "产物为 QNX x86_64 ELF" || bad "产物类型不对"
sha256sum "$REPO_ROOT/dist/btop"

step "3 QEMU"
if "$REPO_ROOT/scripts/run_qemu.sh" status | grep -q running; then ok "QEMU 已在运行"
else "$REPO_ROOT/scripts/run_qemu.sh" start && ok "QEMU 启动" || bad "QEMU 启动"; fi
qnx_ssh 'uname -a; pidin info | head -2' || bad "ssh 到 QNX"

step "4 部署演示靶子"
"$REPO_ROOT/scripts/deploy_demo.sh" start >/dev/null && ok "deploy_demo" || bad "deploy_demo"
sleep 3

step "5 重放场景"
"$REPO_ROOT/scripts/collect_evidence.sh" && ok "5 个场景均运行未崩溃" || bad "collect_evidence"

step "6 断言截图内容"
# 忙线程为 60% 占空比，截图瞬间可能是 RUNNING/READY/NANOSLEEP，故不限定状态
expect final_threads_mc_burner "T 视图：绑核、策略、阻塞状态" \
  'burn_cpu0 +[A-Z]+ +10r +0 +0x1' 'burn_cpu1 +[A-Z]+ +20f +1 +0x2' 'burn_float +[A-Z]+ +10o +[0-3] +all' \
  'lock_waiter +MUTEX .*@0x[0-9a-f]+' 'cond_waiter +CONDVAR'
expect final_detail_ipc_client "详情框：IPC 阻塞目标与运行时长" \
  'QNX (SEND|REPLY) → ipc_server\([0-9]+\) ch[0-9]+' '[0-9]{2}:[0-9]{2}:[0-9]{2}'
# 服务端有两个通道：ch1 上挂着 SEND 客户端（snd 1），ch2 上有被挂起未回复的 REPLY 客户端（rep 1）
expect final_threads_ipc_server "服务端：RECEIVE 与通道队列" 'RECEIVE on ch[0-9]+' 'ch[0-9]+ snd 1' 'ch[0-9]+ (rcv [0-9]+ )?rep 1'
expect final_cores "C 视图：按核分组" 'C0 .*burn_cpu0\[mc_burner\][^*]*\*' 'C1 .*burn_cpu1\[mc_burner\][^*]*20f\*'
expect final_rtsafe "--rt-safe：徽章与线程优先级" 'QNX rt-safe 5r' 'SIGWAIT +5r'
grep -q -E 'shmem' "$EVID/final_rtsafe_screen.txt" && ok "磁盘面板含 /dev/shmem" || bad "磁盘面板缺 /dev/shmem"
# 截图/视频不得出现第三方商标（CPU 型号由 custom_cpu_name 替换为中性名称）
if grep -l -i 'intel' "$EVID"/final_*_screen.txt >/dev/null 2>&1; then bad "截图中出现 Intel 字样"
else grep -q 'QEMU x86_64' "$EVID/final_rtsafe_screen.txt" && ok "CPU 名称为中性的 QEMU x86_64" || bad "CPU 名称未替换"; fi
# 越界绘制检查：每一行首尾都必须是框线字符（文字越过右边框会折行破坏下一行的左边框）
for t in final_threads_mc_burner final_detail_ipc_client final_threads_ipc_server final_cores final_rtsafe; do
  python3 "$REPO_ROOT/scripts/check_screen_borders.py" "$EVID/${t}_screen.txt" 160 >/dev/null && ok "$t 边框完整（160x45）" || bad "$t 越界绘制（160x45）"
done
for t in final_small_threads final_small_cores; do
  python3 "$REPO_ROOT/scripts/check_screen_borders.py" "$EVID/${t}_screen.txt" 80 >/dev/null && ok "$t 边框完整（80x24）" || bad "$t 越界绘制（80x24）"
done

step "结果"
if [ "$fails" -eq 0 ]; then echo "[ALL PASS]"; else echo "[$fails 项失败]"; fi
exit "$fails"
