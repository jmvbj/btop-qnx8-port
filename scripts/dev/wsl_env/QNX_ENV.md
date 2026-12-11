# WSL 中的 QNX 8.0 开发环境说明

本文记录这台机器上 QNX 开发环境的组成、日常用法和注意事项，供后续开发其他项目使用。
文档位置：WSL 中的 `~/QNX_ENV.md`（即 `/home/xie/QNX_ENV.md`）；仓库副本：`btop-qnx8-port/scripts/dev/wsl_env/QNX_ENV.md`。
最后核对：2026-12-11。第 3 节的命令、模板与目录属性已由 `scripts/dev/wsl_env/verify_env.sh` 实测通过（标注"未实测"的除外）。

## 1. 总览

| 项目 | 值 |
|---|---|
| Windows | Windows 11，i5-12450H，8 核 12 线程，16 GB 内存 |
| WSL 发行版 | `Ubuntu`（Ubuntu 24.04.3 LTS，WSL2，内核 6.6.87.2），虚拟磁盘位于 `D:\WSL\Ubuntu_System` |
| WSL 资源 | 12 个 CPU，约 7.8 GB 内存，根分区约 945 GB 可用 |
| 用户 | `xie`（UID 1000），属于 `sudo`、`kvm`、`docker` 组 |
| KVM | `/dev/kvm` 可用，`xie` 可直接使用，无需 root |
| QNX SDP | 8.0.0，基线 `com.qnx.qnx800/8.0.0.00141`，位于 `~/qnx800`（3.6 GB） |
| 工具链 | `ntox86_64-gcc/g++ 12.2.0`、`qcc`/`q++`、`ntoaarch64-gcc`、`ntox86_64-gdb`、`mkifs`、`mkqnximage` |
| 目标架构 | `x86_64` 与 `aarch64le` 的库都已安装 |
| QNX 许可 | QNX SDP 8.0 Education（Development Seat with IDE），非商业，已激活 |
| 虚拟机 | QNX 8.0 x86_64，QEMU 8.2.2 + KVM，4 核，2 GB，SSH 端口 `127.0.0.1:2222` |

## 2. 目录

| 路径 | 内容 | 能否删除 |
|---|---|---|
| `~/qnx800/` | QNX SDP 8.0（`host/` 宿主工具，`target/qnx/` 头文件与库） | 不能，删除后需重新登录 myQNX 下载 |
| `~/qnx/qnxsoftwarecenter/` | QNX Software Center 2.0.4，命令行工具 `qnxsoftwarecenter_clt` | 不建议，用于更新与装包 |
| `~/.qnx/` | 许可文件（`license/licenses`）与 Software Center 缓存（874 MB） | **许可文件不能删**；缓存可清 |
| `~/qnx_images/x86_64/` | `mkqnximage` 生成的虚拟机镜像（`output/ifs.bin`、`output/disk-qemu.vmdk`） | 可以，用 `build_image.sh` 重建 |
| `~/.ssh/id_ed25519_qnx{,.pub}` | 登录虚拟机 root 的密钥（已写入镜像的 `authorized_keys`） | 不能，删除后要重建镜像 |
| `~/btop-qnx8-port/` | btop 项目的工作副本，`scripts/` 中的脚本也是本环境的公共工具 | 不建议 |
| `~/qnx-projects/` | 新项目放这里；`hello/` 是最小模板 | 自由使用 |
| `~/qnx_dl/` | SDP 安装包、安装脚本与日志 | 可以；**日志中含许可密钥，不要外传** |
| `~/bin/` | 便捷命令 `qnxvm`、`qnxssh`、`qnxcp`、`qnxexec` | 可以，用 `install_env_tools.sh` 重建 |

## 3. 日常使用

### 3.1 打开环境

```sh
wsl -d Ubuntu                         # 在 Windows PowerShell 中进入 WSL
source ~/qnx800/qnxsdp-env.sh         # 每个新终端都要执行一次，设置 QNX_HOST、QNX_TARGET、PATH
```

