#!/bin/sh
# 查看 QNX 目标机 /tmp、/system 的实际位置与挂载
ls -ld /tmp /system /var
mount
echo "--- /tmp 中重启前留下的文件（btop_tty.out 是上次启动前的测试产物）"
ls -la /tmp/btop_tty.out /tmp/ipc_server.log 2>&1
echo "--- 启动时间"; pidin info | head -1
