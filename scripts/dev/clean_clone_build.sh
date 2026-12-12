#!/usr/bin/env bash
# Reproducibility check: clone the public repository into a new directory and build it in one step
# Usage: clean_clone_build.sh <new directory, must not exist> [repository URL]
set -euo pipefail
D="${1:?new directory}"; URL="${2:-https://github.com/jmvbj/btop-qnx8-port.git}"
[ ! -e "$D" ] || { echo "[ERROR] $D exists, choose another directory" >&2; exit 1; }
git clone -q "$URL" "$D"
cd "$D"
echo "[INFO] commit: $(git log --oneline -1)"
python3 scripts/check_patches.py | tail -1
./scripts/build_qnx.sh 2>&1 | tail -3
./scripts/build_demo.sh | tail -1
sha256sum dist/btop
echo "[OK] clean build succeeded: $D"