可以把第二行加入 `~/.bashrc`，以后自动生效：

```sh
echo 'source ~/qnx800/qnxsdp-env.sh >/dev/null' >> ~/.bashrc
```

### 3.2 虚拟机

| 命令 | 作用 |
|---|---|
| `qnxvm start` | 启动虚拟机（后台运行，约 8 秒后可 SSH） |
| `qnxvm status` / `qnxvm stop` | 查看状态 / 关机 |
| `qnxssh` | 以 root 登录虚拟机的 shell |
| `qnxssh 'pidin info'` | 在虚拟机里执行一条命令 |
| `qnxcp a.out /data/` | 复制文件到虚拟机（默认目标 `/data/`） |
| `qnxexec ./probe.sh` | 把本地脚本复制到虚拟机 `/tmp` 并执行 |

虚拟机说明：
- 镜像由 `mkqnximage` 生成：`--cpu=4 --ram=2G --ip=10.0.2.15 --secure-procfs=no`，主机名 `qnx8`，root 用 SSH 密钥登录。
- 网络是 QEMU user 模式：虚拟机可以访问外网，宿主只能通过转发端口 `2222` 访问虚拟机。
- 分区（实测）：`/` 与 `/proc/boot` 是只读的启动镜像（IFS）；`/data`（515 MB）、`/system`（312 MB）、`/boot` 是磁盘上的 qnx6 分区，可写且重启后保留。
- `/tmp` 和 `/var` 是指向 `/data/var/tmp`、`/data/var` 的链接，**重启后不会清空**，要自己清理。
- 自己的程序建议放 `/data/` 下；`/system` 存放系统组件，可写但不建议改动。
- 重建镜像（`build_image.sh`）会覆盖整个磁盘，虚拟机里的文件全部丢失，重要文件先用 `scp` 取回。
- 控制台输出记录在 `~/qnx_images/x86_64/output/qemu_console.log`，启动失败时先看这里。
- **关闭 WSL（`wsl --shutdown` 或中断命令）时，虚拟机会一起关掉**，需要重新 `qnxvm start`。

### 3.3 开发一个新程序

```sh
cp -r ~/qnx-projects/hello ~/qnx-projects/myapp && cd ~/qnx-projects/myapp
make                # 交叉编译到 build/x86_64/hello
make run            # 复制到虚拟机 /data/ 并运行
make ARCH=aarch64le # 交叉编译 ARM64 版本（本机没有 ARM 虚拟机，只能编译）
```

手工编译：

```sh
qcc -Vgcc_ntox86_64 -O2 -Wall -o hello hello.c        # C
q++ -Vgcc_ntox86_64_cxx -std=c++20 -o app app.cpp      # C++
ntox86_64-g++ -std=c++23 -o app app.cpp -lsocket       # 直接用 GCC 驱动；网络功能要加 -lsocket
```

### 3.4 移植开源项目的常用参数

| 情况 | 做法 |
|---|---|
| `kill`、`isatty`、`getpid` 等 POSIX 函数"未声明" | 加 `-D_QNX_SOURCE` |
| 网络相关符号缺失 | 链接 `-lsocket`（不需要 `-lpthread`、`-lrt`，已在 libc 中） |
| CMake 项目 | 用 `qnx-ports/build-files` 仓库中的工具链文件，或设 `CMAKE_C_COMPILER=qcc`、`CMAKE_SYSTEM_NAME=QNX` |
| `constexpr` 中调用非 constexpr 函数被拒 | SDP 8.0 的 GCC 是 12.2，比较新的 C++ 宽松规则不一定支持 |
| 查结构体或宏 | 头文件在 `$QNX_TARGET/usr/include`；`sys/procfs.h`、`sys/debug.h`、`sys/neutrino.h` 最常用 |

### 3.5 调试

