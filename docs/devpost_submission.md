# Devpost submission text

Copy each section into the matching field of the Devpost form.

## Form fields

| Field | Value |
|---|---|
| Project name | btop-qnx8-port: see QNX threads, IPC and CPU placement live |
| Tagline | A live terminal view of every QNX thread: what it waits for, where it runs, at which priority |
| Category | Open-Source Contribution & Ports |
| Repository | https://github.com/jmvbj/btop-qnx8-port |
| Upstream project | https://github.com/aristocratos/btop (official QNX port: https://github.com/qnx-ports/btop) |
| Pull requests | https://github.com/qnx-ports/btop/pull/7, https://github.com/qnx-ports/btop/pull/8 and https://github.com/qnx-ports/btop/pull/9 |
| Codelab / tutorial | https://github.com/jmvbj/btop-qnx8-port/blob/main/CODELAB.md |
| Video | https://youtu.be/P8SETI04s98 |
| Built with | qnx, qnx-sdp-8.0, c++, c, qemu, kvm, procfs, message-passing, bash, python |
| Images | `docs/screenshots/shot_threads.png`, `shot_client.png`, `shot_server.png`, `shot_cores.png`, `shot_scroll.png`, `shot_rtsafe.png`, `final_small_cores.png` |

## Inspiration

On QNX nearly everything is a process talking to other processes by synchronous message passing:
drivers, the network stack, file systems, the application's own services. When a real-time system
misbehaves (a loop misses its deadline, a service stops answering, one core is saturated) the
questions are QNX-specific: which thread is blocked and on whom, where do threads really run on a
multicore SoC, and what priority do they run at right now with priority inheritance? Engineers
reach an ECU or an industrial controller over SSH and usually get `pidin` snapshots. We wanted those
answers live, in a tool people already know.

QNX already ships an official port of btop. It shows CPU, memory, disks, network and processes like
on Linux. We built on it and added what only a microkernel RTOS can show.

## What it does

Seven patches on a pinned commit of the official port (`qnx-ports/btop@6aaf30b`) add:

- **Thread view (`T`)**: every thread of the selected process with state (`RECEIVE`, `REPLY`,
  `MUTEX` ...), priority with policy (`20f` FIFO, `10r` RR, `10o` OTHER), the CPU it last ran on,
  its runmask, CPU %, and what it waits for: `→ ipc_server(3870741) ch2`, `on ch2`,
  `@0x1dbe4d7018` for a mutex. The title shows each channel's queues: `ch1 snd 1  ch2 rcv 1 rep 1`.
  Arrow keys select and scroll (io-sock has 52 threads).
- **Per-core view (`C`)**: load of each core with the threads that last ran there (`*` pinned,
  `~` may migrate), every single-CPU-pinned thread of the system (e.g. io-sock pins `softirq_N`
  and `clock (N)` to each core), and a count of threads blocked in SEND/REPLY vs servers in RECEIVE.
- **Detail box line**: `QNX REPLY → ipc_server(pid) ch2 3m │ prio 10r │ cpu 0 mask all │ chan 0`.
- **`/dev/shmem`** usage first in the disks panel.
- **`--rt-safe`**: btop lowers itself to priority 5 before it creates its threads, so a monitor
  never preempts real-time work; the CPU box shows the priority read back from the kernel.
- **Two upstream fixes**, already opened as pull requests: the official branch did not build with
  SDP 8.0 (GCC 12.2), and its state table lookup could throw, `Elapsed` showed garbage, and an
  `open()` was unchecked.
- **A stability fix for a QNX 8.0 kernel fault** we found in soak tests: the official port polls
  `DCMD_PROC_ASINFO` for every process, and when that hits an exiting process `procnto` faults and the
  whole system stops. We wrote a minimal reproducer (fault in under 5 s; the control without that call
  ran 900 s clean) and replaced the call with `private_mem`, which btop already reads. Opened
  upstream as pull request #9.

A demo program set (`demo/qnx_mc_demo.c`) creates the interesting states: a FIFO server that
receives but never replies, clients stuck in `REPLY` and `SEND`, threads pinned to CPU 0 and 1,
and threads waiting on a mutex and a condition variable. Every value btop shows was checked
against `pidin`.

## How we built it

- Everything is read from `/proc/<pid>/ctl` with `devctl()`: `DCMD_PROC_TIDSTATUS` iterates threads
  (it returns the first thread with `tid >=` the requested one) and gives state, priority, policy,
  `last_cpu`, `blocked.connect.pid/chid`, `blocked.sync.sync` and `sutime`;
  `DCMD_PROC_THREADCTL` runs `ThreadCtl(_NTO_TCTL_NAME)` and
  `_NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT` with zero masks to read names and runmasks (we checked with
  `pidin` that masks stay unchanged); `DCMD_PROC_CHANNELS` gives channel queue depths;
  `/proc/vm/stats` `cache_shmem` gives shared memory.
- New logic lives in one QNX-only source file; upstream files get small hooks inside
  `#if defined(__QNX__)`, checked by a script. Patches are generated from anchor rules, so they
  apply cleanly and are reproducible: a clean clone builds a byte-identical binary.
