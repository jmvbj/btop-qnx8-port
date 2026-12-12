#!/usr/bin/env python3
"""Check patches/*.patch: every added or removed line in a shared upstream file must be inside #if defined(__QNX__) ... #endif.

Exceptions:
  - files under src/qnx/ are only compiled on QNX and need no guard;
  - Makefile changes are inside its qnx platform branch (checked by hand, see patch 0001).
Usage: check_patches.py [patch directory]     exit code 0 means all patches pass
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
    depth = 0                  # nesting depth of QNX guards added by the patch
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
            errors.append(f"{patch.name}:{no}: {current}: change not guarded by __QNX__: {raw[:100]}")
    return errors


def main() -> int:
    root = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1] / "patches"
    patches = sorted(root.glob("*.patch"))
    if not patches:
        print(f"[ERROR] no patches in {root}", file=sys.stderr)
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
