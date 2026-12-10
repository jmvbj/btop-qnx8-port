#!/bin/sh
# 在 QNX 目标机内运行：采集系统基线信息（用于证据与交叉核对）
echo "== uname =="; uname -a
echo "== pidin info =="; pidin info
echo "== 进程数 =="; pidin -f a | sort -u | wc -l
echo "== PID 1 (procnto) 的线程: tid 优先级 状态 CPU =="; pidin -p 1 -f "aibhJ" | head -12
echo "== 磁盘 =="; df -h
echo "== /dev/shmem =="; ls -la /dev/shmem | head -5
echo "== 网络 =="; ifconfig vtnet0 2>/dev/null || ifconfig
echo "== 资源管理器示例（pidin -f aN）=="; pidin -f "aN" | head -25
