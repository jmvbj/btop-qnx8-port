#!/bin/sh
# 查看 procnto（PID 1）各线程 sutime 的输出格式
pidin -p 1 -F "%b %z" 2>&1 | head -8
echo "--- 行数"
pidin -p 1 -F "%b %z" | wc -l
