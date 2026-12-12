#!/bin/sh
# Runs on the QNX target: collect basic system information (evidence and cross-checks)
echo "== uname =="; uname -a
echo "== pidin info =="; pidin info
echo "== process count =="; pidin -f a | sort -u | wc -l
echo "== threads of PID 1 (procnto) with runmasks =="; pidin -p 1 -f "aibhJ" | head -12
echo "== disks =="; df -h
echo "== /dev/shmem =="; ls -la /dev/shmem | head -5
echo "== network =="; ifconfig vtnet0 2>/dev/null || ifconfig
echo "== processes (pidin -f aN) =="; pidin -f "aN" | head -25
