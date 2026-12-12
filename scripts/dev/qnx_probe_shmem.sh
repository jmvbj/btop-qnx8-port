#!/bin/sh
# Runs on QNX: check that the shared memory counters in /proc/vm/stats follow /dev/shmem objects
show() { grep -E 'page_count|pages_free|cache_shmem|cache_object|shmem' /proc/vm/stats | tr '\n' ' '; echo; }
echo "== before =="; show
dd if=/dev/zero of=/dev/shmem/btop_probe bs=1048576 count=16 2>/dev/null
echo "== after writing 16 MiB to /dev/shmem/btop_probe =="; show
ls -la /dev/shmem/btop_probe
rm -f /dev/shmem/btop_probe
echo "== after removing it =="; show
echo "== all vm/stats fields =="; sed 's/=.*//' /proc/vm/stats | tr '\n' ' '; echo
