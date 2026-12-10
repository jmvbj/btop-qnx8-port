#!/usr/bin/env bash
# 生成补丁 0001：修复官方 qnx-1.4.6 分支在 QNX SDP 8.0（GCC 12.2）上无法编译的两个问题
#  1) Makefile 的 QNX 分支缺少 -D_QNX_SOURCE，导致 isatty/kill/getpid 等声明不可见
#  2) Config::get_xdg_state_dir() 声明为 constexpr 但调用 getenv()；GCC 13+ 按 P2448 放行，GCC 12 报错
set -euo pipefail
export HOME=/home/xie
WORK="$HOME/btop_work/baseline"
OUT="/mnt/d/黑客松/qnx黑客松/btop-qnx8-port/patches/0001-qnx-fix-build-with-sdp800-gcc12.patch"
cd "$WORK"
git checkout -q -- Makefile src/btop_config.cpp

# 1) Makefile：在 qnx 分支的 -lsocket 后追加 -D_QNX_SOURCE
python3 - <<'PY'
import re, pathlib
p = pathlib.Path("Makefile"); s = p.read_text()
old = "else ifeq ($(PLATFORM_LC),qnx)\n\tPLATFORM_DIR := qnx\n\tTHREADS\t:= $(shell nproc || echo 1)\n\toverride ADDFLAGS += -lsocket\n"
new = old + "\toverride ADDFLAGS += -D_QNX_SOURCE\n"
assert old in s, "Makefile qnx 分支不匹配"
p.write_text(s.replace(old, new, 1))

p = pathlib.Path("src/btop_config.cpp"); s = p.read_text()
old = "\tstatic constexpr auto get_xdg_state_dir() -> std::optional<fs::path> {\n"
new = ("#if defined(__QNX__)\n"
       "\t// QNX SDP 8.0 ships GCC 12, which rejects calls to non-constexpr getenv() inside a\n"
       "\t// constexpr function (relaxed only in GCC 13 via P2448). The function is never\n"
       "\t// evaluated at compile time, so dropping constexpr here is behaviour-neutral.\n"
       "\tstatic auto get_xdg_state_dir() -> std::optional<fs::path> {\n"
       "#else\n"
       + old +
       "#endif\n")
assert old in s, "btop_config.cpp 函数头不匹配"
p.write_text(s.replace(old, new, 1))
PY

mkdir -p "$(dirname "$OUT")"
git diff -- Makefile src/btop_config.cpp > "$OUT"
echo "[OK] 补丁已生成: $OUT"
cat "$OUT"
