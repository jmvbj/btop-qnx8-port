#!/usr/bin/env bash
# Build a QNX 8.0 x86_64 QEMU image with mkqnximage (build only; start it with run_qemu.sh)
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_sdp

mkdir -p "$(dirname "$QNX_SSH_KEY")" "$QNX_IMG_DIR"
chmod 700 "$(dirname "$QNX_SSH_KEY")"
[ -f "$QNX_SSH_KEY" ] || ssh-keygen -q -t ed25519 -N '' -f "$QNX_SSH_KEY" -C qnx-qemu

cd "$QNX_IMG_DIR"
# --cpu=4            4 CPUs in QNX (mkqnximage maximum), for the multicore demo
# --ram=2G           guest memory
# --ip=10.0.2.15     default guest address of QEMU user networking; run_qemu.sh forwards to it
# --ssh-ident        installed as root's authorized_keys
# --secure-procfs=no lets root read other processes' /proc entries (btop needs this)
mkqnximage --type=qemu --arch=x86_64 --noprompt --force \
  --hostname=qnx8 --cpu=4 --ram=2G \
  --ip=10.0.2.15 \
  --ssh-ident="$QNX_SSH_KEY.pub" \
  --data-size=512 --sys-size=256 \
  --secure-procfs=no \
  --build 2>&1 | tail -25

ls -la output/ifs.bin output/disk-qemu.vmdk
