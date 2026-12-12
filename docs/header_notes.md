# QNX SDP 8.0 header notes

Environment: Ubuntu 24.04 (WSL2), SDP at `~/qnx800`, `ntox86_64-g++ 12.2.0`
(`QNX8.0.0-ra7e8d3cd…-1008`), `$QNX_TARGET/etc/qversion` = `8.0.0`.
`scripts/probe_headers.sh` extracts the raw definitions to `/tmp/header_probe_raw.txt`. That output
quotes QNX SDP headers, which are BlackBerry proprietary content, so it is not committed; this file
only records field names and how we use them.

## 1. Process info: `procfs_info` = `debug_process_t` (`sys/debug.h`)

Fields: `pid`, `parent`, `flags`, `uid`/`gid`/`euid`…, `num_chancons`, `num_fdcons`, `num_threads`,
`num_timers`, `start_time`, `utime`, `stime` (ns), `priority` (process base priority, `_Uint8t`),
`crit_proc`, `private_mem` (bytes of `MAP_PRIVATE` memory).

- `priority` exists here but is the process base priority; per-thread priority and policy come from
  `procfs_status`.
- `num_chancons` counts channels **and** connections; the channel count needs `DCMD_PROC_CHANNELS`.
- `private_mem` can be used directly as process memory, without walking `DCMD_PROC_MAPINFO`.

## 2. Thread info: `procfs_status` = `debug_thread_t` (`sys/debug.h`, 64-bit layout)

| Field | Type | Use |
|---|---|---|
| `tid` | `pthread_t` | `DCMD_PROC_TIDSTATUS` returns the first thread with `tid >=` the requested one; used to iterate |
| `priority` / `real_priority` | `_Uint8t` | current (possibly inherited) and base priority |
| `policy` | `_Uint8t` | `SCHED_FIFO=1`, `SCHED_RR=2`, `SCHED_OTHER=3`, `SCHED_SPORADIC=4` (`sched.h`) |
| `state` | `_Uint8t` | `STATE_*` (`sys/states.h`) |
| `last_cpu` | `_Uint16t` | CPU the thread last ran on |
| `blocked.connect.pid` / `.chid` / `.coid` / `.scoid` | union | server pid and channel for `SEND`/`REPLY` |
| `blocked.channel.chid` | union | channel a `RECEIVE` thread waits on |
| `blocked.sync.id` / `.sync` | union | sync object for `MUTEX`/`CONDVAR`/`SEM` (see 6b) |
| `blocked.join.tid` | union | thread a `JOIN` waits for |
| `sutime` | `_Uint64t` | thread CPU time in ns |
| `nsec_since_block` | `_Uint64t` | time blocked (ms resolution) |

## 3. Channels: `procfs_channel` = `debug_channel_t` (`sys/debug.h`)

Fields: `chid`, `type`, `flags`, `send_queue_depth`, `pulse_queue_depth`, `receive_queue_depth`,
`reply_queue_depth`. `DCMD_PROC_CHANNELS` fills an array and returns the entry count through the
fifth `devctl()` argument (`dev_info_ptr`), verified on the target.

## 4. Runmask

- **There is no `DCMD_PROC_RUNMASK` in SDP 8.0.**
- Read it with `DCMD_PROC_THREADCTL` (`procfs_threadctl{tid, cmd, data[1024]}`),
  `cmd = _NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT` (10); `data` holds
  `struct _thread_runmask{ int size; unsigned runmask[size]; unsigned inherit_mask[size]; }` with
  `size = RMSK_SIZE(_syspage_ptr->num_cpu)`. All-zero masks mean "read only, do not set".
- `sys/neutrino.h`: `RMSK_SIZE(num_cpu) = ((num_cpu-1)/__INT_BITS__ + 1)`.

## 5. Names and memory

- `procfs_debuginfo{ vaddr; char path[]; }` (flexible array): `DCMD_PROC_MAPDEBUG_BASE` returns the
  executable path; the caller provides the buffer.
- Thread names: `DCMD_PROC_THREADCTL` with `_NTO_TCTL_NAME` and `new_name_len = -1` (read only).

## 6. Other

- `syspage`: `num_cpu` (`_Uint16t`); `cpuinfo_entry{cpu, speed, flags, smp_hwcoreid, name, ...}`.
- `pthread_timedjoin` exists (used by the official port); `getloadavg` does not (the official port
  shows "Unavailable").
- `ClockId(pid, tid)` + `ClockTime` give any thread's CPU time (the official port uses this for
  per-core load).

## 6b. Verified on the QNX 8.0 target

- `blocked.sync` has `id` and `sync`; **`sync` is the address `pidin` prints**, `id` differs by 4.
  Some semaphores (in `io-sock`) report 0, which is not displayed.
- `DCMD_PROC_THREADCTL` works on a `/proc/<pid>/ctl` opened `O_RDONLY` as root, for both
  `_NTO_TCTL_NAME` and the runmask read. `pidin -f aibhJ` before and after shows unchanged runmasks.
- `debug_process_t.start_time` is nanoseconds since the epoch.
- After receiving from a priority-10 client, a server thread set to FIFO 40 reports `priority` and
  `real_priority` 10.
- `/proc/vm/stats` `cache_shmem` follows `/dev/shmem` exactly (writing 16 MiB adds 16 MiB);
  `vm_shmem` counts objects. `statvfs("/dev/shmem")` returns zeros.

## 7. Design corrections that came from these notes

| First plan | Correction |
|---|---|
| `DCMD_PROC_RUNMASK` | `DCMD_PROC_THREADCTL` + `_NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT` |
| Walk `DCMD_PROC_MAPINFO` for memory | `procfs_info.private_mem` (the official port uses `DCMD_PROC_ASINFO` RSS, kept) |
| Channel count from `num_chancons` | `DCMD_PROC_CHANNELS` |
| Priority from `procfs_info.priority` | per thread from `procfs_status.priority/real_priority/policy` |
| `/dev/shmem` usage from `statvfs` | `/proc/vm/stats` `cache_shmem` |
