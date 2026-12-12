#!/usr/bin/env bash
# Self-test of check_patches.py: an unguarded change must fail, a guarded one must pass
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
echo "unguarded: exit $bad (expected 1), guarded: exit $good (expected 0)"
[ "$bad" -eq 1 ] && [ "$good" -eq 0 ]
