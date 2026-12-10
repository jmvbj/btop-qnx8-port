# 向 qnx-ports/btop 提交 PR 的要求（任务 2.4）

来源：`qnx-ports/btop` 分支 `qnx-1.4.6` 的 `CONTRIBUTING.md`（继承自上游 aristocratos/btop），以及该仓库 PR 历史。

## 1. 目标分支
- 官方 QNX 开发分支是 `qnx-1.4.6`。历史 PR #3、#5、#6 都以它为 base；`main` 上的 QNX 支持已被 PR #4 回退。
- 结论：PR 的 base 选 `qnx-1.4.6`。
- 该仓库**未开启 Issues**，无法先提 bug 报告或功能请求，只能在 PR 描述中说明动机。

## 2. 规范要点
- 说明为什么需要该改动；不相关的改动拆成多个 PR。
- 修复未报告的 bug 时要说明 bug（本仓库无 Issues，写在 PR 描述里）。
- **主要由 AI 生成的代码必须在 PR 中标注 `[AI generated]`**；作者需理解代码，否则 PR 会被拒。
- 代码风格：Tab 缩进，宽 4；使用 `and`、`or`、`not`；左花括号与语句同行。
- 字符串格式化使用内置 `fmt` 库；不新增已有功能可替代的头文件。
- 用 RAII；为较大代码段加注释；避免写盘；日志只在重要变化时记录；注意性能开销。

## 3. 拆分计划
| PR | 内容 | 对应补丁 |
|---|---|---|
| PR-1 | SDP 8.0（GCC 12.2）构建修复：`_QNX_SOURCE`、`constexpr getenv` | `0001` |
| PR-2 | 状态表修复（B3），若目标机复现成立 | 待定 |
| PR-3 | 线程级视图：逐线程状态、优先级与策略、`last_cpu`、Runmask | 待定 |
| PR-4 | IPC 视图：阻塞链、通道与队列深度 | 待定 |
| PR-5 | `--rt-safe` | 待定 |

## 4. 需要用户决定
- 是否同意在 PR 中标注 `[AI generated]`。按规范，本项目代码主要由 AI 助手生成，**必须标注**，否则违反该仓库规则。
- PR 由谁提交：用户的 GitHub 账号 `jmvbj`，需要先 Fork `qnx-ports/btop`（Fork 只用于提 PR，不作为比赛提交仓库，不违反比赛规则）。
