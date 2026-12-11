/* 最小 QNX 8.0 程序模板：打印系统信息、CPU 数与自身调度参数 */
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <string.h>
#include <sys/syspage.h>
#include <sys/utsname.h>

int main(void) {
	struct utsname u;
	if (uname(&u) == -1) {
		perror("uname");
		return 1;
	}
	int policy = 0;
	struct sched_param sp;
	memset(&sp, 0, sizeof(sp));
	int rc = pthread_getschedparam(pthread_self(), &policy, &sp);
	if (rc != EOK) {
		fprintf(stderr, "pthread_getschedparam: %s\n", strerror(rc));
		return 1;
	}
	printf("hello from %s %s %s, %u CPUs, priority %d policy %d\n",
		u.sysname, u.release, u.machine, (unsigned)_syspage_ptr->num_cpu, sp.sched_priority, policy);
	return 0;
}
