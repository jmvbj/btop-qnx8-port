/*
 * asinfo_stress.c - minimal reproducer: query every process through /proc while processes exit (QNX OS 8.0, needs root)
 *
 * Usage: asinfo_stress <info|asinfo> <seconds> [reader_threads, default 3]
 *   info   : each reader calls DCMD_PROC_INFO on every /proc/<pid>/ctl (control run)
 *   asinfo : the same, plus DCMD_PROC_ASINFO (what btop's process list does for the memory column)
 * A churn thread keeps forking short-lived children (4 at a time, each lives 0-3 ms), so readers often
 * hit a process whose address space is being torn down.
 * Prints one progress line every 5 s; if the system stops, the last line shows how long it survived.
 * SPDX-License-Identifier: Apache-2.0
 */
#include <devctl.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/procfs.h>
#include <sys/wait.h>

static int use_asinfo;
static atomic_int stop_flag;
static atomic_ullong n_info, n_asinfo, n_fail, n_forks;

/* Reader thread: walk /proc and query every process */
static void *reader(void *arg) {
	(void)arg;
	char path[64];
	while (not atomic_load(&stop_flag)) {
		DIR *d = opendir("/proc");
		if (d == NULL) {
			fprintf(stderr, "opendir /proc: %s\n", strerror(errno));
			atomic_store(&stop_flag, 1);
			break;
		}
		struct dirent *e;
		while ((e = readdir(d)) != NULL) {
			if (e->d_name[0] < '1' or e->d_name[0] > '9') continue;
			snprintf(path, sizeof(path), "/proc/%s/ctl", e->d_name);
			int fd = open(path, O_RDONLY);
			if (fd == -1) { atomic_fetch_add(&n_fail, 1); continue; }
			procfs_info info;
			memset(&info, 0, sizeof(info));
			if (devctl(fd, DCMD_PROC_INFO, &info, sizeof(info), NULL) == EOK) atomic_fetch_add(&n_info, 1);
			else atomic_fetch_add(&n_fail, 1);
			if (use_asinfo) {
				procfs_asinfo as;
				memset(&as, 0, sizeof(as));
				if (devctl(fd, DCMD_PROC_ASINFO, &as, sizeof(as), NULL) == EOK) atomic_fetch_add(&n_asinfo, 1);
				else atomic_fetch_add(&n_fail, 1);
			}
			close(fd);
		}
		closedir(d);
	}
	return NULL;
}

/* Churn thread: fork 4 children per round; each lives 0-3 ms, then exits */
static void *churn(void *arg) {
	(void)arg;
	unsigned seed = 1;
	while (not atomic_load(&stop_flag)) {
		pid_t kids[4];
		int n = 0;
		for (int i = 0; i < 4; i++) {
			const useconds_t life = (useconds_t)(rand_r(&seed) % 3000);
			pid_t p = fork();
			if (p == 0) {
				usleep(life);
				_exit(0);
			}
			if (p > 0) kids[n++] = p;
			else fprintf(stderr, "fork: %s\n", strerror(errno));
		}
		for (int i = 0; i < n; i++) {
			if (waitpid(kids[i], NULL, 0) == -1) fprintf(stderr, "waitpid: %s\n", strerror(errno));
		}
		atomic_fetch_add(&n_forks, (unsigned long long)n);
	}
	return NULL;
}

int main(int argc, char **argv) {
	if (argc < 3 or (strcmp(argv[1], "info") != 0 and strcmp(argv[1], "asinfo") != 0)) {
		fprintf(stderr, "usage: %s <info|asinfo> <seconds> [reader_threads]\n", argv[0]);
		return 2;
	}
	use_asinfo = (strcmp(argv[1], "asinfo") == 0);
	const int seconds = atoi(argv[2]);
	int nreaders = (argc > 3) ? atoi(argv[3]) : 3;
	if (seconds <= 0 or nreaders < 1 or nreaders > 16) {
		fprintf(stderr, "seconds must be > 0, reader_threads 1..16\n");
		return 2;
	}
	setvbuf(stdout, NULL, _IOLBF, 0);
	printf("mode=%s seconds=%d readers=%d\n", argv[1], seconds, nreaders);

	pthread_t th[17];
	int started = 0;
	int rc = pthread_create(&th[started], NULL, churn, NULL);
	if (rc != EOK) { fprintf(stderr, "pthread_create: %s\n", strerror(rc)); return 1; }
	started++;
	for (int i = 0; i < nreaders; i++) {
		rc = pthread_create(&th[started], NULL, reader, NULL);
		if (rc != EOK) { fprintf(stderr, "pthread_create: %s\n", strerror(rc)); atomic_store(&stop_flag, 1); break; }
		started++;
	}

	for (int t = 5; t <= seconds and not atomic_load(&stop_flag); t += 5) {
		sleep(5);
		printf("t=%ds info=%llu asinfo=%llu fail=%llu forks=%llu\n", t,
			(unsigned long long)atomic_load(&n_info), (unsigned long long)atomic_load(&n_asinfo),
			(unsigned long long)atomic_load(&n_fail), (unsigned long long)atomic_load(&n_forks));
	}
	atomic_store(&stop_flag, 1);
	for (int i = 0; i < started; i++) pthread_join(th[i], NULL);
	printf("done\n");
	return 0;
}