- Target: QNX 8.0 x86_64 image built with `mkqnximage`, QEMU with KVM and 4 vCPUs.
- `scripts/verify_all.sh` builds, boots QNX, drives btop with key sequences in real 160x45 and 80x24
  terminals, renders the screen and asserts on its content (21 checks). With patch 0007, a 60-minute
  soak test with view switching and process churn ran with no crash and no kernel fault (54 of 54
  samples alive), 2 threads throughout, 0.38 % of one CPU on average; private memory went from
  1796 KiB to 1988 KiB in the first 21 minutes (one 64 KiB step after warm-up) and stayed flat for
  the last 39 minutes (`docs/evidence/soak_summary.txt`).

## QNX use (where to look)

| What | Where |
|---|---|
| Per-thread data via procfs `devctl()` | `qnx_ext/btop_qnx_ext.cpp`: `QnxExt::collect_process()` (`DCMD_PROC_TIDSTATUS`, `DCMD_PROC_CHANNELS`), `read_runmask()` and `read_thread_name()` (`DCMD_PROC_THREADCTL`) |
| IPC blocking target, sync objects | `qnx_ext/btop_qnx_ext.cpp`: `blocked_string()` (`blocked.connect`, `blocked.channel`, `blocked.sync`) |
| Thread and per-core views | `qnx_ext/btop_qnx_ext.cpp`: `draw_threads()`, `draw_cores()`, `thread_select()` |
| `--rt-safe` | `qnx_ext/btop_qnx_ext.cpp`: `apply_rt_safe()`; hook in `patches/0005-qnx-rt-safe.patch` |
| `/dev/shmem` from `cache_shmem` | `patches/0004-qnx-shmem-disk.patch` |
| Upstream fixes | `patches/0001-*.patch`, `patches/0002-*.patch`, `patches/0007-*.patch` (PRs #7, #8, #9) |
| procnto fault: analysis, reproducer, fix | `docs/procnto_asinfo_fault.md`, `demo/asinfo_stress.c`, `scripts/repro_procnto.sh`, `patches/0007-qnx-avoid-asinfo-fault.patch` |
| Message passing demo | `demo/qnx_mc_demo.c`: `name_attach()`, `MsgReceive()`, `MsgSend()`, `ConnectAttach()`, `ChannelCreate()`, `ThreadCtl(_NTO_TCTL_RUNMASK)` |
| Overhead measurement incl. procnto | `demo/perfsnap.c`, `scripts/measure_overhead.sh` |
| QNX build and image | `scripts/build_qnx.sh` (`ntox86_64-g++`), `scripts/build_image.sh` (`mkqnximage`), `scripts/run_qemu.sh` |
| Output from QNX 8.0 | `docs/screenshots/*.png`, `docs/evidence/` (terminal recordings, `pidin` reference, `verify_all.log`, `perf_overhead.txt`) |

## Challenges we ran into

- The official branch did not compile with SDP 8.0: `_QNX_SOURCE` was missing, and GCC 12 rejects
  a `constexpr` function calling `getenv()`.
- There is no `DCMD_PROC_RUNMASK` in SDP 8.0; reading another thread's runmask takes
  `DCMD_PROC_THREADCTL` with a "get and set" command used in read-only mode.
- `blocked.sync` has two fields; only `sync` matches the address `pidin` prints.
- On QNX, `/proc` is served by procnto, so a monitor's cost is not charged to the monitor. Measuring
  only btop would hide most of it; we measure procnto's non-idle time too.
- Without KVM (software emulation) sshd in the image crashed at boot; we moved to KVM.
- Soak tests stopped the whole VM twice, with the official port and with ours. The serial console
  showed a `procnto` SIGSEGV. We decoded the faulting instructions, matched the stores to the layout
  of `procfs_asinfo`, and confirmed the cause with a small reproducer and a control run.
- A line wider than the box wraps into the next panel; at 80 columns this broke the layout. A border
  check on every rendered screen now catches it.

## Accomplishments that we're proud of

- Values match `pidin` for every demo thread: runmask `0x1`/`0x2`, `20f`, mutex address, server pid.
- Three fixes submitted upstream to the official QNX port (PRs #7, #8, #9).
- Found, reproduced and worked around a QNX 8.0 `procnto` fault that stops the whole system.
- Overhead: btop itself 0.37–0.40 % of one CPU before, 0.41–0.42 % after; procnto unchanged within noise.
- Fully scripted: from a clean clone to a verified run on QNX with one command.

## What we learned

- QNX's message passing changes priorities: our FIFO-40 server ran at `10f` after receiving from a
  priority-10 client, and procfs reported `real_priority` 10 as well.
- The QNX network stack pins per-CPU worker threads, which the per-core view makes visible at once.

## What's next

- Map a thread waiting on a mutex to the owner thread.
- Show `SCHED_SPORADIC` budgets.
- Offer the views to `qnx-ports/btop` once the fixes are reviewed.

## Note on tools

The code and documentation were written with an AI coding assistant (Kiro); the author directed
the work, reviewed it, and built and ran every feature on QNX 8.0. The pull requests are marked
`[AI generated]` as `qnx-ports/btop` requires.
