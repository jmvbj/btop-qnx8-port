# Demo video storyboard (target 2:52, limit 3:00)

Rules: public on YouTube; show the project running on its target (QNX 8.0 in QEMU); no third-party
trademarks, copyrighted music or other material (record without music); judges may stop at 3:00.

## Preparation (about 10 minutes, not recorded)

1. Start the VM and the demo programs (in WSL):
   ```sh
   cd ~/btop-qnx8-port
   ./scripts/run_qemu.sh start
   ./scripts/build_qnx.sh && ./scripts/build_demo.sh
   ./scripts/deploy_demo.sh start
   scp -i ~/.ssh/id_ed25519_qnx -P 2222 dist/btop root@127.0.0.1:/data/btop
   ```
2. Terminal window at about **160 columns x 45 rows** (check with `tput cols; tput lines`).
3. Two tabs:
   - Tab A (btop): `ssh -i ~/.ssh/id_ed25519_qnx -p 2222 root@127.0.0.1`
   - Tab B (host): `cd ~/btop-qnx8-port`
4. **No third-party trademarks**: btop shows the CPU model, which contains a vendor name. In tab A run once:
   ```sh
   mkdir -p ~/.config/btop && echo 'custom_cpu_name = "QEMU x86_64"' > ~/.config/btop/btop.conf
   ```
   btop writes its full configuration back on exit and keeps `custom_cpu_name`.
5. Start btop in tab A and let the graphs fill for 2+ minutes before recording:
   `TERM=xterm-256color /data/btop --force-utf --rt-safe`. Check that the CPU box says `QEMU x86_64`.
6. Record only the terminal window (1920x1080), so no taskbar, browser or other logos are visible.

## Shots

| Time | Screen and keys | Narration | Caption |
|---|---|---|---|
| 0:00–0:15 | Tab A: btop full screen. Point at `QNX rt-safe 5r` on the CPU box border and `shmem` first in the disks panel | "This is btop running on QNX 8.0 in QEMU with four CPUs. It is built on the official QNX port, plus our patches that show what only a microkernel RTOS can tell you." | `btop on QNX 8.0 · official port + QNX runtime views` |
| 0:15–0:30 | `q`, run `pidin -p mc_burner -f aibhJ \| head -12`, wait 3 s, start btop again | "Normally you get this from pidin: text, one snapshot at a time." | `before: pidin` |
| 0:30–1:05 | `f`, type `mc_burner`, Enter; Down, Enter (detail box); `T` | "Press T for the thread view. Every thread with its state, priority and scheduling policy, the CPU it last ran on and its runmask. burn_cpu0 is pinned to CPU 0, burn_cpu1 is a FIFO thread pinned to CPU 1, burn_float moves between CPUs. Below, a thread waits on a mutex, another on a condition variable." | `T: threads · prio+policy · last CPU · runmask` |
| 1:05–1:35 | `T` back; Delete clears the filter; `C` | "Press C for the per-core view: each core's load and the threads running there. A star means pinned. Below, every pinned thread in the system — here you can see that io-sock, the QNX network stack, pins its softirq and clock threads to each CPU." | `C: per-core view · pinned threads` |
| 1:35–2:15 | `C` back; filter `ipc_client`, select the first, Enter (detail line `QNX REPLY → ipc_server(...) ch2`); filter `ipc_server`, Enter, `T` | "QNX services talk by message passing. This client is blocked in REPLY: it sent a message to ipc_server on channel 2 and is waiting for the answer. On the server, the thread waits in RECEIVE, and the title shows its channel queues: one client stuck in SEND on channel 1, one waiting for a reply on channel 2." | `IPC: REPLY → ipc_server(pid) ch2 · channel queues` |
| 2:15–2:30 | Filter `btop`, Enter, `T`: `btop_main` and `btop_runner` both `5r` | "With --rt-safe, btop drops itself to priority 5 before it starts its threads, so a monitor never preempts real-time work." | `--rt-safe: btop at priority 5` |
| 2:30–2:52 | Tab B: `./scripts/check_patches.py && ls patches`, then the end of `docs/evidence/verify_all.log` with `[ALL PASS]` | "Seven small patches on a pinned commit of the official port, every change guarded for QNX, and one script that builds, boots QNX, replays these scenarios and checks the screen. Three fixes are already proposed upstream as pull requests 7, 8 and 9." | `7 patches · verify_all: ALL PASS · github.com/jmvbj/btop-qnx8-port` |

## Tips

- Start the demo programs 10 minutes early; longer blocked times (e.g. `12m`) read better.
- Pause 1–2 s between keys so viewers can follow.
- Do not switch to unrelated windows.
- If the video runs long, cut the `pidin` shot (0:15–0:30) first.
- Subtitles matching this narration: `docs/video_subtitles.srt` (upload it on YouTube as English
  captions; shift the times if your recording differs).
- Watch the recording once before uploading: under 3 minutes, captions readable, visibility "Public".
