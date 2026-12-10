# 官方基线缺口分析（任务 2.3）

基线：`qnx-ports/btop` @ `6aaf30bcdb6b7f0e156758bbdc40df9b11ab3a3e`（分支 `qnx-1.4.6`），文件 `src/qnx/btop_collect.cpp`（1085 行）。
运行证据：`docs/evidence/baseline_screen.txt`（QEMU + KVM，4 核，160x45 终端）。

## 1. 官方已实现
| 模块 | 实现方式（源码位置） | 运行情况 |
|---|---|---|
| 每核 CPU 利用率 | `ClockId(1, i+1)` 读 procnto 第 i+1 个线程（idle_cpu_i）的 CPU 时间，`1 - Δidle/Δwall` | 界面显示 C0 到 C3，正常 |
| CPU 型号与频率 | `syspage cpuinfo` | 显示 `Intel 686 F6M15`、`2.496GHz` |
| 负载均值 | 不支持，显示 `Unavailable`（源码注释说明了原因） | 正常 |
| 内存 | 解析 `/proc/vm/stats`（`page_count`、`pages_allocated`、`pages_free`、`cache_*`） | Total 1.99GiB，正常 |
| 磁盘 | `popen("mount")` 解析挂载表 + `statvfs` | 显示 data/system/boot |
| 网络 | `getifaddrs` + `sysctl(NET_RT_IFLIST)` 取 `if_data` | vtnet0，10.0.2.15，正常 |
| 进程列表 | 遍历 `/proc`，`DCMD_PROC_INFO`、`DCMD_PROC_MAPDEBUG_BASE`、`DCMD_PROC_ASINFO`（RSS） | 21 个进程，正常 |
| 进程状态 | 只读 **tid 1** 的 `DCMD_PROC_TIDSTATUS`，把 `STATE_*` 映射成单字符（如 Send `>`、Receive `<`、Reply `=`），详情框显示文字 | 正常 |
| 优先级 | `info.priority`（进程基础优先级）填入 Nice 列 | 无调度策略 |
| 内核进程过滤 | 默认过滤 PID 1（procnto），避免其 CPU 占用显示为巨大数值 | 正常 |

## 2. 增强项对照
| 编号 | 增强 | 官方现状 | 结论 |
|---|---|---|---|
| S1 | 每核利用率 | **已实现** | 从增强清单移除 |
| S2 | 线程 `last_cpu` | 无，未遍历线程 | 做 |
| S3 | Runmask | 无 | 做（`DCMD_PROC_THREADCTL`） |
| S4 | 按核分布视图 | 无 | 做，成为多核主打 |
| M1 | 线程状态 | 部分：只有 tid 1 的单字符状态 | 增强为逐线程状态 |
| M2 | IPC 阻塞链 | 无（未读 `blocked.connect`） | 做，主打 |
| M3 | 优先级与策略 | 部分：进程基础优先级，无策略 | 增强为线程 `priority/real_priority/policy`，如 `63f` |
| M4 | 通道数与队列 | 无 | 做 |
| M5 | `/dev/shmem` | **主动过滤**（`fstype == shmem` 被跳过）；`statvfs("/dev/shmem")` 返回 0，`df` 也显示 0 | 需要改用其他数据源（见第 4 节，待决策） |
| M6 | `--rt-safe` | 无 | 做 |

## 3. 官方代码中的可疑问题（可作为独立 PR）
| 编号 | 位置 | 问题 | 风险 | 状态 |
|---|---|---|---|---|
| B1 | `Makefile` QNX 分支 | 缺 `-D_QNX_SOURCE`，SDP 8.0 + GCC 12.2 下 `isatty`/`kill`/`getpid` 不可见，**无法编译** | 高 | 已修复：`patches/0001` |
| B2 | `src/btop_config.cpp` | `constexpr` 函数调用 `getenv`，GCC 12 报错（GCC 13+ 放行） | 高 | 已修复：`patches/0001` |
| B3 | `Proc::qnx_proc_states` | 表里没有 `STATE_SEND_NOTIFY`（30）；`STATE_TIMEOUT_MAX` 与 `STATE_CREATE` 都等于 24，`STATE_CREATE` 那一项实际不生效；使用 `.at()` 查表，遇到不在表中的状态会抛 `std::out_of_range` | 中 | 已修复：`patches/0002`（按代码审查修复，未在目标机上触发该状态） |
| B4 | `Proc::collect` | `new_proc.cpu_s` 被赋值为 `info.start_time`（纳秒），详情框按秒计算运行时长 | 中 | **已在目标机复现**（Elapsed 显示 `19270649108`）；已修复：`patches/0002`，修复后显示 `00:16:54`，与实际一致 |
| B5 | `Proc::collect` | `open(ctl)` 失败未检查，随后对 `-1` 调用 `devctl` 与 `close` | 低 | 已修复：`patches/0002` |

## 4. 待用户决策
- **M5 `/dev/shmem` 数据源**：`statvfs` 对 `/dev/shmem` 返回全 0，原设计"用 statvfs 显示占用"不可行。可选：
  - A：读取 `/proc/vm/stats` 的 `cache_shmem` 作为共享内存总量，在 Mem 面板加一行 `Shmem`；
  - B：遍历 `/dev/shmem` 下的对象累加大小，在 Disk 面板显示；
  - C：降级为文档说明，不实现。
  - 建议 A：数据来自内核计数，开销小，改动集中在 Mem 面板。

## 5. 结论
- 官方基础移植质量较好，五大面板都可用。我们的增强重点调整为：**线程级多核视图（S2、S3、S4）** 与 **微内核 IPC 视图（M1 到 M4）**，外加 M6。
- B1、B2 是"在当前 SDP 8.0 上能否编译"的问题，可以作为第一个独立 PR，价值明确，合并概率高。
