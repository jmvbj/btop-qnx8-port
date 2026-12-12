# PR-1: submitted as https://github.com/qnx-ports/btop/pull/7 (2026-12-10, open)

- Target: `qnx-ports/btop`, base branch `qnx-1.4.6`
- Head: `jmvbj/qnx-ports-btop:qnx-fix-build-sdp800` (one commit, `8881fb4`)
- Title:

```
[AI generated] qnx: fix build with QNX SDP 8.0 (GCC 12.2)
```

## Description

```markdown
The `qnx-1.4.6` branch does not build with the current QNX SDP 8.0 toolchain
(`ntox86_64-g++ 12.2.0`, `QNX8.0.0-ra7e8d3cd...-1008`). This PR fixes the two errors with
QNX-only changes.

### Errors

1. `isatty`, `kill`, `getpid` (and other POSIX functions) are not declared:

   ```
   src/btop_cli.cpp:206:21: error: 'isatty' was not declared in this scope
   src/btop_input.cpp:277:46: error: 'getpid' was not declared in this scope
   ```

   The QNX headers only expose them with `_QNX_SOURCE`. The qnx branch of the Makefile
   now adds `-D_QNX_SOURCE`.

2. `Config::get_xdg_state_dir()` is `constexpr` but calls `getenv()`:

   ```
   src/btop_config.cpp:804:69: error: call to non-'constexpr' function 'char* getenv(const char*)'
   ```

   GCC 13 and later accept this (P2448); GCC 12, which SDP 8.0 ships, does not. The function
   is never evaluated at compile time, so `constexpr` is dropped under `#if defined(__QNX__)`;
   other platforms are unchanged.

### Testing

- Host: Ubuntu 24.04 (WSL2), QNX SDP 8.0 installed with `qnxsoftwarecenter_clt`.
- `make PLATFORM=qnx CXX=ntox86_64-g++` succeeds; the binary is an x86-64 QNX ELF.
- Target: QNX 8.0 x86_64 image from `mkqnximage`, QEMU with KVM, 4 vCPUs. `btop --force-utf`
  starts and renders all boxes (CPU per core, memory, disks, network, processes).

### Disclosure

Most of this change was produced with an AI coding assistant, then reviewed, built and run on
a QNX 8.0 target by me; hence the `[AI generated]` tag required by CONTRIBUTING.md. This
repository has no issue tracker, so the problem is described here instead of in a bug report.

Part of a larger set of QNX-specific additions (per-thread state, IPC target, runmask, per-core
view) developed at https://github.com/jmvbj/btop-qnx8-port; those will be proposed separately.
```
