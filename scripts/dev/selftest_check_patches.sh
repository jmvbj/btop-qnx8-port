#!/usr/bin/env bash
# check_patches.py 自测：未加保护的改动必须被判为失败，受保护的必须通过
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
d="$(mktemp -d)"; trap 'rm -rf "$d"' EXIT
mkdir -p "$d/bad" "$d/good"
cat > "$d/bad/0001-x.patch" <<'EOF'
--- a/src/btop_draw.cpp
+++ b/src/btop_draw.cpp
@@ -1,2 +1,3 @@
 int a;
+int unguarded;
 int b;
EOF
cat > "$d/good/0001-x.patch" <<'EOF'
--- a/src/btop_draw.cpp
+++ b/src/btop_draw.cpp
@@ -1,2 +1,5 @@
 int a;
+#if defined(__QNX__)
+int guarded;
+#endif
 int b;
EOF
python3 "$REPO_ROOT/scripts/check_patches.py" "$d/bad" >/dev/null; bad=$?
python3 "$REPO_ROOT/scripts/check_patches.py" "$d/good" >/dev/null; good=$?
echo "反例退出码=$bad（期望 1），正例退出码=$good（期望 0）"
[ "$bad" -eq 1 ] && [ "$good" -eq 0 ]
