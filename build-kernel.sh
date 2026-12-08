#!/bin/sh
# Build the PC kernel: Tizen emulator-kernel source + kernel/tizen-pc.config
# (stock emulator config + iwlwifi, USB Ethernet, NVMe, i2c-hid, built-in firmware).
set -eu
cd "$(dirname "$0")"
B=https://download.tizen.org/snapshots/TIZEN/Tizen/Tizen-Unified/latest/repos/emulator/source
mkdir -p src/kernel && cd src/kernel
srpm=$(curl -sL $B/ | grep -oE 'emulator-kernel-[0-9][^"]*\.src\.rpm' | head -1)
[ -f $srpm ] || curl -LO $B/$srpm
bsdtar xf $srpm && tar xf emulator-kernel-*.tar.gz
K=$(ls -d emulator-kernel-*/ | head -1)
# firmware embedded via CONFIG_EXTRA_FIRMWARE (from the host's linux-firmware, zstd-compressed on Arch)
mkdir -p $K/fw/i915 $K/fw/rtl_nic
for f in $(sed -n 's/^CONFIG_EXTRA_FIRMWARE="\(.*\)"/\1/p' ../../kernel/tizen-pc.config); do
	case $f in regulatory.db*) curl -sfL -o $K/fw/$f https://git.kernel.org/pub/scm/linux/kernel/git/wens/wireless-regdb.git/plain/$f ;;
	*) zstd -qdf /usr/lib/firmware/$f.zst -o $K/fw/$f ;; esac
done
cp ../../kernel/tizen-pc.config $K/.config
make -C $K olddefconfig && make -C $K -j"$(nproc)" bzImage
mkdir -p ../../kernel/custom && cp $K/arch/x86/boot/bzImage ../../kernel/custom/bzImage
