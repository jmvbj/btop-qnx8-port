#!/bin/sh
# 在 QNX 内验证 /proc/vm/stats 中共享内存计数是否随 /dev/shmem 对象变化
show() { grep -E 'page_count|pages_free|cache_shmem|cache_object|shmem' /proc/vm/stats | tr '\n' ' '; echo; }
echo "== 之前 =="; show
dd if=/dev/zero of=/dev/shmem/btop_probe bs=1048576 count=16 2>/dev/null
echo "== 写入 16MiB /dev/shmem/btop_probe 之后 =="; show
ls -la /dev/shmem/btop_probe
rm -f /dev/shmem/btop_probe
echo "== 删除之后 =="; show
echo "== vm/stats 全部字段名 =="; sed 's/=.*//' /proc/vm/stats | tr '\n' ' '; echo
