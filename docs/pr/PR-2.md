# PR-2：已提交 https://github.com/qnx-ports/btop/pull/8 （2026-12-10，OPEN）

- 目标仓库：`qnx-ports/btop`，base 分支 `qnx-1.4.6`
- 来源分支：`jmvbj/qnx-ports-btop:qnx-fix-proc-state-elapsed`（1 个提交 `a29df34`）
- 依赖：在当前 SDP 上构建需要先合并 PR-1（两者改动的文件不重叠，可独立合并）
- 标题：

```
[AI generated] qnx: fix process state lookup, Elapsed time and an unchecked open()
```

## 正文

```markdown
Three fixes in `src/qnx/btop_collect.cpp`, found while running the QNX backend on QNX 8.0.

### 1. Unknown thread states throw

`Proc::collect()` maps `procfs_status::state` with `qnx_proc_states.at(...)`, so any state
missing from the table throws `std::out_of_range` in the collector thread.

- `STATE_SEND_NOTIFY` (30, `sys/states.h`) is missing.
- `STATE_TIMEOUT_MAX` is an encoding limit, not a thread state, and has the same value (24) as
  `STATE_CREATE`; as a duplicate key it hides the `STATE_CREATE` entry.

The lookup now uses `find()` with `'U'` (Unknown) as fallback, `STATE_SEND_NOTIFY` is added
(`'N'`, "SendNotify") and `STATE_TIMEOUT_MAX` is removed. The detail box lookup of
`qnx_detailed_proc_states` is made safe the same way.

This one was found by code review; I did not hit `STATE_SEND_NOTIFY` on the target.

### 2. Elapsed in the detail box is garbage

`proc_info::cpu_s` is assigned `debug_process_t::start_time`, which is in nanoseconds, but the
detail box computes `Elapsed` as `tv_sec - cpu_s`. On the target it showed `19270649108`.
`cpu_s` now holds seconds (as on the other platforms), and the `cpu_c` formula uses the
nanosecond `info.start_time` directly so its value is unchanged.

After the fix, `Elapsed` shows `00:16:54` for a process started 17 minutes earlier.

### 3. Unchecked open()

`open("/proc/<pid>/ctl")` is not checked; on failure `devctl()` and `close()` get `-1`. The
process is now skipped for this cycle, like the existing `DCMD_PROC_INFO` failure path.

### Testing

Built together with PR-1 (needed to build on SDP 8.0 / GCC 12.2) and run on QNX 8.0 x86_64 in
QEMU/KVM with 4 vCPUs.

### Disclosure

Most of this change was produced with an AI coding assistant, then reviewed, built and run on
a QNX 8.0 target by me; hence the `[AI generated]` tag required by CONTRIBUTING.md.
```
