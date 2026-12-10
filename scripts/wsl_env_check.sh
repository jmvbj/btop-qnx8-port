#!/usr/bin/env bash
# 校验 QNX SDP 8.0 宿主环境：工具链位置、C++20 能力、目标版本
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_sdp || exit 1
echo "QNX_HOST=$QNX_HOST"
echo "QNX_TARGET=$QNX_TARGET"
for t in ntox86_64-g++ qcc q++ mkqnximage mkifs qemu-system-x86_64; do printf '%-20s %s\n' "$t" "$(command -v "$t" || echo 未找到)"; done
ntox86_64-g++ --version | head -1
printf 'KVM 可写: %s\n' "$( [ -w /dev/kvm ] && echo 是 || echo 否 )"

echo "--- C++20 测试 ---"
tmpd="$(mktemp -d)"; trap 'rm -rf "$tmpd"' EXIT
cat > "$tmpd/t20.cpp" <<'EOF'
#include <span>
#include <ranges>
#include <format>
#include <cstdio>
int main(){ int a[]={1,2,3}; std::span s(a); int sum=0; for(int v: s|std::views::filter([](int x){return x>1;})) sum+=v; std::printf("%s\n", std::format("sum={}", sum).c_str()); }
EOF
if ntox86_64-g++ -std=c++20 -O2 "$tmpd/t20.cpp" -o "$tmpd/t20" 2>"$tmpd/err"; then
  file "$tmpd/t20" | cut -c1-140; echo "C++20(含 std::format)=OK"
else
  echo "C++20 测试失败:"; head -5 "$tmpd/err"; exit 1
fi
echo "--- 目标版本 ---"
cat "$QNX_TARGET/etc/qversion" 2>/dev/null || echo "(无 qversion)"
