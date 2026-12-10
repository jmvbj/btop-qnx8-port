#!/usr/bin/env bash
export HOME=/home/xie
source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
for o in cpu tcg ip root users secure-procfs sys-size data-size; do mkqnximage --help=$o 2>&1 | sed -n '2,14p'; echo; done
echo "===== qemu/runimage ====="
cat "$HOME/qnx800/host/common/mkqnximage/qemu/runimage"
