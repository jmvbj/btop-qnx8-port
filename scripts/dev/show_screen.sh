#!/usr/bin/env bash
# 打印 docs/evidence/<tag>_screen.txt 的指定行列范围。用法：show_screen.sh <tag> <起始行> <结束行> [起始列]
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
f="$REPO_ROOT/docs/evidence/${1:?tag}_screen.txt"
sed -n "${2:-1},${3:-45}p" "$f" | cut -c"${4:-1}"-
