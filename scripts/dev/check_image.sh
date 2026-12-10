#!/usr/bin/env bash
export HOME=/home/xie
cd "$HOME/qnx_images/x86_64"
echo "== ssh-ident 选项 =="; grep -i -E 'ssh|users|ip|cpu|ram' output/options | head -20
echo "== authorized_keys 是否写入 =="; grep -rl -E 'authorized_keys|id_ed25519_qnx' output/build/ 2>/dev/null | head
grep -h -E 'authorized_keys' output/build/*.build 2>/dev/null | head -5
echo "== 网络与 sshd 启动配置 =="; grep -h -E 'io-sock|sshd|ifconfig|vtnet|dhcp' output/build/*.build 2>/dev/null | head -15
echo "== local 目录 =="; ls local 2>/dev/null; cat local/options 2>/dev/null | head -20
