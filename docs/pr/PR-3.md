# PR-3: submitted as https://github.com/qnx-ports/btop/pull/9 (2026-12-12, open)

- Target: `qnx-ports/btop`, base branch `qnx-1.4.6`
- Head: `jmvbj/qnx-ports-btop:qnx-avoid-asinfo-fault` (one commit)
- Dependency: building with the current SDP needs PR-1 as well; this PR touches a different part of
  `src/qnx/btop_collect.cpp` than PR-2 and merges with or without it
- Title:

```
[AI generated] qnx: stop polling DCMD_PROC_ASINFO, it can fault procnto on QNX 8.0
```

## Description

```markdown
`Proc::collect()` calls `devctl(DCMD_PROC_ASINFO)` on every process at every refresh to fill the
memory column with `rss`. On QNX 8.0 x86_64 this can fault **procnto itself** when the call hits a
process that is exiting, and the whole system stops.

### What I saw

Running btop for 30–60 minutes while the target keeps creating short-lived processes stopped the
system twice (after 331 s and after about 1785 s). SSH stopped answering and the serial console
ended with:

    Shutdown[3] S/C/F=11/1/11 C/D=ffff800000002050/ffff8000000e20c0 user persona
    QNX Version 8.0.0 Release 2026/10/30-09:10:05EDT
    ...
    instruction[ffff80000003df6b]:
    8b 50 70 48 c1 e2 0c 48 89 56 08 8b 48 68 48 89 4e 10 8b 50 7c 48 c1 e2 0c 48

The faulting code loads fields of a kernel object, shifts some left by 12 (pages to bytes) and
stores them at offsets 8 and 16 of the output, which matches `as_used` and `map_count` in
`procfs_asinfo`.

### Minimal reproducer

A small program walks `/proc` with 3 threads and, for every process, calls `DCMD_PROC_INFO` and
then `DCMD_PROC_ASINFO`, while another thread forks 4 children at a time that live 0–3 ms:

| Mode | Result |
|---|---|
| `DCMD_PROC_INFO` + `DCMD_PROC_ASINFO` | procnto fault within 5 s, same instruction address (2 of 2 runs) |
| `DCMD_PROC_INFO` only | no fault in 900 s (6.49 M calls, 285 k processes created and ended) |

Source and logs: https://github.com/jmvbj/btop-qnx8-port/blob/main/docs/procnto_asinfo_fault.md

The kernel fault itself is a QNX issue; this PR only stops btop from triggering it.

### Change

Use `procfs_info.private_mem` from the `DCMD_PROC_INFO` call the loop already makes. This is
private memory without shared libraries, so values are smaller than `rss`. It also saves one
`devctl()` per process per refresh.

### Testing

Built together with PR-1 (needed to build on SDP 8.0 / GCC 12.2) and run on QNX 8.0 x86_64 in
QEMU/KVM with 4 vCPUs. With the same change, a 60-minute soak test with process churn ran without
a fault (54 of 54 samples alive, btop at 0.38 % of one CPU).

### Disclosure

Most of this change was produced with an AI coding assistant, then reviewed, built and run on
a QNX 8.0 target by me; hence the `[AI generated]` tag required by CONTRIBUTING.md.
```
