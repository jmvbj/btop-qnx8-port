#!/usr/bin/env bash
# 收集 WSL 中 QNX 开发环境的实际信息（只读）
export HOME=/home/xie
echo "os: $(. /etc/os-release; echo "$PRETTY_NAME")  kernel: $(uname -r)"
echo "cpu: $(nproc)  mem: $(free -m | awk '/Mem:/{print $2" MB"}')  disk /: $(df -h / | awk 'NR==2{print $4" free of "$2}')"
echo "user: $(id)"
echo "kvm: $(ls -l /dev/kvm)"
echo "HOME in login shell: $(bash -lc 'echo $HOME')"
echo "--- 目录大小"
du -sh ~/qnx800 ~/qnx ~/.qnx ~/qnx_images ~/btop-qnx8-port ~/qnx_dl 2>/dev/null
ls ~/qnx800 ~/qnx_images/x86_64 ~/qnx_images/x86_64/output 2>/dev/null
echo "--- SDP"
source ~/qnx800/qnxsdp-env.sh >/dev/null
echo "QNX_HOST=$QNX_HOST"; echo "QNX_TARGET=$QNX_TARGET"
cat "$QNX_TARGET/etc/qversion" 2>/dev/null
for t in qcc q++ ntox86_64-gcc ntox86_64-g++ ntoaarch64-gcc mkqnximage mkifs ntox86_64-gdb; do printf '%-16s %s\n' "$t" "$(command -v $t || echo -)"; done
ntox86_64-g++ --version | head -1
ls "$QNX_TARGET" ; ls "$QNX_TARGET/aarch64le" >/dev/null 2>&1 && echo "aarch64le target: present"
echo "--- 许可"
~/qnx/qnxsoftwarecenter/qnxsoftwarecenter_clt -listLicenseKeys 2>/dev/null | sed -E 's/[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}/XXXX-XXXX-XXXX-XXXX-XXXX/' | tail -2
echo "--- 已安装基线与包数量"
~/qnx/qnxsoftwarecenter/qnxsoftwarecenter_clt -listInstalledRoots -destination ~/qnx800 2>/dev/null | tail -5
echo "--- 镜像选项"
grep -E "^OPT_(CPU|RAM|IP|HOSTNAME|SECURE_PROCFS|SSH_IDENT|USERS|DATA_SIZE|SYS_SIZE)=" ~/qnx_images/x86_64/output/options
echo "--- 宿主工具"
for t in qemu-system-x86_64 qemu-system-aarch64 git gcc python3 rsync script gh; do printf '%-20s %s\n' "$t" "$(command -v $t || echo -)"; done
qemu-system-x86_64 --version | head -1
python3 -c 'import pyte, PIL; print("pyte", pyte.__version__ if hasattr(pyte,"__version__") else "ok", "PIL", PIL.__version__)'
echo "--- ~/bin"
ls -la ~/bin 2>/dev/null
echo "--- ssh"
ls -la ~/.ssh | grep qnx
echo "--- QNX 目标机"
cd ~/btop-qnx8-port && source scripts/common.sh && qnx_ssh 'uname -a; pidin info | head -2; ls /data; echo users:; cut -d: -f1 /etc/passwd | tr "\n" " "' 2>&1
