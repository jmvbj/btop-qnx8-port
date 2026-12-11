/*
 * perfsnap.c - 为开销测量输出纳秒级 CPU 时间快照（QNX OS 8.0，需 root）
 *
 * 用法：perfsnap <pid>
 * 输出一行：mono_ns=<单调时钟> proc_ns=<pid 的 utime+stime> procnto_work_ns=<procnto 非空闲线程 sutime 之和>
 *          idle_ns=<procnto 空闲线程 sutime 之和>
 * 说明：QNX 的 /proc 由 procnto 的线程处理，监控工具发出的 devctl() 的处理时间记在 procnto
 *      而不是调用者身上，因此测量开销时必须同时统计 procnto 的非空闲线程。
 * SPDX-License-Identifier: Apache-2.0
 */
#include <devctl.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/procfs.h>
#include <sys/syspage.h>

static int open_ctl(int pid) {
	char path[64];
	snprintf(path, sizeof(path), "/proc/%d/ctl", pid);
	int fd = open(path, O_RDONLY);
	if (fd == -1) fprintf(stderr, "open %s: %s\n", path, strerror(errno));
	return fd;
}

int main(int argc, char **argv) {
	if (argc != 2) {
		fprintf(stderr, "usage: %s <pid>\n", argv[0]);
		return 2;
	}
	const int pid = atoi(argv[1]);
	const unsigned ncpu = _syspage_ptr->num_cpu;
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	const uint64_t mono = (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;

	/* 目标进程的 utime + stime（纳秒） */
	int fd = open_ctl(pid);
	if (fd == -1) return 1;
	procfs_info info;
	memset(&info, 0, sizeof(info));
	int rc = devctl(fd, DCMD_PROC_INFO, &info, sizeof(info), NULL);
	close(fd);
	if (rc != EOK) {
		fprintf(stderr, "DCMD_PROC_INFO(%d): %s\n", pid, strerror(rc));
		return 1;
	}

	/* procnto：tid 1..ncpu 为各 CPU 的空闲线程，其余为内核/进程管理线程（含 /proc 服务） */
	fd = open_ctl(1);
	if (fd == -1) return 1;
	uint64_t idle = 0, work = 0;
	uint32_t next = 1;
	for (int guard = 0; guard < 4096; guard++) {
		procfs_status st;
		memset(&st, 0, sizeof(st));
		st.tid = next;
		if (devctl(fd, DCMD_PROC_TIDSTATUS, &st, sizeof(st), NULL) != EOK) break;
		if ((uint32_t)st.tid < next) break;
		if ((uint32_t)st.tid <= ncpu) idle += st.sutime;
		else work += st.sutime;
		next = (uint32_t)st.tid + 1;
	}
	close(fd);

	printf("mono_ns=%llu proc_ns=%llu procnto_work_ns=%llu idle_ns=%llu private_mem=%llu threads=%u\n",
		(unsigned long long)mono, (unsigned long long)(info.utime + info.stime),
		(unsigned long long)work, (unsigned long long)idle,
		(unsigned long long)info.private_mem, (unsigned)info.num_threads);
	return 0;
}
