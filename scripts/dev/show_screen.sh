#!/usr/bin/env bash
# Print rows and columns of docs/evidence/<tag>_screen.txt. Usage: show_screen.sh <tag> <first row> <last row> [first column]
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
f="$REPO_ROOT/docs/evidence/${1:?tag}_screen.txt"
sed -n "${2:-1},${3:-45}p" "$f" | cut -c"${4:-1}"-
