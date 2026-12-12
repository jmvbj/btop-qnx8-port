#!/usr/bin/env bash
# Shared settings, sourced by the other scripts. Every path can be overridden by an environment variable.
#
# QNX_HOME_DIR  home directory holding qnx800 / qnx_images / .ssh (set it to the normal user's home when running as root)
# QNX_SDP_ENV   path of qnxsdp-env.sh
# QNX_IMG_DIR   mkqnximage image directory
# QNX_SSH_KEY   private key for root on the QNX VM
# QNX_SSH_PORT  forwarded port on the host

# If HOME is invalid (under WSL it can be inherited from Windows as "C:Users..."), fall back to the passwd entry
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
  [ -f "$QNX_SDP_ENV" ] || { echo "[ERROR] QNX SDP environment script not found: $QNX_SDP_ENV (set QNX_SDP_ENV)" >&2; return 1; }
  # shellcheck disable=SC1090
  source "$QNX_SDP_ENV" >/dev/null
}

qnx_ssh() { ssh "${QNX_SSH_OPTS[@]}" -p "$QNX_SSH_PORT" root@127.0.0.1 "$@"; }
qnx_scp() { scp "${QNX_SSH_OPTS[@]}" -P "$QNX_SSH_PORT" -q "$@"; }
