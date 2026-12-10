#!/usr/bin/env bash
# 用 mkqnximage 构建 QNX 8.0 x86_64 QEMU 镜像（只构建；启动用 run_qemu.sh）
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_sdp

mkdir -p "$(dirname "$QNX_SSH_KEY")" "$QNX_IMG_DIR"
chmod 700 "$(dirname "$QNX_SSH_KEY")"
[ -f "$QNX_SSH_KEY" ] || ssh-keygen -q -t ed25519 -N '' -f "$QNX_SSH_KEY" -C qnx-qemu

cd "$QNX_IMG_DIR"
# --cpu=4            QNX 侧 4 核（mkqnximage 上限 4），用于多核演示
# --ram=2G           客户机内存
# --ip=10.0.2.15     QEMU user 网络的默认客户机地址，run_qemu.sh 按此转发端口
# --ssh-ident        写入 root 的 authorized_keys
# --secure-procfs=no 允许 root 读取其他进程的 /proc（btop 需要）
mkqnximage --type=qemu --arch=x86_64 --noprompt --force \
  --hostname=qnx8 --cpu=4 --ram=2G \
  --ip=10.0.2.15 \
  --ssh-ident="$QNX_SSH_KEY.pub" \
  --data-size=512 --sys-size=256 \
  --secure-procfs=no \
  --build 2>&1 | tail -25

ls -la output/ifs.bin output/disk-qemu.vmdk
