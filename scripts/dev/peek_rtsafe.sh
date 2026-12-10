#!/usr/bin/env bash
# 开发辅助：查看 --rt-safe 需要挂载的上游代码位置
cd "$HOME/btop-qnx8-port/build_work/btop/src" || exit 1
echo "==== btop_draw.cpp Cpu::draw 重绘块"; sed -n '588,606p' btop_draw.cpp
echo "==== btop.cpp 解析之后"; sed -n '860,875p' btop.cpp
echo "==== btop.cpp 线程创建"; sed -n '1082,1096p' btop.cpp
echo "==== includes"; grep -n -E '^#include "btop' btop.cpp btop_cli.cpp
