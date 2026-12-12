#!/usr/bin/env bash
# Development helper: sync the Windows checkout (/mnt/d/...) to an ext4 directory in WSL for fast builds.
# Never deletes files on the target (no --delete), so build_work/ and dist/ caches are kept.
# Usage: sync_to_wsl.sh <source> <target>
set -euo pipefail
SRC="${1:?source}"; DST="${2:?target}"
mkdir -p "$DST"
rsync -rlt --exclude '.git/' --exclude 'build_work/' --exclude 'build_work_ref/' --exclude 'dist/' "$SRC"/ "$DST"/
# Windows editors may write CRLF or a BOM; normalise
find "$DST/scripts" "$DST/patches" -type f \( -name '*.sh' -o -name '*.py' -o -name '*.patch' \) -exec sed -i '1s/^\xEF\xBB\xBF//; s/\r$//' {} +
[ -d "$DST/qnx_ext" ] && find "$DST/qnx_ext" "$DST/demo" -type f -exec sed -i '1s/^\xEF\xBB\xBF//; s/\r$//' {} + 2>/dev/null || true
chmod +x "$DST"/scripts/*.sh "$DST"/scripts/dev/*.sh
for f in "$DST"/scripts/*.sh "$DST"/scripts/dev/*.sh; do bash -n "$f" || { echo "[ERROR] syntax error: $f" >&2; exit 1; }; done
echo "[OK] synced $SRC -> $DST, script syntax OK"