- 虚拟机里已运行 `qconn`（`/system/bin/qconn`），也有 `pdebug`（`/system/bin/pdebug`）。QEMU 目前只转发了 SSH 端口 22；要用 VS Code 的 QNX 插件、Momentics 或 `ntox86_64-gdb` 远程调试，可以用 SSH 隧道转发端口，例如在虚拟机里运行 `pdebug 8000`，宿主执行 `ssh -i ~/.ssh/id_ed25519_qnx -p 2222 -L 8000:127.0.0.1:8000 root@127.0.0.1`，再在 gdb 中 `target qnx 127.0.0.1:8000`。【这一流程未在本机实测】
- 线程与进程状态：`qnxssh 'pidin -p <名称>'`；CPU 占用：`qnxssh hogs`；也可以直接用本项目的 btop：`qnxssh` 登录后运行 `TERM=xterm-256color /data/btop --force-utf`。
- 系统日志：`qnxssh slog2info`。

## 4. 重建与维护

| 需求 | 命令 |
|---|---|
| 重建虚拟机镜像（改 CPU 数、内存、加用户等） | `cd ~/btop-qnx8-port && ./scripts/build_image.sh`（先 `qnxvm stop`；选项写在脚本里） |
| 换一个镜像目录 / 端口 / 密钥 | 设置环境变量 `QNX_IMG_DIR`、`QNX_SSH_PORT`、`QNX_SSH_KEY` 后再用上面的命令（定义在 `scripts/common.sh`） |
| 检查工具链是否正常 | `~/btop-qnx8-port/scripts/wsl_env_check.sh` |
| 安装更多 QNX 包 | `~/qnx/qnxsoftwarecenter/qnxsoftwarecenter_clt -myqnx.user <账号> -myqnx.password <密码> -listAccessible`，再用 `-installPackage <包名> -destination ~/qnx800` |
| 重建 `~/bin` 命令与模板 | `bash ~/btop-qnx8-port/scripts/dev/wsl_env/install_env_tools.sh` |
| 运行 ARM 虚拟机 | 需要 `sudo apt install qemu-system-arm`，并用 `mkqnximage --arch=aarch64le` 另建镜像（目前未安装） |

安装 SDP 时遇到过的问题与解决办法见 `~/btop-qnx8-port/CODELAB.md` 第 1 节。

## 5. 注意事项

- **许可**：SDP 是非商业许可，只能用于学习、原型和非商业项目。SDP 的头文件、库和二进制不要放进公开仓库。
- **保密**：myQNX 密码、许可证书上的序列号与 License Key、`~/qnx_dl/install_sdp.log` 都不要外传或提交到 Git。
- **HOME 变量**：从 Windows 用 `wsl -- bash -c ...` 调命令时，`HOME` 可能被设成 `C:Users32717`。用 `bash -lc` 或 `wsl --cd /home/xie` 可避免；仓库脚本已在 `common.sh` 中自动纠正。
- **路径**：Windows 盘符在 WSL 中是 `/mnt/c`、`/mnt/d`。在 `/mnt/*` 上编译很慢，项目请放在 `~/` 下。
- **换行符**：在 Windows 编辑器里改过的脚本可能带 CRLF，在 Linux 中执行会出错，用 `sed -i 's/\r$//' 文件` 修正。
- **没有 KVM 时**（例如 VPS），QNX 镜像中的 sshd 在启动时崩溃过，不要依赖软件模拟。

## 6. 与 btop 项目的关系

`~/btop-qnx8-port` 是比赛项目的工作副本（远端 https://github.com/jmvbj/btop-qnx8-port ），其中的
`scripts/common.sh`、`run_qemu.sh`、`qnx_exec.sh`、`build_image.sh` 同时也是本环境的公共工具，`~/bin` 中的命令都调用它们。
如果以后要删除或移动这个目录，先把 `scripts/` 复制到别处，并修改 `~/bin` 中命令的路径。
