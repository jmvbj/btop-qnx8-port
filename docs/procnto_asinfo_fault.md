# procnto fault with `DCMD_PROC_ASINFO` on exiting processes (QNX 8.0)

## Symptom

During soak tests (btop running, views switching, the target creating and ending short-lived
processes), the whole QNX system stopped twice: SSH timed out and the serial console ended in a
`procnto` fault dump. It happened with the official port plus the build fixes (after 331 s) and with
all our patches (after about 1785 s). btop itself never crashed.

Both dumps have the same signature:

```
Shutdown[3] S/C/F=11/1/11 C/D=ffff800000002050/ffff8000000e20c0 user persona
QNX Version 8.0.0 Release 2026/10/30-09:10:05EDT
...
instruction[ffff80000003df6b]:
8b 50 70 48 c1 e2 0c 48 89 56 08 8b 48 68 48 89 4e 10 8b 50 7c 48 c1 e2 0c 48
```

Signal 11 (`SIGSEGV`) is raised inside `procnto-smp-instr` itself, so the kernel shuts down.

## Which call

The faulting instructions load 32-bit values from a kernel object (offsets `0x70`, `0x68`, `0x7c`),
shift some of them left by 12 (pages to bytes) and store them at offsets 8 and 16 of the output
buffer. That matches the layout of `procfs_asinfo` (`debug_aspace_t`): `as_used` in bytes at offset 8,
`map_count` at offset 16. Only `DCMD_PROC_ASINFO` returns that structure.

The official port calls `DCMD_PROC_ASINFO` for every process on every refresh, to fill the memory
column with `rss`. Our added code (`qnx_ext/`) never calls it.

Our reading (not confirmed from QNX sources, which we do not have): when the target process is
exiting, its address space is torn down while `procnto` is still filling the reply.

## Minimal reproducer

`demo/asinfo_stress.c` (built by `scripts/build_demo.sh`), run with `scripts/repro_procnto.sh`:

- a churn thread keeps forking 4 children at a time; each lives 0–3 ms;
- 3 reader threads walk `/proc` and, for every process, call `DCMD_PROC_INFO`, plus
  `DCMD_PROC_ASINFO` in `asinfo` mode.

| Run | Mode | Result | Evidence |
|---|---|---|---|
| 1 | `asinfo` | procnto fault, same instruction address, before the first 5 s progress line | `docs/evidence/repro_asinfo_run1.txt` |
| 2 | `asinfo` | procnto fault, same signature, before the first 5 s progress line | `docs/evidence/repro_asinfo_run2.txt` |
| 3 | `info` (control) | no fault in 900 s: 6.49 million `DCMD_PROC_INFO` calls, 285 thousand processes created and ended | `docs/evidence/repro_info.txt` |

The time printed by the script (about 40 s) includes the SSH keep-alive timeout; the fault itself
happens within the first 5 s.

Environment: QNX OS 8.0 x86_64 image from `mkqnximage`, QEMU with KVM, 4 vCPUs, 2 GiB.

## Result with the fix

The soak test that had stopped the system ran 60 minutes with all patches including 0007: 54 of 54
samples alive, no `Shutdown` in the console, btop at 0.38 % of one CPU
(`docs/evidence/soak_summary.txt`).

## Fix in btop (patch 0007)

`patches/0007-qnx-avoid-asinfo-fault.patch` removes the `DCMD_PROC_ASINFO` call. The memory column
now shows `procfs_info.private_mem` from the `DCMD_PROC_INFO` call the loop already makes. This is
private memory without shared libraries, so the numbers are smaller than `rss`; it also saves one
`devctl()` per process per refresh.

## Reproducing

```sh
./scripts/run_qemu.sh start
./scripts/repro_procnto.sh asinfo 900   # expect "VERDICT: procnto FAULT"; the VM is restarted afterwards
./scripts/repro_procnto.sh info 900     # expect "VERDICT: no fault in ~900s"
```
