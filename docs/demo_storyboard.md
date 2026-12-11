# 演示视频分镜（目标 2:45，上限 3:00）

比赛要求：上传 YouTube 并设为公开；展示项目在目标设备（QNX 8.0 QEMU）上运行；不得包含第三方商标或版权音乐（建议不配乐或使用自录环境音）；评委不保证看 3 分钟之后的内容。

## 录制前准备（约 10 分钟，不入镜）

1. 在 WSL 中启动虚拟机与演示靶子：
   ```sh
   cd ~/btop-qnx8-port
   ./scripts/run_qemu.sh start
   ./scripts/build_qnx.sh && ./scripts/build_demo.sh
   ./scripts/deploy_demo.sh start
   scp -i ~/.ssh/id_ed25519_qnx -P 2222 dist/btop root@127.0.0.1:/data/btop
   ```
2. 打开 Windows Terminal，字体 Cascadia Mono 12 号，窗口调到约 **160 列 × 45 行**（可在终端里运行 `tput cols; tput lines` 确认）。
3. 开两个标签页：
   - 标签 A（btop）：`ssh -i ~/.ssh/id_ed25519_qnx -p 2222 root@127.0.0.1`
   - 标签 B（宿主，用于展示构建）：`cd ~/btop-qnx8-port`
4. **去掉第三方商标**：btop 的 CPU 框默认显示 CPU 型号（含 "Intel"）。在标签 A 先执行一次：
   ```sh
   mkdir -p ~/.config/btop && echo 'custom_cpu_name = "QEMU x86_64"' > ~/.config/btop/btop.conf
   ```
   btop 退出时会把完整配置写回这个文件，`custom_cpu_name` 会保留。
5. 在标签 A 先启动一次 btop，让 CPU 曲线积累 2 分钟以上再开始录制：
   `TERM=xterm-256color /data/btop --force-utf --rt-safe`
   确认 CPU 框标题显示 `QEMU x86_64`，没有 "Intel" 字样。
6. 录屏工具：Windows 自带 Xbox Game Bar（`Win+Alt+R` 开始/停止），或 OBS。分辨率 1920×1080。录屏范围只选终端窗口，避免任务栏、浏览器等其他软件标志入镜。

## 分镜

| 时间 | 画面与操作 | 旁白（英文） | 屏幕字幕 |
|---|---|---|---|
| 0:00–0:15 | 标签 A：btop 全屏。缓慢指一下 CPU 框底边的 `QNX rt-safe 5r`、磁盘面板首位的 `shmem` | "This is btop running on QNX 8.0 in QEMU with four CPUs. It is built on the official QNX port, plus our patches that show what only a microkernel RTOS can tell you." | `btop on QNX 8.0 · official port + QNX runtime views` |
| 0:15–0:30 | 按 `q` 退出，运行 `pidin -p mc_burner -f aibhJ \| head -12`，停 3 秒，再重新启动 btop | "Normally you get this from pidin: text, one snapshot at a time." | `before: pidin` |
| 0:30–1:05 | 按 `f`，输入 `mc_burner`，回车；按 `↓` 选中，回车打开详情；按 `T` | "Press T for the thread view. Every thread with its state, priority and scheduling policy, the CPU it last ran on and its runmask. burn_cpu0 is pinned to CPU 0, burn_cpu1 is a FIFO thread pinned to CPU 1, burn_float moves between CPUs. Below, a thread waits on a mutex, another on a condition variable." | `T: threads · prio+policy · last CPU · runmask` |
| 1:05–1:35 | 按 `T` 返回；按 `Del` 清空过滤；按 `C` | "Press C for the per-core view: each core's load and the threads running there. A star means pinned. Below, every pinned thread in the system — here you can see that io-sock, the QNX network stack, pins its softirq and clock threads to each CPU." | `C: per-core view · pinned threads` |
| 1:35–2:15 | 按 `C` 返回；过滤 `ipc_client`，选中第一个，回车（详情行显示 `QNX REPLY → ipc_server(...) ch2`）；再过滤 `ipc_server`，回车，按 `T` | "QNX services talk by message passing. This client is blocked in REPLY: it sent a message to ipc_server on channel 2 and is waiting for the answer. On the server, the thread waits in RECEIVE, and the title shows its channel queues: one client stuck in SEND on channel 1, one waiting for a reply on channel 2." | `IPC: REPLY → ipc_server(pid) ch2 · channel queues` |
| 2:15–2:30 | 过滤 `btop`，回车，按 `T`：`btop_main`、`btop_runner` 都是 `5r` | "With --rt-safe, btop drops itself to priority 5 before it starts its threads, so a monitor never preempts real-time work." | `--rt-safe: btop at priority 5` |
| 2:30–2:45 | 切到标签 B：运行 `./scripts/check_patches.py && ls patches`，再滚动显示 `docs/evidence/verify_all.log` 末尾的 `[ALL PASS]` | "Six small patches on a pinned commit of the official port, every change guarded for QNX, and one script that builds, boots QNX, replays these scenarios and checks the screen. Two fixes are already proposed upstream as pull requests 7 and 8." | `6 patches · verify_all: ALL PASS · github.com/jmvbj/btop-qnx8-port` |

## 录制注意

- 演示靶子运行时间越长，阻塞时长（如 `12m`）越直观，可以提前 10 分钟启动。
- 按键之间停 1 到 2 秒，让评委看清画面。
- 每个镜头之间不要切到无关窗口；不要让浏览器、其他软件的商标入镜。
- 如果超时，优先删减 0:15–0:30 的 pidin 对比镜头。
- 录完先自己从头看一遍，确认 3 分钟以内、字幕清楚，再上传 YouTube，可见性选"公开"。
