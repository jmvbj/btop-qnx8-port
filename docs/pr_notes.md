# Contributing to qnx-ports/btop

Sources: `CONTRIBUTING.md` on branch `qnx-1.4.6` (inherited from aristocratos/btop) and the
repository's pull request history.

## 1. Target branch

- The QNX development branch is `qnx-1.4.6`; PRs #3, #5 and #6 used it as base, and QNX support on
  `main` was reverted by PR #4. Our PRs therefore target `qnx-1.4.6`.
- The repository has **no issue tracker**, so the motivation goes into the PR description.

## 2. Rules we follow

- Explain why the change is needed; split unrelated changes into separate PRs.
- Describe unreported bugs in the PR itself (no issue tracker).
- **Submissions where most of the code is AI generated must be marked `[AI generated]`**, and the
  author must understand the code.
- Style: tabs (width 4), `and`/`or`/`not`, opening brace on the same line.
- Use the bundled `fmt`; do not add includes when existing ones suffice.
- RAII, comments for larger sections, avoid writing to disk, log only important changes,
  benchmark changes with a noticeable cost (see `docs/evidence/perf_overhead.txt`).

## 3. Status

| PR | Content | Patch | Link |
|---|---|---|---|
| 1 | Build fix for SDP 8.0 (GCC 12.2): `_QNX_SOURCE`, `constexpr getenv` | `0001` | https://github.com/qnx-ports/btop/pull/7 (open) |
| 2 | State table lookup, Elapsed, unchecked `open()` | `0002` | https://github.com/qnx-ports/btop/pull/8 (open) |
| 3 | Stop polling `DCMD_PROC_ASINFO`, which faults procnto on exiting processes | `0007` | https://github.com/qnx-ports/btop/pull/9 (open) |
| later | Thread, IPC and per-core views; `/dev/shmem`; `--rt-safe`; thread names | `0003`–`0006` | to be proposed after the fixes are reviewed (the rules ask for a feature request first, and there is no issue tracker) |

PR branches live in the fork `jmvbj/qnx-ports-btop`, which is used only for pull requests; the
hackathon submission is this repository. PR texts: `docs/pr/PR-1.md`, `docs/pr/PR-2.md`,
`docs/pr/PR-3.md`.
