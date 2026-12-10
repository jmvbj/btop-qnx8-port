#!/bin/sh
# 在 QNX 内运行：查看 btop 退出原因
echo "== 输出文件 =="; ls -la /tmp/btop_tty.out
echo "== 输出内容（去掉转义序列）=="; sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' /tmp/btop_tty.out | tr -d '\r' | grep -v '^$' | tail -20
echo "== 日志文件 =="
for f in $HOME/.local/state/btop.log /root/.local/state/btop.log /tmp/btop.log; do [ -f "$f" ] && { echo "--- $f"; tail -30 "$f"; }; done
echo "== HOME / TERM / 语言 =="; echo "HOME=$HOME TERM=$TERM LANG=$LANG LC_ALL=$LC_ALL"
echo "== 主题/配置目录 =="; ls -la /usr/share/btop /usr/local/share/btop 2>&1 | head
