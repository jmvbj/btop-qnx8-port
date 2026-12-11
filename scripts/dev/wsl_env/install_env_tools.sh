#!/usr/bin/env bash
# 在 WSL 中安装 QNX 开发环境的便捷命令（~/bin）与新项目模板（~/qnx-projects/hello）
# 这些命令只是对 ~/btop-qnx8-port/scripts 中正式脚本的薄封装
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLS="$HOME/btop-qnx8-port/scripts"
[ -f "$TOOLS/common.sh" ] || { echo "[ERROR] 找不到 $TOOLS/common.sh" >&2; exit 1; }
mkdir -p "$HOME/bin" "$HOME/qnx-projects"

write_cmd() { # 名称 内容
  printf '#!/usr/bin/env bash\n%s\n' "$2" > "$HOME/bin/$1"
  chmod 755 "$HOME/bin/$1"
  echo "[OK] ~/bin/$1"
}
write_cmd qnxvm   "# 启停 QNX 8.0 虚拟机：qnxvm start|stop|status|ssh [命令]
exec \"$TOOLS/run_qemu.sh\" \"\$@\""
write_cmd qnxssh  "# 登录 QNX 虚拟机（root），或在其中执行命令：qnxssh [命令]
source \"$TOOLS/common.sh\"
if [ \$# -eq 0 ]; then exec ssh \"\${QNX_SSH_OPTS[@]}\" -t -p \"\$QNX_SSH_PORT\" root@127.0.0.1; fi
exec ssh \"\${QNX_SSH_OPTS[@]}\" -p \"\$QNX_SSH_PORT\" root@127.0.0.1 \"\$@\""
write_cmd qnxcp   "# 把本地文件复制到 QNX 虚拟机：qnxcp <文件...> [目标目录，默认 /data/]
source \"$TOOLS/common.sh\"
[ \$# -ge 1 ] || { echo '用法: qnxcp <文件...> [/data/目录/]' >&2; exit 2; }
dest=/data/; args=(\"\$@\")
if [ \$# -ge 2 ] && [[ \"\${args[-1]}\" == /* ]]; then dest=\"\${args[-1]}\"; unset 'args[-1]'; fi
exec scp \"\${QNX_SSH_OPTS[@]}\" -P \"\$QNX_SSH_PORT\" \"\${args[@]}\" \"root@127.0.0.1:\$dest\""
write_cmd qnxexec "# 把本地脚本拷到 QNX 虚拟机执行：qnxexec <脚本> [参数...]
exec \"$TOOLS/qnx_exec.sh\" \"\$@\""

if [ ! -d "$HOME/qnx-projects/hello" ]; then
  cp -r "$SRC/hello" "$HOME/qnx-projects/hello"
  find "$HOME/qnx-projects/hello" -type f -exec sed -i 's/\r$//' {} +
  echo "[OK] ~/qnx-projects/hello"
else
  echo "[SKIP] ~/qnx-projects/hello 已存在，未覆盖"
fi
cp "$SRC/QNX_ENV.md" "$HOME/QNX_ENV.md" && sed -i 's/\r$//' "$HOME/QNX_ENV.md" && echo "[OK] ~/QNX_ENV.md"
