#!/usr/bin/env python3
"""开发辅助：把 build_work_ref/qnx_ext_tail.cpp 拼入 qnx_ext/btop_qnx_ext.cpp，保留中间的 rt-safe 段。
任一锚点不匹配立即退出，不写文件。"""
import pathlib
import sys

root = pathlib.Path(__file__).resolve().parents[2]
f = root / "qnx_ext" / "btop_qnx_ext.cpp"
src = f.read_text(encoding="utf-8").replace("\r\n", "\n")
tail = (root / "build_work_ref" / "qnx_ext_tail.cpp").read_text(encoding="utf-8").replace("\r\n", "\n")

m_detail = "\tauto detail_line(size_t pid, const vector<Proc::proc_info>& plist, int width) -> string {"
m_rt = "\t//* ---------------------------------------------------------------- rt-safe"
m_views = "\t//* ---------------------------------------------------------------- views"
i_d, i_r, i_v, t_v = src.find(m_detail), src.find(m_rt), src.find(m_views), tail.find(m_views)
if min(i_d, i_r, i_v, t_v) < 0 or not (i_d < i_r < i_v):
    sys.exit(f"[ERROR] 锚点不匹配 detail={i_d} rt={i_r} views={i_v} tail_views={t_v}")

new = src[:i_d] + tail[:t_v] + src[i_r:i_v] + tail[t_v:]
for old, rep in (
    ("#include <algorithm>\n#include <cerrno>\n#include <cstring>\n",
     "#include <algorithm>\n#include <bit>\n#include <cctype>\n#include <cerrno>\n#include <cmath>\n#include <cstring>\n"),
    ('#include "../btop_draw.hpp"\n', '#include "../btop_draw.hpp"\n#include "../btop_input.hpp"\n'),
):
    if new.count(old) != 1:
        sys.exit(f"[ERROR] 头文件锚点不匹配: {old!r}")
    new = new.replace(old, rep)

if len(new) < len(src) // 2:
    sys.exit("[ERROR] 结果长度异常，未写入")
f.write_text(new, encoding="utf-8", newline="\n")
print(f"[OK] {f.name}: {len(src)} -> {len(new)} 字节")
