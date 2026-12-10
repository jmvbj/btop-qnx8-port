#!/usr/bin/env bash
# 开发辅助：查看 Draw::Meter 接口与主题中的渐变名
cd "$HOME/btop-qnx8-port/build_work/btop/src" || exit 1
echo "==== Draw::Meter"; grep -n -B2 -A10 'class Meter' btop_draw.hpp
echo "==== 渐变名（*_start）"; grep -o -E '"[a-z_]+_start"' btop_theme.cpp | sort -u | tr '\n' ' '; echo
echo "==== 默认主题颜色键"; grep -o -E '\{"[a-z_]+", *"#' btop_theme.cpp | sed -E 's/\{"([a-z_]+)".*/\1/' | sort -u | tr '\n' ' '; echo
