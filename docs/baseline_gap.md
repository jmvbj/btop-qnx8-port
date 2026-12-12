# Gap analysis of the official QNX port

Baseline: `qnx-ports/btop` @ `6aaf30bcdb6b7f0e156758bbdc40df9b11ab3a3e` (branch `qnx-1.4.6`),
`src/qnx/btop_collect.cpp` (1085 lines). Run evidence: `docs/evidence/baseline_screen.txt` and
`docs/screenshots/baseline.png` (QEMU + KVM, 4 vCPUs, 160x45 terminal), built with patch 0001 only.

## 1. What the official port already does

| Area | How (source) | On the target |
|---|---|---|
| Per-core CPU load | `ClockId(1, i+1)`: CPU time of procnto thread `idle_cpu_i`, `1 - Δidle/Δwall` | C0–C3 shown, correct |
| CPU model and clock | `syspage` `cpuinfo` | shown |
| Load average | not available on QNX, shows `Unavailable` (reason in a source comment) | as designed |
| Memory | parses `/proc/vm/stats` (`page_count`, `pages_allocated`, `pages_free`, `cache_*`) | correct |
| Disks | `popen("mount")` + `statvfs` | data/system/boot |
| Network | `getifaddrs` + `sysctl(NET_RT_IFLIST)` for `if_data` | vtnet0, correct |
| Processes | walks `/proc`, `DCMD_PROC_INFO`, `DCMD_PROC_MAPDEBUG_BASE`, `DCMD_PROC_ASINFO` (RSS) | correct |
| Process state | `DCMD_PROC_TIDSTATUS` of **tid 1 only**, `STATE_*` mapped to one character | correct |
| Priority | `info.priority` (process base priority) in the Nice column | no policy |
| Kernel filter | hides PID 1 (procnto) by default | correct |

## 2. What we added

| Id | Feature | Official port | Result |
|---|---|---|---|
| S1 | Per-core load | **already there** | unchanged |
| S2 | Last CPU per thread | no thread iteration | thread view, `CPU` column |
| S3 | Runmask | none | thread view, `Mask` column (`DCMD_PROC_THREADCTL`) |
| S4 | Per-core thread map | none | `C` view |
| M1 | Per-thread state | tid 1 only | thread view |
| M2 | IPC blocking target | none | `→ server(pid) chN`, `on chN`, sync address |
| M3 | Priority with policy | base priority only | `20f`, `10r`, `10o`; `cur/base` when they differ |
| M4 | Channels and queues | none | `ch1 snd 1  ch2 rcv 1 rep 1` in the thread view title |
| M5 | `/dev/shmem` | filtered out; `statvfs` reports 0 | first disk entry from `cache_shmem` (patch 0004) |
| M6 | `--rt-safe` | none | patch 0005 |

## 3. Problems found in the official port

| Id | Where | Problem | Status |
|---|---|---|---|
| B1 | `Makefile`, qnx branch | no `-D_QNX_SOURCE`; with SDP 8.0 / GCC 12.2 `isatty`/`kill`/`getpid` are undeclared, **build fails** | fixed in patch 0001, PR #7 |
| B2 | `src/btop_config.cpp` | `constexpr` function calls `getenv()`; GCC 12 rejects it (GCC 13+ accepts) | fixed in patch 0001, PR #7 |
| B3 | `Proc::qnx_proc_states` | no `STATE_SEND_NOTIFY` (30); `STATE_TIMEOUT_MAX` and `STATE_CREATE` are both 24, hiding `STATE_CREATE`; `.at()` throws on unknown states | fixed in patch 0002, PR #8 (found by review; the state was not observed on the target) |
| B4 | `Proc::collect` | `cpu_s` set to `info.start_time` (ns) while the detail box computes Elapsed in seconds | **reproduced** (`19270649108`); fixed in patch 0002, PR #8 (`00:16:54` after the fix) |
| B5 | `Proc::collect` | `open(ctl)` unchecked before `devctl()`/`close()` | fixed in patch 0002, PR #8 |

## 4. Conclusion

The official port is solid: all standard panels work. Our work therefore concentrates on what only
QNX can show: thread placement on cores (S2–S4), microkernel IPC (M1–M4) and running safely next to
real-time work (M6). B1 and B2 decide whether the port builds with the current SDP at all, so they
went upstream first.
