/*
 * qnx_mc_demo.c - demo programs for btop-qnx8-port (QNX OS 8.0)
 *
 * One source builds three programs, selected by a macro, so they have distinct names in btop:
 *   -DROLE_SERVER  -> ipc_server : message passing server at SCHED_FIFO 40
 *   -DROLE_CLIENT  -> ipc_client : held by the server (REPLY) or sending to a channel nobody receives on (SEND)
 *   -DROLE_BURNER  -> mc_burner  : pinned and unpinned busy threads, plus MUTEX / CONDVAR waiters
 *
 * All programs run until they get a signal.
 * SPDX-License-Identifier: Apache-2.0
 */
#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/dispatch.h>
#include <sys/iomsg.h>
#include <sys/neutrino.h>
#include <sys/syspage.h>

#define DEMO_NAME       "ipc_demo"
#define DEMO_BUSY_FILE  "/tmp/ipc_demo_busy"
#define DEMO_MSG_HOLD   0x1001u  /* above _IO_MAX, so it never collides with I/O messages */

typedef struct {
	uint16_t type;
	uint16_t subtype;
	uint32_t value;
} demo_msg_t;

static inline void set_sched(int policy, int prio, const char *who) {
	struct sched_param sp;
	memset(&sp, 0, sizeof(sp));
	sp.sched_priority = prio;
	int rc = pthread_setschedparam(pthread_self(), policy, &sp);
	if (rc != EOK) {
		fprintf(stderr, "[%s] pthread_setschedparam(%d, %d) failed: %s\n", who, policy, prio, strerror(rc));
	}
}

static inline void set_name(const char *name) {
	int rc = pthread_setname_np(pthread_self(), name);
	if (rc != EOK) {
		fprintf(stderr, "pthread_setname_np(%s) failed: %s\n", name, strerror(rc));
	}
}

#if defined(ROLE_SERVER)
/* ---------------------------------------------------------------------------
 * ipc_server: main thread at FIFO 40 receives on a named channel and never replies to "hold"
 * requests, so clients stay in REPLY. A second channel is never received on, for the SEND demo.
 * ------------------------------------------------------------------------- */
typedef union {
	uint16_t        type;
	struct _pulse   pulse;
	demo_msg_t      demo;
} server_msg_t;

int main(void) {
	set_name("srv_receive");
	set_sched(SCHED_FIFO, 40, "ipc_server");

	/* Channel without MsgReceive: clients sending to it stay in SEND */
	int busy_chid = ChannelCreate(0);
	if (busy_chid == -1) {
		perror("ChannelCreate");
		return 1;
	}
	FILE *f = fopen(DEMO_BUSY_FILE, "w");
	if (f == NULL) {
		perror("fopen " DEMO_BUSY_FILE);
		return 1;
	}
	fprintf(f, "%d %d\n", getpid(), busy_chid);
	fclose(f);

	name_attach_t *att = name_attach(NULL, DEMO_NAME, 0);
	if (att == NULL) {
		perror("name_attach");
		return 1;
	}
	printf("[ipc_server] pid=%d chid=%d busy_chid=%d\n", getpid(), att->chid, busy_chid);
	fflush(stdout);

	unsigned held = 0;
	for (;;) {
		server_msg_t msg;
		int rcvid = MsgReceive(att->chid, &msg, sizeof(msg), NULL);
		if (rcvid == -1) {
			perror("MsgReceive");
			continue;
		}
		if (rcvid == 0) {
			/* Pulse: release the connection when a client disconnects */
			if (msg.pulse.code == _PULSE_CODE_DISCONNECT) {
				ConnectDetach(msg.pulse.scoid);
			}
			continue;
		}
		if (msg.type == _IO_CONNECT) {
			/* Connect request sent by name_open(), must be answered with EOK */
			MsgReply(rcvid, EOK, NULL, 0);
			continue;
		}
		if (msg.type > _IO_BASE and msg.type <= _IO_MAX) {
			MsgError(rcvid, ENOSYS);
			continue;
		}
		if (msg.demo.type == DEMO_MSG_HOLD) {
			/* Deliberately no reply: the client stays in REPLY */
			held++;
			printf("[ipc_server] holding request %u (rcvid=%d)\n", held, rcvid);
			fflush(stdout);
			continue;
		}
		MsgError(rcvid, ENOSYS);
	}
}

#elif defined(ROLE_CLIENT)
/* ---------------------------------------------------------------------------
 * ipc_client [reply|send]
 *   reply: connect to the named channel and send a "hold" request -> REPLY
 *   send : connect to the channel the server never receives on and send -> SEND
 * ------------------------------------------------------------------------- */
