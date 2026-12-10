#!/usr/bin/env bash
# 无界面启动 QNX 8.0 QEMU（KVM 优先），SSH 转发 127.0.0.1:${QNX_SSH_PORT} -> 10.0.2.15:22
# 用法：run_qemu.sh start|stop|status|ssh [命令]
# 说明：实测在无 KVM 的 TCG 模式下，镜像中的 sshd 启动时出现 Memory fault，因此默认要求 KVM；
#       设置 FORCE_TCG=1 可强制使用 TCG（仅用于排查）。
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
PIDF="$QNX_IMG_DIR/output/qemu.pid"
CONSOLE="$QNX_IMG_DIR/output/qemu_console.log"

running() { [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; }

start() {
  if running; then echo "[INFO] QEMU 已在运行 (pid $(cat "$PIDF"))"; return 0; fi
  cd "$QNX_IMG_DIR" || { echo "[ERROR] 镜像目录不存在: $QNX_IMG_DIR"; return 1; }
  [ -f output/ifs.bin ] && [ -f output/disk-qemu.vmdk ] || { echo "[ERROR] 缺少镜像，先运行 build_image.sh"; return 1; }
  local smp="${QEMU_SMP:-4}" mem="${QEMU_MEM:-2048}"
  local accel=()
  if [ -w /dev/kvm ] && [ "${FORCE_TCG:-0}" != 1 ]; then
    accel=(-enable-kvm -cpu host)
  elif [ "${FORCE_TCG:-0}" = 1 ]; then
    accel=(-cpu max); smp="${QEMU_SMP:-2}"
    echo "[WARN] 使用 TCG：实测 sshd 可能崩溃" >&2
  else
    echo "[ERROR] 当前用户 $(id -un) 对 /dev/kvm 无写权限。请加入 kvm 组，或以 root 运行并设置 QNX_HOME_DIR" >&2
    return 1
  fi
  echo "[INFO] 启动 QEMU: smp=$smp mem=${mem}M accel=${accel[*]}"
  qemu-system-x86_64 "${accel[@]}" -smp "$smp" -m "$mem" \
    -kernel output/ifs.bin \
    -drive file=output/disk-qemu.vmdk,if=ide,id=drv0 \
    -netdev user,id=net0,hostfwd=tcp:127.0.0.1:${QNX_SSH_PORT}-10.0.2.15:22 \
    -device virtio-net-pci,netdev=net0 \
    -object rng-random,filename=/dev/urandom,id=rng0 -device virtio-rng-pci,rng=rng0 \
    -display none -serial file:"$CONSOLE" \
    -pidfile "$PIDF" -daemonize || { echo "[ERROR] QEMU 启动失败"; return 1; }
  echo "[INFO] 等待 SSH 就绪（最长 ${BOOT_TIMEOUT:-300}s）..."
  local t0=$SECONDS
  while (( SECONDS - t0 < ${BOOT_TIMEOUT:-300} )); do
    if qnx_ssh true 2>/dev/null; then echo "[OK] SSH 就绪，用时 $((SECONDS - t0))s"; return 0; fi
    sleep 3
  done
  echo "[ERROR] SSH 超时，控制台末尾："; tail -20 "$CONSOLE"; return 1
}

stop() {
  if running; then
    kill "$(cat "$PIDF")"; sleep 2
    running && kill -9 "$(cat "$PIDF")"
    echo "[INFO] 已停止"
  else
    echo "[INFO] 未运行"
  fi
}

case "${1:-status}" in
  start) start ;;
  stop) stop ;;
  status) if running; then echo "running pid $(cat "$PIDF")"; else echo "stopped"; fi ;;
  ssh) shift; qnx_ssh "$@" ;;
  *) echo "用法: $0 start|stop|status|ssh [cmd]"; exit 2 ;;
esac
