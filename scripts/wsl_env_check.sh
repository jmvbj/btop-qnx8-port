#!/usr/bin/env bash
# Check the QNX SDP 8.0 host environment: toolchain, C++20 support, target version
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_sdp || exit 1
echo "QNX_HOST=$QNX_HOST"
echo "QNX_TARGET=$QNX_TARGET"
for t in ntox86_64-g++ qcc q++ mkqnximage mkifs qemu-system-x86_64; do printf '%-20s %s\n' "$t" "$(command -v "$t" || echo 'not found')"; done
ntox86_64-g++ --version | head -1
printf 'KVM writable: %s\n' "$( [ -w /dev/kvm ] && echo yes || echo no )"

echo "--- C++20 test ---"
tmpd="$(mktemp -d)"; trap 'rm -rf "$tmpd"' EXIT
cat > "$tmpd/t20.cpp" <<'EOF'
#include <span>
#include <ranges>
#include <format>
#include <cstdio>
int main(){ int a[]={1,2,3}; std::span s(a); int sum=0; for(int v: s|std::views::filter([](int x){return x>1;})) sum+=v; std::printf("%s\n", std::format("sum={}", sum).c_str()); }
EOF
if ntox86_64-g++ -std=c++20 -O2 "$tmpd/t20.cpp" -o "$tmpd/t20" 2>"$tmpd/err"; then
  file "$tmpd/t20" | cut -c1-140; echo "C++20 (with std::format) = OK"
else
  echo "C++20 test failed:"; head -5 "$tmpd/err"; exit 1
fi
echo "--- target version ---"
cat "$QNX_TARGET/etc/qversion" 2>/dev/null || echo "(no qversion)"
