#!/usr/bin/env python3
"""把终端原始输出（含 ANSI 转义序列）回放到虚拟终端，输出最后一帧的纯文本截图。
用法：render_tty.py <raw.txt> <out.txt> [cols] [rows]
"""
import sys

import pyte


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    raw_path, out_path = sys.argv[1], sys.argv[2]
    cols = int(sys.argv[3]) if len(sys.argv) > 3 else 160
    rows = int(sys.argv[4]) if len(sys.argv) > 4 else 45
    try:
        with open(raw_path, "rb") as f:
            data = f.read()
    except OSError as e:
        print(f"[ERROR] 读取失败: {e}", file=sys.stderr)
        return 1

    # btop 退出时会切回主屏并清屏；截取最后一次退出备用屏（ESC[?1049l）之前的内容
    cut = data.rfind(b"\x1b[?1049l")
    if cut > 0:
        data = data[:cut]

    screen = pyte.Screen(cols, rows)
    stream = pyte.ByteStream(screen)
    stream.feed(data)
    lines = [line.rstrip() for line in screen.display]
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"[OK] 已渲染 {cols}x{rows} -> {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
