#!/usr/bin/env bash
export HOME=/home/xie
source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
cd "$HOME/btop_work/baseline"
FLAGS="-std=c++23 -pthread -DFMT_HEADER_ONLY -D_FILE_OFFSET_BITS=64 -D_QNX_SOURCE -O2 -isystem include -Isrc -Iobj"
echo "== 804 行所在函数（向上找 constexpr / 函数头）=="
sed -n '780,830p' src/btop_config.cpp
echo "== 完整错误上下文 =="
ntox86_64-g++ $FLAGS -c -o /tmp/cfg.o src/btop_config.cpp 2>&1 | grep -v '^ *|' | head -25
