#!/usr/bin/env bash
# 验证 ~/QNX_ENV.md 中的说法：便捷命令、模板构建运行、目标机目录属性、调试工具
set -uo pipefail
export PATH="$HOME/bin:$PATH"
fails=0
chk() { if eval "$2" >/dev/null 2>&1; then echo "[PASS] $1"; else echo "[FAIL] $1"; fails=$((fails+1)); fi; }

echo "== 登录 shell 的 PATH 是否含 ~/bin"
bash -lc 'echo "$PATH"' | tr ':' '\n' | grep -qx "$HOME/bin" && echo "[PASS] 登录 shell 自动加入 ~/bin" || echo "[INFO] 登录 shell 未加入 ~/bin"

source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
chk "qnxvm status" "qnxvm status | grep -q running"
chk "qnxssh 执行命令" "qnxssh uname -s | grep -q QNX"

echo "== hello 模板"
cd "$HOME/qnx-projects/hello" && make clean >/dev/null
chk "make (x86_64)" "make"
chk "make ARCH=aarch64le" "make ARCH=aarch64le && file build/aarch64le/hello | grep -q aarch64"
out="$(make run 2>&1 | tail -1)"; echo "  run: $out"
chk "make run 输出 hello from QNX" "echo '$out' | grep -q 'hello from QNX'"
chk "qnxexec 执行脚本" "printf 'echo exec_ok\n' > /tmp/t.sh && qnxexec /tmp/t.sh | grep -q exec_ok"

echo "== 目标机目录与工具"
chk "/data 可写" "qnxssh 'touch /data/.w && rm /data/.w'"
chk "/tmp 可写" "qnxssh 'touch /tmp/.w && rm /tmp/.w'"
qnxssh 'touch /system/.w 2>/dev/null && { rm /system/.w; echo "/system: writable"; } || echo "/system: read-only"'
qnxssh 'touch /proc/boot/.w 2>/dev/null && echo "/proc/boot: writable" || echo "/proc/boot: read-only"'
qnxssh 'df -h /tmp 2>/dev/null | tail -1; mount | grep -E " /tmp | /data " '
for t in slog2info pdebug qconn pidin hogs devb-eide; do qnxssh "command -v $t || ls /proc/boot/$t /system/bin/$t 2>/dev/null" | head -1 | sed "s/^/  $t: /"; done
qnxssh 'pidin -f aN | grep -E "qconn|pdebug"'
echo "失败项: $fails"
exit $fails
