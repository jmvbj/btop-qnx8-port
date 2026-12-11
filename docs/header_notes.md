# QNX SDP 8.0 头文件核对记录（任务 1.4）

环境：WSL2 Ubuntu 24.04，SDP 安装于 `/home/xie/qnx800`，`ntox86_64-g++ 12.2.0`（`QNX8.0.0-ra7e8d3cd…-1008`），`$QNX_TARGET/etc/qversion` = `8.0.0`。
原始提取输出由 `scripts/probe_headers.sh` 生成到本地 `/tmp/header_probe_raw.txt`。它含 QNX SDP 头文件原文，属于 BlackBerry 专有内容，不提交到仓库；本文只记录字段名与用法。

## 1. 进程信息 `procfs_info` = `debug_process_t`（`sys/debug.h:166`）
可用字段：`pid`、`parent`、`flags`、`uid`/`gid`/`euid`…、`num_chancons`、`num_fdcons`、`num_threads`、`num_timers`、`start_time`、`utime`、`stime`（ns）、`priority`（进程基础优先级，`_Uint8t`）、`crit_proc`、`private_mem`（MAP_PRIVATE 内存字节数）。

结论：
- `priority` **存在**于 `procfs_info`，但是"进程基础优先级"；线程实际优先级与策略要从 `procfs_status` 读。
- `num_chancons` 是"通道 + 连接"的合计，不等于通道数；通道数需 `DCMD_PROC_CHANNELS`。
- `private_mem` 可直接作为进程内存，无需遍历 `DCMD_PROC_MAPINFO`。

## 2. 线程信息 `procfs_status` = `debug_thread_t`（`sys/debug.h:209`，64 位版）
关键字段：
| 字段 | 类型 | 用途 |
|---|---|---|
| `tid` | `pthread_t` | 线程号；`DCMD_PROC_TIDSTATUS` 返回 `>= tid` 的下一个线程，用于遍历 |
| `priority` / `real_priority` | `_Uint8t` | 当前（可能被继承抬高）与真实优先级 |
| `policy` | `_Uint8t` | `SCHED_FIFO=1`、`SCHED_RR=2`、`SCHED_OTHER=3`、`SCHED_SPORADIC=4`（`sched.h`） |
| `state` | `_Uint8t` | `STATE_*`（`sys/states.h`） |
| `last_cpu` | `_Uint16t` | **S2：线程最近运行的 CPU** |
| `blocked.connect.pid` / `.chid` / `.coid` / `.scoid` | union | **M2：SEND/REPLY 时的服务端 PID 与通道** |
| `blocked.sync.id` | union | MUTEX/CONDVAR/SEM 时的同步对象 |
| `blocked.join.tid` | union | JOIN 等待目标线程 |
| `sutime` | `_Uint64t` | 线程累计运行时间（ns）；**S1：idle 线程 `sutime` 增量可算每核利用率** |
| `nsec_since_block` | `_Uint64t` | 已阻塞时长（ms 精度），可作为 IPC 卡顿时长显示 |

模板核对：`st.blocked.connect.pid` 字段名**正确**。

## 3. 通道 `procfs_channel` = `debug_channel_t`（`sys/debug.h:381`）
字段：`chid`、`type`、`flags`、`send_queue_depth`、`pulse_queue_depth`、`receive_queue_depth`、`reply_queue_depth`。
- `DCMD_PROC_CHANNELS`（`__DIOF`）返回数组，条目数通过 `devctl` 的 `dev_info_ptr`（第 5 个参数）返回。【需在目标机验证】
- **M4 增强点**：除通道数外，还可显示各通道的 send/receive/reply 队列深度，直接反映服务端积压情况。

## 4. Runmask（S3）
- **SDP 8.0 中不存在 `DCMD_PROC_RUNMASK`**（模板与原设计有误）。
- 读取方式：`DCMD_PROC_THREADCTL`（`procfs_threadctl{tid, cmd, data[1024]}`），`cmd = _NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT`（10）或 `_NTO_TCTL_RUNMASK_GET_AND_SET`（6），`data` 内放 `struct _thread_runmask{ int size; unsigned runmask[size]; unsigned inherit_mask[size]; }`，`size = RMSK_SIZE(_syspage_ptr->num_cpu)`；runmask 全 0 表示"只读取不设置"。【需在目标机验证该调用不需要额外权限】
- 头文件：`sys/neutrino.h:434-500`，`RMSK_SIZE(num_cpu) = ((num_cpu-1)/__INT_BITS__ + 1)`。

## 5. 名称与内存
- `procfs_debuginfo{ vaddr; char path[]; }`（柔性数组），`DCMD_PROC_MAPDEBUG_BASE` 取可执行路径，需自带缓冲区。
- `procfs_mapinfo{ vaddr, size, flags, dev, offset, ino, paddr }`。

## 6. 其他
- `syspage`：`num_cpu`（`_Uint16t`，`sys/syspage.h:490`）；`cpuinfo_entry{cpu, speed, flags, smp_hwcoreid, name, ...}`。
- `pthread_timedjoin` 存在（官方补丁已使用），`getloadavg` 不存在（官方补丁显示 "Unavailable"）。
- `ClockId(pid, tid)` + `ClockTime` 可取任一线程 CPU 时间，可作为 S1 的备选来源。

## 6b. 目标机实测修正（2026-12-10）
- `blocked.sync` 有 `id` 与 `sync` 两个字段：**同步对象地址是 `sync`**（与 `pidin` 显示一致）；`id` 比它大 4。
- `DCMD_PROC_THREADCTL` 以 `O_RDONLY` 打开的 `/proc/<pid>/ctl` 即可执行 `_NTO_TCTL_NAME`（`new_name_len = -1`）与 `_NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT`（两个掩码全 0），root 下成功；执行后用 `pidin` 复查，Runmask 未改变。
- `DCMD_PROC_TIDSTATUS` 返回 `tid >=` 请求值的第一个线程，可用于遍历全部线程。
- `debug_process_t.start_time` 是从纪元起算的纳秒数（修正后 Elapsed 与实际运行时长一致）。
- 服务端线程接收优先级 10 的客户端消息后，`priority` 与 `real_priority` 都变为 10（设定值为 FIFO 40）。
- `/proc/vm/stats` 的 `cache_shmem` 随 `/dev/shmem` 对象写入精确变化（写入 16MiB，增加 16MiB）；`vm_shmem` 随对象个数变化。

## 7. 对设计的修正
| 原设计 | 修正 |
|---|---|
| `DCMD_PROC_RUNMASK` | 改用 `DCMD_PROC_THREADCTL` + `_NTO_TCTL_RUNMASK_GET_AND_SET_INHERIT` |
| 进程内存遍历 `MAPINFO` | 直接用 `procfs_info.private_mem` |
| 通道数用 `num_chancons` | 不行，必须用 `DCMD_PROC_CHANNELS` |
| 优先级取 `procfs_info.priority` | 取线程 `procfs_status.priority/real_priority/policy` |
