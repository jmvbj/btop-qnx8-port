#!/usr/bin/env bash
# 补充探测：threadctl / runmask / num_cpu 相关定义
I=/home/xie/qnx800/target/qnx/usr/include
echo "== procfs_threadctl =="; sed -n '98,110p' "$I/sys/procfs.h"
echo "== DCMD_PROC_THREADCTL 注释 =="; sed -n '376,388p' "$I/sys/procfs.h"
echo "== neutrino.h _NTO_TCTL_* 与 RMSK =="; sed -n '425,500p' "$I/sys/neutrino.h"
echo "== syspage num_cpu =="; grep -n -E 'num_cpu' "$I/sys/syspage.h" | head -5
echo "== CPU 时间相关：ClockId / CLOCK_THREADCPUTIME / _NTO_TCTL =="; grep -n -E 'ClockId|ClockTime\(' "$I/sys/neutrino.h" | head -8
