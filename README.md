# btop-qnx8-port

QNX-specific runtime views for [btop](https://github.com/aristocratos/btop) on **QNX OS 8.0**:
where every thread runs on a multicore system (last CPU, runmask, per-core thread map) and what
it is waiting for in the microkernel (thread state, `SEND/REPLY → server(pid) chN`, priority with
scheduling policy, channel queue depths).

> QNX Global Hackathon 2026, category **Open-Source Contribution & Ports**.
> Demo video (2:28): <https://youtu.be/P8SETI04s98>.
> Step-by-step tutorial: [CODELAB.md](CODELAB.md).
> Upstream pull requests to `qnx-ports/btop`: [#7 SDP 8.0 build fix](https://github.com/qnx-ports/btop/pull/7),
> [#8 state lookup / Elapsed / open() fixes](https://github.com/qnx-ports/btop/pull/8),
> [#9 avoid the procnto fault from `DCMD_PROC_ASINFO`](https://github.com/qnx-ports/btop/pull/9).

Thread view (`T`) of a demo process on QNX 8.0: threads pinned to CPU 0 and 1 (`0x1`, `0x2`), a FIFO
thread (`20f`), and threads waiting on a mutex and a condition variable:

![Thread view on QNX 8.0](docs/screenshots/shot_threads.png)

Message passing: a client blocked in `SEND → ipc_server(pid) ch1` (detail box: the server has not
received its message yet), and the per-core view with the network stack's per-CPU pinned threads:

| IPC detail | Per-core view (`C`) |
|---|---|
| ![Client blocked in SEND](docs/screenshots/shot_client.png) | ![Per-core view](docs/screenshots/shot_cores.png) |

## The problem

On QNX, almost everything is a separate process that talks to others by synchronous message
passing: drivers, the network stack (`io-sock`), file systems, and the application's own services.
When a real-time system misbehaves in the field (a control loop misses its deadline, a service
stops answering, one core is saturated while others idle), the questions are QNX-specific:

- **Which thread is blocked, and on whom?** A client in `REPLY` waits for a server; if that server
  waits on another one, the whole chain stalls. Generic monitors only say "sleeping".
- **Where do threads actually run?** On a multicore SoC, runmasks pin interrupt and control threads
  to cores. A wrong mask, or an unpinned busy thread landing on the core of a critical loop, is a
  classic cause of jitter.
- **What priority and policy does each thread run at right now?** With priority inheritance, a
  server's priority changes with its clients (we observed `FIFO 40` running as `10f`).

Today the answers come from `pidin` snapshots, the IDE's System Profiler (needs a host
connection and tracing), or custom tools. The people who need them most, engineers on an
automotive ECU, an industrial controller or a medical device reached over SSH, often have neither
an IDE connection nor time to script `pidin`.

This project puts those answers into a familiar live terminal UI that runs on the target itself:
one 1.7 MB binary, no host tools, works over SSH and at 80x24. It is designed to stay out of the
way of the real-time workload: with `--rt-safe` it runs below the default user priority before it
creates any thread, and its measured cost is about 0.4 % of one CPU at the default refresh.

Why this needs a real-time OS like QNX: the data only exists because QNX exposes the kernel's
scheduling and message-passing state per thread (blocked-on connection and channel, runmask, last
CPU, priority after inheritance). And a monitor that runs on a production controller must not
itself cause the jitter it is meant to find; with QNX's preemptive fixed-priority scheduler any
higher-priority control thread preempts a priority-5 btop as soon as it becomes ready, which
`--rt-safe` relies on.

## Built on the official QNX port

The base port of btop to QNX is **not** ours. It is the official port by QNX / BlackBerry at
[`qnx-ports/btop`](https://github.com/qnx-ports/btop) (branch `qnx-1.4.6`), which already provides
the CPU (per core), memory, disk, network and process panels.

This repository contains **only our work**, applied on top of that port at a pinned commit
(`qnx-ports/btop@6aaf30b`). Upstream projects are referenced by URL; no upstream history is
included. This is not a fork.

| Path | Content |
|---|---|
| `patches/` | Seven incremental patches against `qnx-ports/btop@6aaf30b` |
| `qnx_ext/` | New QNX-only sources (`btop_qnx_ext.{hpp,cpp}`) copied into `src/qnx/` at build time |
| `demo/` | Demo target programs: IPC server/clients and a multicore burner |
| `scripts/` | Build, image, QEMU, deploy, scenario and verification scripts |
| `docs/` | Header notes, gap analysis, PR notes, evidence from real QNX 8.0 runs |

## Contributions to the official port

While building on `qnx-ports/btop` we found and fixed five bugs in the official QNX backend and
build, and sent each fix upstream as a small, separate pull request against its `qnx-1.4.6` branch:

| Bug in the official port | Effect on QNX 8.0 | Fix | Upstream |
|---|---|---|---|
| Missing `-D_QNX_SOURCE`; a `constexpr` function calls `getenv()` | Does not compile with the current SDP 8.0 toolchain (GCC 12.2) | Define `_QNX_SOURCE`; drop `constexpr` under `__QNX__` (patch 0001) | [#7](https://github.com/qnx-ports/btop/pull/7) |
| Thread states looked up with `.at()`; `STATE_SEND_NOTIFY` missing, `STATE_TIMEOUT_MAX` duplicates `STATE_CREATE` | An unknown state throws `std::out_of_range` in the collector thread | `find()` with `'U'` fallback, fixed table (patch 0002) | [#8](https://github.com/qnx-ports/btop/pull/8) |
| Process start time in nanoseconds used as seconds | `Elapsed` in the detail box shows values like `19270649108` | Store seconds (patch 0002) | [#8](https://github.com/qnx-ports/btop/pull/8) |
| `open("/proc/<pid>/ctl")` not checked | `devctl()` and `close()` called on `-1` when a process exits | Skip the process (patch 0002) | [#8](https://github.com/qnx-ports/btop/pull/8) |
| `DCMD_PROC_ASINFO` polled on every process | Faults `procnto` and stops the whole system when it hits an exiting process (found in soak tests, reproduced in under 5 s) | Use `private_mem` from `DCMD_PROC_INFO` (patch 0007) | [#9](https://github.com/qnx-ports/btop/pull/9) |

Status (2026-12-12): all three pull requests are open. The maintainers' first review, posted with
AI assistance by `@csinnott-work` pending a maintainer's follow-up, called the #8 fixes "real
bugs" and #7 "looks good for our fork"; at their request we added a note to the #8 commit message.
For the procnto fault we also published a minimal reproducer and analysis
([docs/procnto_asinfo_fault.md](docs/procnto_asinfo_fault.md)) so the kernel issue itself can be
followed up by QNX.

## What the patches add

| Patch | Content |
|---|---|
| `0001` | **Build fix**: the official branch does not build with the current SDP 8.0 toolchain (GCC 12.2): missing `-D_QNX_SOURCE`; a `constexpr` function calling `getenv()` |
| `0002` | **Bug fixes** in the QNX backend: state table missing `STATE_SEND_NOTIFY` and looked up with `.at()` (throws on unknown states); `Elapsed` in the detail box shown as garbage (ns used as seconds); unchecked `open()` |
| `0003` | **Runtime views**: per-thread collection, detail box QNX line, `T` thread view, `C` per-core view |
| `0004` | `/dev/shmem` shown first in the disks panel (from the kernel's `cache_shmem` counter; `statvfs()` reports 0 for it) |
| `0005` | `--rt-safe`: btop lowers itself to priority 5 before creating its threads; the CPU box shows the priority read back from the kernel |
| `0006` | btop names its own threads `btop_main` / `btop_runner`, so they are recognisable in `pidin` and in the thread view |
| `0007` | **Stability fix**: stop calling `DCMD_PROC_ASINFO` for every process. On QNX 8.0 it faults `procnto` and stops the whole system when it hits an exiting process (found in our soak tests, reproduced in under 5 s, see [docs/procnto_asinfo_fault.md](docs/procnto_asinfo_fault.md)). The memory column uses `private_mem` instead |

All changes to shared upstream files are inside `#if defined(__QNX__)`; `scripts/check_patches.py`
verifies this.

### Keys and options (QNX only)

| Key / option | Effect |
|---|---|
| `Enter` on a process | Detail box gets a QNX line: `QNX REPLY → ipc_server(3870741) ch2 3m │ prio 10r │ cpu 0 mask all │ chan 0 │ ...`; segments that do not fit are left out whole |
| `T` or the `Threads` button | Thread view of the selected process: tid, name, state, prio+policy, last CPU, runmask, CPU% meter, what it waits for; title shows each channel's queues (`ch1 snd 1  ch2 rcv 1 rep 1`). Arrows / PgUp / PgDn / Home / End select and scroll |
| `C` or the `Cores` button | Per-core view: load meter per core and the threads that last ran there (`*` pinned, `~` may migrate), all single-CPU-pinned threads of the system, and an IPC summary |
| `--rt-safe` | Run btop at priority 5; badge `QNX rt-safe 5r` on the CPU box |

### Data sources

| View | QNX interface |
|---|---|
| Thread state, prio, policy, last CPU, blocked target | `devctl(DCMD_PROC_TIDSTATUS)`: `state`, `priority`, `policy`, `last_cpu`, `blocked.connect.pid/chid`, `blocked.sync.sync`, `sutime` |
| Thread name, runmask | `devctl(DCMD_PROC_THREADCTL)` with `_NTO_TCTL_NAME` and `_NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT` (zero masks: read only; verified with `pidin` that masks are unchanged) |
| Channels and queue depths | `devctl(DCMD_PROC_CHANNELS)` |
| Shared memory | `/proc/vm/stats` `cache_shmem` |
| Process memory column | `devctl(DCMD_PROC_INFO)` `private_mem` (patch 0007; the official port used `DCMD_PROC_ASINFO` `rss`) |

## Screenshots

Colored PNGs rendered from the real terminal output of btop running on QNX 8.0 (`scripts/render_png.py`):

| File | Shows |
|---|---|
| `docs/screenshots/shot_threads.png` | Thread view of the demo burner: pinned threads `0x1`/`0x2`, `20f`, MUTEX/CONDVAR |
| `docs/screenshots/shot_server.png` | Demo server: `RECEIVE on ch2`, channel queues in the title |
| `docs/screenshots/shot_client.png` | Detail box: `SEND → ipc_server(pid) ch1` (the video shows the other client, in `REPLY` on ch2) |
| `docs/screenshots/shot_cores.png` | Per-core view, including io-sock's per-CPU pinned threads |
| `docs/screenshots/shot_scroll.png` | Scrolling and selection in io-sock's 52 threads |
| `docs/screenshots/shot_rtsafe.png` | `--rt-safe` badge, `btop_main` / `btop_runner` at `5r` |

## Evidence (QNX 8.0, QEMU + KVM, 4 vCPUs)

Text screenshots rendered from the real terminal output with `scripts/render_tty.py`:

| File | Shows |
|---|---|
| `docs/evidence/baseline_screen.txt` | Official port, built with patch 0001 only |
| `docs/evidence/final_threads_mc_burner_screen.txt` | `T` view: pinned threads `0x1`/`0x2`, `20f`, `MUTEX`/`CONDVAR` with sync addresses |
| `docs/evidence/final_detail_ipc_client_screen.txt` | Detail box: `SEND/REPLY → ipc_server(pid) chN`, fixed `Elapsed` |
| `docs/evidence/final_threads_ipc_server_screen.txt` | Server `RECEIVE on ch2`, channel queues `ch1 snd 1  ch2 rcv 1 rep 1` |
| `docs/evidence/final_small_*_screen.txt` | 80x24 terminal: thread and core views shrink instead of overflowing |
| `docs/evidence/perf_overhead.txt` | CPU cost of btop with and without the QNX views |
| `docs/evidence/final_cores_screen.txt` | `C` view |
| `docs/evidence/final_rtsafe_screen.txt` | `--rt-safe`: both btop threads at `5r`, badge |
| `docs/evidence/final_pidin_reference.txt` | `pidin` output for the same demo programs, for cross-checking |

## Build

Requirements: Linux host (tested on Ubuntu 24.04 under WSL2), QNX SDP 8.0 at `~/qnx800`
(override with `QNX_SDP_ENV`).

```sh
./scripts/build_qnx.sh          # clone qnx-ports/btop@6aaf30b, copy qnx_ext/, apply patches, cross-compile
./scripts/build_demo.sh         # demo programs -> dist/demo/
file dist/btop                  # ELF 64-bit x86-64, interpreter /usr/lib/ldqnx-64.so.2
```

| Item | Value |
|---|---|
| QNX version | QNX OS 8.0 (SDP 8.0, `uname`: `QNX qnx8 8.0.0 ... x86pc x86_64`) |
| Target | QEMU x86_64 with KVM, 4 vCPUs, 2 GiB, image built with `mkqnximage` |
| Toolchain | `ntox86_64-g++ 12.2.0` from SDP 8.0 |

## Run on a QNX 8.0 QEMU target

```sh
./scripts/build_image.sh        # mkqnximage: x86_64, 4 CPUs, static IP 10.0.2.15, root ssh key
./scripts/run_qemu.sh start     # KVM required (TCG: sshd crashed in our tests), ssh on 127.0.0.1:2222
./scripts/deploy_demo.sh start  # start ipc_server, two ipc_clients and mc_burner on the target
./scripts/deploy_run.sh 8       # copy dist/btop to /data/btop and smoke-test it in a 160x45 tty
./scripts/collect_evidence.sh   # replay all scenarios and render text screenshots
```

Interactive use: `ssh -i ~/.ssh/id_ed25519_qnx -p 2222 root@127.0.0.1` (the key that
`build_image.sh` puts into the image), then `TERM=xterm-256color /data/btop --force-utf --rt-safe`.

## Observed QNX behaviour

- The demo server sets `SCHED_FIFO` priority 40, yet runs at `10f` after receiving from a
  priority-10 client, and `real_priority` is also 10: QNX message passing changed the server
  thread's priority, including the base value reported by procfs.
- `DCMD_PROC_TIDSTATUS` returns the first thread with `tid >=` the requested one, which allows
  iterating all threads with one call per thread.
- Calling `DCMD_PROC_ASINFO` on processes that are exiting faults `procnto` (`Shutdown[3]
  S/C/F=11/1/11`) and stops the system. `demo/asinfo_stress.c` triggers it in under 5 s; the same
  program with only `DCMD_PROC_INFO` ran 900 s without a fault. Details and logs:
  [docs/procnto_asinfo_fault.md](docs/procnto_asinfo_fault.md).

## Performance

`scripts/measure_overhead.sh` compares the official port with the two fixes (patches 0001–0002)
against the full build, on the same VM with the demo load running (153 threads, 2000 ms refresh,
60 s per run). These numbers were measured before patch 0007, which removes one `devctl()` per
process per refresh, so the current build costs the same or less. CPU times are read in nanoseconds with `devctl()` (`demo/perfsnap.c`). On QNX the
`/proc` requests are served by `procnto` threads and are not charged to the caller, so `procnto`'s
non-idle time is measured as well.

| % of one CPU | baseline, 2 runs | full, 2 runs |
|---|---|---|
| btop itself | 0.40, 0.37 | 0.41, 0.42 |
| procnto non-idle threads (all processes) | 4.86, 4.58 | 4.78, 4.81 |
| all CPUs busy | 182.4, 181.6 | 182.4, 182.2 |

The difference is about +0.03 percentage points for btop itself and within run-to-run noise for
`procnto`; the thread view of io-sock (52 threads) and the per-core view measure the same.
Raw output: `docs/evidence/perf_overhead.txt`.

**Soak test** (`scripts/soak_test.sh 60`, all patches): 60 minutes in a 160x45 terminal, view
switching every 20 s, the target creating and ending short-lived processes the whole time. Result:
54 of 54 samples alive, no kernel fault, 2 threads, 0.38 % of one CPU on average (max 0.53).
Private memory went from 1796 KiB to 1988 KiB in the first 21 minutes (graph history filling, then
one 64 KiB step) and stayed flat for the last 39 minutes. Before patch 0007 the same test stopped
the whole system twice (see [docs/procnto_asinfo_fault.md](docs/procnto_asinfo_fault.md)).
Raw output: `docs/evidence/soak_{samples,summary,final_screen}.txt`.

## Known limitations

- The per-core view groups threads by the CPU they **last** ran on; a migrating thread's CPU %
  is attributed to that CPU, so per-core sums can exceed the core's load.
- Runmasks are read for CPUs 0–31; at most 64 channels per process are shown.
- The memory column shows private memory (`private_mem`), not resident memory including shared
  libraries, so values are smaller than in the official port (see patch 0007 for why).
- Reading other processes' threads needs root and a target image built with
  `--secure-procfs=no` (otherwise the views stay empty).
- Tested on QNX 8.0 x86_64 in QEMU only; not on aarch64 or real hardware.

## AI assistance

Most of the code, scripts and documentation in this repository were written with an AI coding
assistant (Kiro). The author reviewed the changes, built them with QNX SDP 8.0 and ran every
feature on a QNX 8.0 target; the evidence is in `docs/evidence/`. Pull requests to
`qnx-ports/btop` are marked `[AI generated]` as its CONTRIBUTING.md requires.

## License and attribution

- This repository: Apache-2.0 (see `LICENSE`), the same license as btop and the official QNX port.
- [btop](https://github.com/aristocratos/btop) is Copyright 2021 Aristocratos, Apache-2.0.
- The QNX port [`qnx-ports/btop`](https://github.com/qnx-ports/btop) is Copyright 2026 BlackBerry
  Limited, Apache-2.0.
- **Modified files:** the patches in `patches/` modify files of those two projects (`Makefile`,
  `src/btop.cpp`, `src/btop_cli.{hpp,cpp}`, `src/btop_config.cpp`, `src/btop_draw.cpp`,
  `src/btop_input.cpp`, `src/btop_menu.cpp`, `src/qnx/btop_collect.cpp`). Every patch states what
  it changes; the upstream files are not redistributed here, they are fetched at build time.
- QNX SDP 8.0 is proprietary software of BlackBerry Limited and is not included. You need your own
  license (free for non-commercial use at <https://www.qnx.com/getqnx>).
- QNX is a trademark of BlackBerry Limited.
