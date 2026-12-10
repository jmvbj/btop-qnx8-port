#!/usr/bin/env python3
"""检查 patches/*.patch：对上游通用文件的新增或删除行必须位于 #if defined(__QNX__) ... #endif 之内。

例外：
  - src/qnx/ 下的文件本身只在 QNX 上编译，无需宏保护；
  - Makefile 的改动位于其 qnx 平台分支内（人工确认，见补丁 0001）。
用法：check_patches.py [补丁目录]     退出码 0 表示全部通过
"""
import pathlib
import re
import sys

EXEMPT = (re.compile(r"^src/qnx/"), re.compile(r"^Makefile$"))
OPEN = re.compile(r"^#\s*if\s+defined\(__QNX__\)")
ELSE = re.compile(r"^#\s*else\b")
CLOSE = re.compile(r"^#\s*endif\b")


def check(patch: pathlib.Path) -> list[str]:
    errors = []
    current = None
    depth = 0                  # 补丁新增的 QNX 宏块嵌套深度
    for no, raw in enumerate(patch.read_text(encoding="utf-8").splitlines(), 1):
        if raw.startswith("+++ b/"):
            current = raw[6:]
            depth = 0
            continue
        if raw.startswith(("--- ", "diff --git", "index ", "@@")) or current is None:
            continue
        if any(p.search(current) for p in EXEMPT):
            continue
        if not raw or raw[0] not in "+-":
            continue
        line = raw[1:].strip()
        if raw[0] == "+":
            if OPEN.match(line):
                depth += 1
                continue
            if depth and (ELSE.match(line) or CLOSE.match(line)):
                if CLOSE.match(line):
                    depth -= 1
                continue
        if depth == 0:
            errors.append(f"{patch.name}:{no}: {current}: 未受 __QNX__ 保护的改动: {raw[:100]}")
    return errors


def main() -> int:
    root = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1] / "patches"
    patches = sorted(root.glob("*.patch"))
    if not patches:
        print(f"[ERROR] {root} 下没有补丁", file=sys.stderr)
        return 1
    all_errors = []
    for p in patches:
        errs = check(p)
        all_errors += errs
        print(f"[{'OK' if not errs else 'FAIL'}] {p.name}")
    for e in all_errors:
        print(e)
    return 1 if all_errors else 0


if __name__ == "__main__":
    sys.exit(main())
