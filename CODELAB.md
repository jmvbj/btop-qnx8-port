# Codelab: Seeing QNX threads, IPC and CPU placement in btop

**Goal.** Take the official QNX port of [btop](https://github.com/qnx-ports/btop), build it with
QNX SDP 8.0, run it on a QNX 8.0 virtual machine, and extend it with views that only make sense
on a microkernel RTOS: which thread runs on which CPU, which threads are pinned, and which
server each blocked thread is waiting for.

**You will learn**

- How to get a QNX 8.0 target running in QEMU with KVM, from the command line only.
- How to read per-thread state from `procfs` with `devctl()`: state, priority, policy, last CPU,
  runmask, blocking target, channels.
- How QNX message passing shows up in that data (`SEND`, `RECEIVE`, `REPLY`), and what priority
  inheritance looks like in practice.
- How to keep a port maintainable: patches against a pinned upstream commit, `#if defined(__QNX__)`
  guards checked by a script, and an end-to-end test that asserts on real screen output.

**Time:** about 2 hours, plus downloads.
**You need:** a Linux x86_64 host (this codelab used Ubuntu 24.04 in WSL2 on Windows 11), a free
myQNX account, and about 10 GB of disk.

Every command below is also in a script in `scripts/`; the script name is given at each step.

---

## 1. Get QNX SDP 8.0 (≈ 30 min)

1. Create a myQNX account and request the free non-commercial license at
   <https://www.qnx.com/getqnx>. The license appears in *myQNX License Manager* after a while;
   deploy it to your own e-mail address there.
   - A new account can be "still being processed" for an hour or two. Until then the QNX
     Software Center download page asks for a serial number and password. Wait, then log in again.
2. Download **QNX Software Center for Linux hosts** (`qnx-setup-2.0.4-…-linux.run`) and install it:

   ```sh
   chmod +x qnx-setup-*-linux.run
   ./qnx-setup-*-linux.run -- --agree --target ~/qnx --disable-auto-start   # you accept the EULA here
   ```

3. Install SDP 8.0 with the command-line client (`scripts/install_sdp_wsl.sh` does all of this and
   prompts for your password without echoing it):

   ```sh
   CLT=~/qnx/qnxsoftwarecenter/qnxsoftwarecenter_clt
   $CLT -myqnx.user "$U" -myqnx.password "$P" -syncLicenseKeys
   $CLT -myqnx.user "$U" -myqnx.password "$P" -activateAll
   $CLT -myqnx.user "$U" -myqnx.password "$P" -mirrorBaseline qnx800
   $CLT -myqnx.user "$U" -myqnx.password "$P" -installBaseline com.qnx.qnx800 -destination ~/qnx800
   ```

   > **Pitfalls we hit**
   > - `Cannot find anything in local repository` → run `-mirrorBaseline qnx800` first.
   > - `License key ... is not activated` even after `-activateAll` → the key was not synced.
   >   `-addLicenseKey <key from your license certificate>` followed by `-activateAll` fixed it.

4. Check the toolchain (`scripts/wsl_env_check.sh`):

   ```sh
   source ~/qnx800/qnxsdp-env.sh
   ntox86_64-g++ --version        # 12.2.0 in SDP 8.0
   ```

## 2. A QNX 8.0 target in QEMU (≈ 10 min)

`mkqnximage` builds a bootable image. We only use it to *build*; its own run script expects a
network bridge, which WSL does not have (`scripts/build_image.sh`):

```sh
ssh-keygen -q -t ed25519 -N '' -f ~/.ssh/id_ed25519_qnx
mkdir -p ~/qnx_images/x86_64 && cd ~/qnx_images/x86_64
mkqnximage --type=qemu --arch=x86_64 --noprompt --force --hostname=qnx8 \
  --cpu=4 --ram=2G --ip=10.0.2.15 --ssh-ident=$HOME/.ssh/id_ed25519_qnx.pub \
  --data-size=512 --sys-size=256 --secure-procfs=no --build
```

Then start QEMU with user networking and forward a local port to the guest's SSH
(`scripts/run_qemu.sh start`):

```sh
qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 2048 \
  -kernel output/ifs.bin -drive file=output/disk-qemu.vmdk,if=ide \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:2222-10.0.2.15:22 -device virtio-net-pci,netdev=net0 \
  -object rng-random,filename=/dev/urandom,id=rng0 -device virtio-rng-pci,rng=rng0 \
  -display none -serial file:output/qemu_console.log -pidfile output/qemu.pid -daemonize
ssh -i ~/.ssh/id_ed25519_qnx -p 2222 root@127.0.0.1 pidin info
```

With KVM the guest is reachable over SSH about 9 s after start.

> **Pitfalls we hit**
> - **Use KVM.** Without it (QEMU TCG, e.g. on a VPS without `/dev/kvm`), `sshd` in this image
>   crashed with `Memory fault` at boot in our tests.
> - `/dev/kvm` is only writable by members of the `kvm` group: `sudo usermod -aG kvm $USER`,
>   then restart WSL (`wsl --terminate Ubuntu`).
> - `--secure-procfs=no` lets root read other processes' `/proc/<pid>` entries, which btop needs.

## 3. Build the official port (≈ 10 min)

```sh
git clone https://github.com/qnx-ports/btop.git && cd btop
git checkout 6aaf30bcdb6b7f0e156758bbdc40df9b11ab3a3e      # branch qnx-1.4.6
make PLATFORM=qnx CXX=ntox86_64-g++ ARCH=x86_64
```

With SDP 8.0 this fails twice:

| Error | Cause | Fix (`patches/0001`) |
|---|---|---|
| `'isatty' was not declared`, same for `kill`, `getpid` | QNX headers expose these only with `_QNX_SOURCE` | add `-D_QNX_SOURCE` in the Makefile's qnx branch |
| `call to non-'constexpr' function getenv` | `constexpr` function calling `getenv()`; GCC 13+ allows it (P2448), SDP's GCC 12 does not | drop `constexpr` under `#if defined(__QNX__)` |

`scripts/build_qnx.sh` clones the pinned commit, applies `patches/*.patch` in order and builds.
From a clean clone of this repository it produces a byte-identical binary.

Run it on the target (`scripts/deploy_run.sh` does this and records the terminal):

```sh
scp -P 2222 dist/btop root@127.0.0.1:/data/btop
ssh -t -p 2222 root@127.0.0.1 'TERM=xterm-256color /data/btop --force-utf'
```

> **Pitfalls we hit**
> - The option is `--force-utf` (not `--utf-force`).
> - QNX's `stty` cannot set the window size; btop then sees a 1-column terminal ("Terminal size
>   too small"). The size must come from the SSH client's pty.
> - btop exits with "No tty detected" if stdout is redirected.

The official port already shows CPU per core (it reads the CPU time of each `idle_cpu_N` thread of
`procnto` with `ClockId(1, n)`), memory, disks, network and processes. Read
`docs/baseline_gap.md` for what it does not show.

## 4. Demo programs that create interesting states (≈ 10 min)

To have something to look at, `demo/qnx_mc_demo.c` builds three programs
(`scripts/build_demo.sh`, deploy with `scripts/deploy_demo.sh start`):

| Program | What it does | Expected in `pidin` |
|---|---|---|
| `ipc_server` | `SCHED_FIFO` 40, `name_attach("ipc_demo")`, receives but never replies to "hold" requests; owns a second channel it never receives on | `RECEIVE` |
| `ipc_client reply` | `name_open` + `MsgSend` a hold request | `REPLY`, blocked on the server's pid |
| `ipc_client send` | `ConnectAttach` to the never-received channel + `MsgSend` | `SEND`, blocked on the server's pid |
| `mc_burner` | threads pinned to CPU 0 (`10r`) and CPU 1 (`20f`) with `ThreadCtl(_NTO_TCTL_RUNMASK)`, one unpinned (`10o`), 60 % duty cycle; plus `MUTEX` and `CONDVAR` waiters | as listed |

`pidin -p mc_burner -f aibhJ` prints each thread's runmask, which you will compare with btop later.

## 5. Reading thread data from procfs (≈ 30 min)

Everything comes from `/proc/<pid>/ctl` with `devctl()`. Check the structures in your SDP headers
first; our notes are in `docs/header_notes.md`.

### Iterate threads: `DCMD_PROC_TIDSTATUS`

It returns the first thread with `tid >=` the requested one, so one call per thread walks the list:

```cpp
uint32_t next = 1;
for (;;) {
	procfs_status st{};            // = debug_thread_t (sys/debug.h)
	st.tid = next;
	if (devctl(fd, DCMD_PROC_TIDSTATUS, &st, sizeof(st), nullptr) != EOK) break;
	// st.state, st.priority, st.real_priority, st.policy, st.last_cpu, st.sutime ...
	next = st.tid + 1;
}
```

| Field | Meaning |
|---|---|
| `state` | `STATE_RUNNING`, `STATE_RECEIVE`, `STATE_REPLY`, ... (`sys/states.h`) |
| `priority`, `real_priority`, `policy` | shown as `20f` (FIFO), `10r` (RR), `10o` (OTHER) |
| `last_cpu` | CPU the thread last ran on |
| `blocked.connect.pid/chid` | for `SEND`/`REPLY`: the server process and channel |
| `blocked.channel.chid` | for `RECEIVE`: the channel the thread waits on |
| `blocked.sync.sync` | for `MUTEX`/`CONDVAR`/`SEM`: the sync object address (`id` is a different value) |
| `sutime` | thread CPU time in ns; delta over the refresh interval gives per-thread CPU % |

### Thread name and runmask: `DCMD_PROC_THREADCTL`

`DCMD_PROC_THREADCTL` runs a `ThreadCtl()` command on behalf of another thread. With the "set"
values left at zero it only reads:

```cpp
procfs_threadctl tc{};
tc.tid = tid;
tc.cmd = _NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT;
auto* rm = reinterpret_cast<struct _thread_runmask*>(tc.data);
rm->size = RMSK_SIZE(_syspage_ptr->num_cpu);       // runmask[] and inherit_mask[] stay 0: read only
devctl(fd, DCMD_PROC_THREADCTL, &tc, sizeof(tc), nullptr);
unsigned runmask = reinterpret_cast<const unsigned*>(rm + 1)[0];
```

> **Verify that "read only" really is read only.** We ran `pidin -f aibhJ` before and after btop
> and the runmasks were unchanged. There is no `DCMD_PROC_RUNMASK` in SDP 8.0, despite what some
> older notes suggest.

Thread names work the same way with `_NTO_TCTL_NAME` and `new_name_len = -1`.

### Channels: `DCMD_PROC_CHANNELS`

Returns an array of `debug_channel_t` with `send_queue_depth`, `receive_queue_depth`,
`reply_queue_depth` and `pulse_queue_depth`. For the demo server this shows
`ch1 snd 1  ch2 rcv 1 rep 1`: one client stuck in `SEND` on the channel nobody receives on, one
server thread waiting in `RECEIVE`, and one client the server received but never replied to.

### Shared memory

`statvfs("/dev/shmem")` returns zeros. `/proc/vm/stats` has `cache_shmem`: writing a 16 MiB object
to `/dev/shmem` raised it by exactly 16 MiB (`scripts/dev/qnx_probe_shmem.sh`). Patch `0004` shows it
as the first disk entry.

## 6. Putting it into btop without forking it (≈ 30 min)

- All new logic lives in `qnx_ext/btop_qnx_ext.{hpp,cpp}`, copied to `src/qnx/` at build time; the
  btop Makefile compiles every `.cpp` in `src/$(PLATFORM_DIR)/`.
- Upstream files only get small hooks, each inside `#if defined(__QNX__)`:
  three calls in the collector, one line in the detail box, the view overlay in `Proc::draw`,
  two keys in `btop_input.cpp`. `scripts/check_patches.py` rejects any unguarded change.
- Patches are generated, not hand-edited: `scripts/dev/make_patch.py` applies "anchor text +
  insertion" rules and fails if an anchor does not match exactly once.
- Colors come from the active theme's gradients (`Theme::g("download")`, `Theme::g("cached")`),
  so the views follow theme changes. A small `line_builder` drops whole segments that do not fit,
  so a line never wraps into the neighbouring box.

Keys added on QNX: `T` (thread view, with selection and scrolling), `C` (per-core view), and the
`--rt-safe` option.

## 7. What you can see now

Open `docs/screenshots/`:

- **Pinned threads** (`shot_threads.png`): `burn_cpu0` always on CPU 0 with mask `0x1`, `burn_cpu1`
  `20f` on CPU 1 with mask `0x2`, `burn_float` `10o` moving between CPUs.
- **IPC** (`shot_client.png`, `shot_server.png`): a client in `SEND → ipc_server(pid) ch1` (the
  server has not received its message yet), the server in `RECEIVE on ch2`, and the channel queues
  (`ch1 snd 1  ch2 rcv 1 rep 1`: the other client waits in `REPLY` on ch2).
- **The system's own affinity** (`shot_cores.png`): io-sock pins `softirq_N`, `clock (N)` and
  `if_io_tqg_N` to each CPU, visible in the "Pinned threads" section.
- **btop stays out of the way** (`shot_rtsafe.png`): with `--rt-safe` both of btop's threads
  (`btop_main`, `btop_runner`) run at `5r`, below the default user priority 10.

One observation worth checking yourself: the demo server sets FIFO priority 40, but after receiving
from a priority-10 client it shows `10f`, and `real_priority` is 10 as well.

## 8. Verify everything with one command

```sh
./scripts/verify_all.sh
```

It checks the patches, builds btop and the demo, starts QEMU if needed, deploys, replays seven
key-driven scenarios in real terminals (five at 160x45, two at 80x24), renders the screen with
`pyte`, and asserts on the content (for example `burn_cpu1 ... 20f 1 0x2`,
`QNX REPLY → ipc_server(...) ch2`, `QNX rt-safe 5r`). It also checks that every screen row starts
and ends with a box-drawing character: if a view line overflows the box, the terminal wraps it
and breaks the next row's border (`scripts/check_screen_borders.py`). This check found an overflow
at 80 columns that the 160-column screenshots did not show. Log: `docs/evidence/verify_all.log`.

## 9. Measure the cost honestly

A monitor that reads every thread of every process must prove it is cheap. On QNX there is a
catch: `/proc` is served by `procnto` threads, so the time spent answering btop's `devctl()` calls
is **not** charged to btop. Measuring only btop's own `utime+stime` would hide most of the cost.

`scripts/measure_overhead.sh` therefore takes nanosecond snapshots with a small helper
(`demo/perfsnap.c`): btop's `utime+stime` from `DCMD_PROC_INFO`, and the `sutime` of procnto's
idle threads (tid 1..ncpu) and of its other threads from `DCMD_PROC_TIDSTATUS`. It compares the
official port with the two fixes against the full build under the same demo load. Result on our VM:
btop itself 0.37–0.40 % of one CPU before, 0.41–0.42 % after; procnto and total busy time show no
difference beyond run-to-run noise.

> `pidin` prints long CPU times as `1h18m`; that is too coarse for this, hence the helper.

## About this codelab

The code and this text were written with an AI coding assistant; every step was run on a QNX 8.0
target and the outputs quoted here are from those runs. btop is © Aristocratos and the QNX port is
© BlackBerry Limited, both Apache-2.0; QNX SDP is proprietary and not included in this repository.

## Where to go next

- Map a blocked `MUTEX` to its owner thread by reading the sync object from the process's address
  space (as `pidin` does).
- Show `SCHED_SPORADIC` budgets.
- Use QNX kernel tracing for precise per-CPU attribution of migrating threads; the per-core view
  currently groups threads by the CPU they *last* ran on.
