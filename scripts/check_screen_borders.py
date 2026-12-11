#!/usr/bin/env python3
"""越界绘制检查：btop 全屏时，每一行的第一个和最后一个字符都必须是框线字符。
某一行文字超出右边框时，终端会自动折行，下一行的左边框会被覆盖，从而被本检查发现。
用法：check_screen_borders.py <screen.txt> [cols]    退出码 0 表示通过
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
            bad.append(f"  行 {no}: 首字符 {first!r} 末字符 {last!r} 长度 {len(line)}: {line[:60]!r}")
    if bad:
        print(f"[FAIL] {path}: {len(bad)} 行边框被破坏")
        print("\n".join(bad[:10]))
        return 1
    print(f"[OK] {path}: {len(lines)} 行边框完整")
    return 0


if __name__ == "__main__":
    sys.exit(main())
