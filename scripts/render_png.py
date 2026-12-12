#!/usr/bin/env python3
"""Replay a raw terminal recording (with ANSI colors) in a virtual terminal and render it as a PNG.
Usage: render_png.py <raw.txt> <out.png> [cols] [rows] [font size]
Needs: python3-pyte, python3-pil, fonts-dejavu-core (DejaVu has the box-drawing and braille characters)
"""
import sys

import pyte
from PIL import Image, ImageDraw, ImageFont

FONT_REGULAR = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
FONT_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"
FONT_BRAILLE = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
DEFAULT_FG = (204, 204, 204)
DEFAULT_BG = (0, 0, 0)
NAMED = {
    "black": (0, 0, 0), "red": (205, 49, 49), "green": (13, 188, 121), "brown": (229, 229, 16),
    "yellow": (229, 229, 16), "blue": (36, 114, 200), "magenta": (188, 63, 188), "cyan": (17, 168, 205),
    "white": (229, 229, 229), "brightblack": (102, 102, 102), "brightred": (241, 76, 76),
    "brightgreen": (35, 209, 139), "brightyellow": (245, 245, 67), "brightblue": (59, 142, 234),
    "brightmagenta": (214, 112, 214), "brightcyan": (41, 184, 219), "brightwhite": (255, 255, 255),
}


def to_rgb(color, default):
    if color in (None, "default"):
        return default
    if color in NAMED:
        return NAMED[color]
    if isinstance(color, str) and len(color) == 6:
        try:
            return tuple(int(color[i:i + 2], 16) for i in (0, 2, 4))
        except ValueError:
            return default
    return default


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    raw_path, out_path = sys.argv[1], sys.argv[2]
    cols = int(sys.argv[3]) if len(sys.argv) > 3 else 160
    rows = int(sys.argv[4]) if len(sys.argv) > 4 else 45
    size = int(sys.argv[5]) if len(sys.argv) > 5 else 15

    with open(raw_path, "rb") as f:
        data = f.read()
    # Keep only btop's output: cut before the first text the shell prints when the test stops btop
    cuts = [i for i in (data.find(b"Terminated"), data.find(b"BTOP_EXIT"), data.rfind(b"\x1b[?1049l")) if i > 0]
    if cuts:
        data = data[:min(cuts)]

    screen = pyte.Screen(cols, rows)
    pyte.ByteStream(screen).feed(data)

    regular = ImageFont.truetype(FONT_REGULAR, size)
    bold = ImageFont.truetype(FONT_BOLD, size)
    braille = ImageFont.truetype(FONT_BRAILLE, size + 2)
    cw = int(round(regular.getlength("M")))
    ascent, descent = regular.getmetrics()
    ch = ascent + descent + 1

    img = Image.new("RGB", (cols * cw, rows * ch), DEFAULT_BG)
    draw = ImageDraw.Draw(img)
    for y in range(rows):
        line = screen.buffer[y]
        for x in range(cols):
            c = line[x]
            fg = to_rgb(c.fg, DEFAULT_FG)
            bg = to_rgb(c.bg, DEFAULT_BG)
            if c.reverse:
                fg, bg = bg, fg
            if bg != DEFAULT_BG:
                draw.rectangle([x * cw, y * ch, (x + 1) * cw - 1, (y + 1) * ch - 1], fill=bg)
            if c.data and c.data != " ":
                # The monospace font lacks braille (used by btop's graphs), use DejaVu Sans for those
                font = braille if 0x2800 <= ord(c.data[0]) <= 0x28FF else (bold if c.bold else regular)
                draw.text((x * cw, y * ch), c.data, font=font, fill=fg)
    img.save(out_path)
    print(f"[OK] {out_path} {img.size[0]}x{img.size[1]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
