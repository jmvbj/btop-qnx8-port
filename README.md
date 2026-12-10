# btop-qnx8-port

QNX-specific runtime views for [btop](https://github.com/aristocratos/btop) on **QNX OS 8.0**:
thread-level multicore placement (last CPU, runmask, per-core thread map) and microkernel IPC
visibility (thread states, `REPLY -> waiting on PID X (name)`, priority + scheduling policy,
channel queue depths).

> **Status: work in progress** (QNX Global Hackathon 2026, Open-Source Contribution & Ports).

## Built on the official QNX port

The base port of btop to QNX is **not** ours. It is the official port by QNX / BlackBerry at
[`qnx-ports/btop`](https://github.com/qnx-ports/btop) (branch `qnx-1.4.6`), which already provides
the CPU (per core), memory, disk, network and process panels.

This repository contains **only our work**, applied on top of that port at a pinned commit:

| Path | Content |
|---|---|
| `patches/` | Incremental patches against `qnx-ports/btop@6aaf30b` |
| `qnx_ext/` | New QNX-only source files referenced by the patches |
| `scripts/` | Build, image, QEMU and verification scripts |
| `docs/` | Header notes, gap analysis, evidence from real QNX 8.0 runs |

Upstream projects are referenced by URL; no upstream history is included. This is not a fork.

## Current results

- `patches/0001`: the official branch does not build with the current QNX SDP 8.0 toolchain
  (GCC 12.2): missing `_QNX_SOURCE`, and a `constexpr` function calling `getenv()`. Fixed with a
  minimal patch.
- Built and run on QNX 8.0 in QEMU (KVM, 4 vCPUs): see `docs/evidence/baseline_screen.txt`.

## Build

Requirements: Linux host (tested on Ubuntu 24.04 under WSL2), QNX SDP 8.0 installed at `~/qnx800`.

```sh
./scripts/build_qnx.sh          # clone qnx-ports/btop@6aaf30b, apply patches, cross-compile
file dist/btop                  # ELF 64-bit x86-64, interpreter /usr/lib/ldqnx-64.so.2
```

| Item | Value |
|---|---|
| QNX version | QNX OS 8.0 (SDP 8.0, `uname`: `QNX qnx8 8.0.0 ... x86pc x86_64`) |
| Target | QEMU x86_64, KVM, 4 vCPUs, 2 GiB, image built with `mkqnximage` |
| Toolchain | `ntox86_64-g++ 12.2.0` from SDP 8.0 |

## Run on a QNX 8.0 QEMU target

```sh
./scripts/build_image.sh        # mkqnximage: x86_64, 4 CPUs, static IP 10.0.2.15, root ssh key
./scripts/run_qemu.sh start     # KVM, user networking, ssh on 127.0.0.1:2222
./scripts/deploy_run.sh 8       # copy dist/btop to /data/btop and smoke-test it in a 160x45 tty
```

Interactive use: `ssh -p 2222 root@127.0.0.1`, then `TERM=xterm-256color /data/btop --force-utf`.

## License

Apache-2.0 (see `LICENSE`), the same license as btop and the official QNX port.
