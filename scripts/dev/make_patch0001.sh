#!/usr/bin/env bash
# Generate patch 0001: fix the two errors that stop qnx-1.4.6 from building with QNX SDP 8.0 (GCC 12.2)
#  1) the Makefile's qnx branch lacks -D_QNX_SOURCE, so isatty/kill/getpid are not declared
#  2) Config::get_xdg_state_dir() is constexpr but calls getenv(); GCC 13+ accepts it (P2448), GCC 12 does not
set -euo pipefail
export HOME=/home/xie
WORK="$HOME/btop_work/baseline"
OUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/patches/0001-qnx-fix-build-with-sdp800-gcc12.patch"
cd "$WORK"
git checkout -q -- Makefile src/btop_config.cpp

# 1) Makefile: add -D_QNX_SOURCE after -lsocket in the qnx branch
python3 - <<'PY'
import re, pathlib
p = pathlib.Path("Makefile"); s = p.read_text()
old = "else ifeq ($(PLATFORM_LC),qnx)\n\tPLATFORM_DIR := qnx\n\tTHREADS\t:= $(shell nproc || echo 1)\n\toverride ADDFLAGS += -lsocket\n"
new = old + "\toverride ADDFLAGS += -D_QNX_SOURCE\n"
assert old in s, "Makefile qnx branch does not match"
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
assert old in s, "btop_config.cpp function header does not match"
p.write_text(s.replace(old, new, 1))
PY

mkdir -p "$(dirname "$OUT")"
git diff -- Makefile src/btop_config.cpp > "$OUT"
echo "[OK] patch written: $OUT"
cat "$OUT"
