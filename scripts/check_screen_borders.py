#!/usr/bin/env python3
"""Overflow check: with btop full screen, the first and last character of every row must be a box-drawing character.
When text runs past the right border the terminal wraps it and overwrites the next row's left border, which this check detects.
Usage: check_screen_borders.py <screen.txt> [cols]    exit code 0 means the screen passes
"""
import sys

BOX = set("│╭╮╰╯├┤┬┴┼─┌┐└┘╎")


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    path = sys.argv[1]
    cols = int(sys.argv[2]) if len(sys.argv) > 2 else None
    try:
        lines = open(path, encoding="utf-8").read().rstrip("\n").split("\n")
    except OSError as e:
        print(f"[ERROR] {e}", file=sys.stderr)
        return 2
    bad = []
    for no, line in enumerate(lines, 1):
        if not line.strip():
            continue
        first, last = line[0], line.rstrip()[-1]
        if first not in BOX or last not in BOX or (cols and len(line) != cols):
            bad.append(f"  row {no}: first {first!r} last {last!r} length {len(line)}: {line[:60]!r}")
    if bad:
        print(f"[FAIL] {path}: {len(bad)} rows with a broken border")
        print("\n".join(bad[:10]))
        return 1
    print(f"[OK] {path}: all {len(lines)} rows have intact borders")
    return 0


if __name__ == "__main__":
    sys.exit(main())