int main(int argc, char **argv) {
	const char *mode = (argc > 1) ? argv[1] : "reply";
	int coid = -1;

	for (int retry = 0; retry < 50 and coid == -1; retry++) {
		if (strcmp(mode, "send") == 0) {
			FILE *f = fopen(DEMO_BUSY_FILE, "r");
			int pid = 0, chid = 0;
			if (f != NULL) {
				if (fscanf(f, "%d %d", &pid, &chid) != 2) {
					pid = 0;
				}
				fclose(f);
			}
			if (pid > 0) {
				coid = ConnectAttach(0, pid, chid, _NTO_SIDE_CHANNEL, 0);
			}
		} else {
			coid = name_open(DEMO_NAME, 0);
		}
		if (coid == -1) {
			usleep(100 * 1000);
		}
	}
	if (coid == -1) {
		fprintf(stderr, "[ipc_client %s] cannot connect to the server: %s\n", mode, strerror(errno));
		return 1;
	}

	set_name(strcmp(mode, "send") == 0 ? "cli_send_blocked" : "cli_reply_blocked");
	printf("[ipc_client %s] pid=%d coid=%d, calling MsgSend\n", mode, getpid(), coid);
	fflush(stdout);

	demo_msg_t m = { .type = DEMO_MSG_HOLD, .subtype = 0, .value = (uint32_t)getpid() };
	if (MsgSend(coid, &m, sizeof(m), NULL, 0) == -1) {
		fprintf(stderr, "[ipc_client %s] MsgSend failed: %s\n", mode, strerror(errno));
		return 1;
	}
	return 0;
}

#elif defined(ROLE_BURNER)
/* ---------------------------------------------------------------------------
 * mc_burner: multicore demo
 *   burn_cpu0   : pinned to CPU 0, SCHED_RR 10, 60% duty cycle
 *   burn_cpu1   : pinned to CPU 1, SCHED_FIFO 20, 60% duty cycle
 *   burn_float  : not pinned, SCHED_OTHER 10, 60% duty cycle
 *   lock_owner  : holds a mutex and sleeps (NANOSLEEP)
 *   lock_waiter : waits for that mutex (MUTEX)
 *   cond_waiter : waits on a condition variable (CONDVAR)
 * ------------------------------------------------------------------------- */
static pthread_mutex_t demo_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t cond_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t  demo_cond = PTHREAD_COND_INITIALIZER;

typedef struct {
	const char *name;
	int         policy;
	int         prio;
	int         cpu;      /* -1: not pinned */
} burn_cfg_t;

static uint64_t now_ns(void) {
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

static void *burn_thread(void *arg) {
	const burn_cfg_t *cfg = arg;
	set_name(cfg->name);
	set_sched(cfg->policy, cfg->prio, cfg->name);
	if (cfg->cpu >= 0) {
		uintptr_t mask = (uintptr_t)1u << cfg->cpu;
		if (ThreadCtl(_NTO_TCTL_RUNMASK, (void *)mask) == -1) {
			fprintf(stderr, "[%s] ThreadCtl(RUNMASK=0x%lx) failed: %s\n", cfg->name, (unsigned long)mask, strerror(errno));
		}
	}
	for (;;) {
		const uint64_t end = now_ns() + 60ull * 1000000ull;
		while (now_ns() < end) {
			__asm__ volatile("pause");
		}
		usleep(40 * 1000);
	}
	return NULL;
}

static void *lock_owner(void *arg) {
	(void)arg;
	set_name("lock_owner");
	pthread_mutex_lock(&demo_lock);
	for (;;) {
		sleep(3600);
	}
	return NULL;
}

static void *lock_waiter(void *arg) {
	(void)arg;
	set_name("lock_waiter");
	usleep(200 * 1000);   /* let lock_owner take the lock first */
	pthread_mutex_lock(&demo_lock);
	pthread_mutex_unlock(&demo_lock);
	return NULL;
}

static void *cond_waiter(void *arg) {
	(void)arg;
	set_name("cond_waiter");
	pthread_mutex_lock(&cond_lock);
	for (;;) {
		pthread_cond_wait(&demo_cond, &cond_lock);
	}
	return NULL;
}

int main(void) {
	static burn_cfg_t cfgs[] = {
		{ "burn_cpu0",  SCHED_RR,    10, 0 },
		{ "burn_cpu1",  SCHED_FIFO,  20, 1 },
		{ "burn_float", SCHED_OTHER, 10, -1 },
	};
	const int ncpu = _syspage_ptr->num_cpu;
	set_name("burner_main");

	pthread_t tids[6];
	int n = 0;
	for (size_t i = 0; i < sizeof(cfgs) / sizeof(cfgs[0]); i++) {
		if (cfgs[i].cpu >= ncpu) {
			fprintf(stderr, "[mc_burner] only %d CPUs, skipping %s\n", ncpu, cfgs[i].name);
			continue;
		}
		int rc = pthread_create(&tids[n], NULL, burn_thread, &cfgs[i]);
		if (rc != EOK) {
			fprintf(stderr, "pthread_create(%s) failed: %s\n", cfgs[i].name, strerror(rc));
			continue;
		}
		n++;
	}
	void *(*blockers[])(void *) = { lock_owner, lock_waiter, cond_waiter };
	for (size_t i = 0; i < 3; i++) {
		int rc = pthread_create(&tids[n], NULL, blockers[i], NULL);
		if (rc != EOK) {
			fprintf(stderr, "pthread_create(blocker %zu) failed: %s\n", i, strerror(rc));
			continue;
		}
		n++;
	}
	printf("[mc_burner] pid=%d ncpu=%d threads=%d\n", getpid(), ncpu, n + 1);
	fflush(stdout);
	for (int i = 0; i < n; i++) {
		pthread_join(tids[i], NULL);
	}
	return 0;
}

#else
#error "define one of ROLE_SERVER, ROLE_CLIENT or ROLE_BURNER"
#endif
