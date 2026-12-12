#!/usr/bin/env bash
# Start QNX 8.0 in headless QEMU with KVM; SSH forwarded 127.0.0.1:${QNX_SSH_PORT} -> 10.0.2.15:22
# Usage: run_qemu.sh start|stop|status|ssh [command]
# Without KVM (TCG) sshd in this image crashed with a Memory fault at boot in our tests, so KVM is required;
# FORCE_TCG=1 forces TCG (for troubleshooting only).
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
PIDF="$QNX_IMG_DIR/output/qemu.pid"
CONSOLE="$QNX_IMG_DIR/output/qemu_console.log"

running() { [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; }

start() {
  if running; then echo "[INFO] QEMU already running (pid $(cat "$PIDF"))"; return 0; fi
  cd "$QNX_IMG_DIR" || { echo "[ERROR] image directory not found: $QNX_IMG_DIR"; return 1; }
  [ -f output/ifs.bin ] && [ -f output/disk-qemu.vmdk ] || { echo "[ERROR] no image, run build_image.sh first"; return 1; }
  local smp="${QEMU_SMP:-4}" mem="${QEMU_MEM:-2048}"
  local accel=()
  if [ -w /dev/kvm ] && [ "${FORCE_TCG:-0}" != 1 ]; then
    accel=(-enable-kvm -cpu host)
  elif [ "${FORCE_TCG:-0}" = 1 ]; then
    accel=(-cpu max); smp="${QEMU_SMP:-2}"
    echo "[WARN] using TCG: sshd may crash (seen in our tests)" >&2
  else
    echo "[ERROR] user $(id -un) cannot write /dev/kvm. Join the kvm group, or run as root with QNX_HOME_DIR set" >&2
    return 1
  fi
  echo "[INFO] starting QEMU: smp=$smp mem=${mem}M accel=${accel[*]}"
  qemu-system-x86_64 "${accel[@]}" -smp "$smp" -m "$mem" \
    -kernel output/ifs.bin \
    -drive file=output/disk-qemu.vmdk,if=ide,id=drv0 \
    -netdev user,id=net0,hostfwd=tcp:127.0.0.1:${QNX_SSH_PORT}-10.0.2.15:22 \
    -device virtio-net-pci,netdev=net0 \
    -object rng-random,filename=/dev/urandom,id=rng0 -device virtio-rng-pci,rng=rng0 \
    -display none -serial file:"$CONSOLE" \
    -pidfile "$PIDF" -daemonize || { echo "[ERROR] QEMU failed to start"; return 1; }
  echo "[INFO] waiting for SSH (up to ${BOOT_TIMEOUT:-300}s)..."
  local t0=$SECONDS
  while (( SECONDS - t0 < ${BOOT_TIMEOUT:-300} )); do
    if qnx_ssh true 2>/dev/null; then echo "[OK] SSH ready after $((SECONDS - t0))s"; return 0; fi
    sleep 3
  done
  echo "[ERROR] SSH timeout, end of console log:"; tail -20 "$CONSOLE"; return 1
}

stop() {
  if running; then
    kill "$(cat "$PIDF")"; sleep 2
    running && kill -9 "$(cat "$PIDF")"
    echo "[INFO] stopped"
  else
    echo "[INFO] not running"
  fi
}

case "${1:-status}" in
  start) start ;;
  stop) stop ;;
  status) if running; then echo "running pid $(cat "$PIDF")"; else echo "stopped"; fi ;;
  ssh) shift; qnx_ssh "$@" ;;
  *) echo "usage: $0 start|stop|status|ssh [cmd]"; exit 2 ;;
esac
