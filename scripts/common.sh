#!/usr/bin/env bash
# 公共配置：被其他脚本 source。所有路径都可用环境变量覆盖。
#
# QNX_HOME_DIR  存放 qnx800 / qnx_images / .ssh 的用户主目录（以 root 运行 QEMU 时需指定为普通用户主目录）
# QNX_SDP_ENV   qnxsdp-env.sh 路径
# QNX_IMG_DIR   mkqnximage 镜像目录
# QNX_SSH_KEY   登录 QNX 虚拟机 root 的私钥
# QNX_SSH_PORT  宿主侧转发端口

# HOME 无效时（WSL 中可能被 Windows 环境变量污染为 "C:Users..."）回退到 passwd 记录
if [ -n "${QNX_HOME_DIR:-}" ]; then
  HOME="$QNX_HOME_DIR"
elif [ ! -d "${HOME:-}" ]; then
  HOME="$(getent passwd "$(id -un)" | cut -d: -f6)"
fi
export HOME

REPO_ROOT="${REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
QNX_SDP_ENV="${QNX_SDP_ENV:-$HOME/qnx800/qnxsdp-env.sh}"
QNX_IMG_DIR="${QNX_IMG_DIR:-$HOME/qnx_images/x86_64}"
QNX_SSH_KEY="${QNX_SSH_KEY:-$HOME/.ssh/id_ed25519_qnx}"
QNX_SSH_PORT="${QNX_SSH_PORT:-2222}"
QNX_SSH_OPTS=(-i "$QNX_SSH_KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5)

load_sdp() {
  [ -f "$QNX_SDP_ENV" ] || { echo "[ERROR] 找不到 QNX SDP 环境脚本: $QNX_SDP_ENV（可设置 QNX_SDP_ENV）" >&2; return 1; }
  # shellcheck disable=SC1090
  source "$QNX_SDP_ENV" >/dev/null
}

qnx_ssh() { ssh "${QNX_SSH_OPTS[@]}" -p "$QNX_SSH_PORT" root@127.0.0.1 "$@"; }
qnx_scp() { scp "${QNX_SSH_OPTS[@]}" -P "$QNX_SSH_PORT" -q "$@"; }
