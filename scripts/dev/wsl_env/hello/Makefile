# 最小 QNX 8.0 项目模板
# 用法：source ~/qnx800/qnxsdp-env.sh 后
#   make              交叉编译 x86_64（默认，对应 QEMU 虚拟机）
#   make ARCH=aarch64le   交叉编译 ARM64
#   make run          复制到虚拟机 /data/ 并运行（需 qnxvm start）
ARCH    ?= x86_64
CC      := qcc -Vgcc_nto$(ARCH)
CFLAGS  ?= -O2 -g -Wall -Wextra -std=gnu11 -D_QNX_SOURCE
TARGET  := hello
OUT     := build/$(ARCH)

$(OUT)/$(TARGET): hello.c
	@mkdir -p $(OUT)
	$(CC) $(CFLAGS) -o $@ $<

run: $(OUT)/$(TARGET)
	qnxcp $< /data/
	qnxssh /data/$(TARGET)

clean:
	rm -rf build

.PHONY: run clean
