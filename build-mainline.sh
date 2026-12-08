#!/bin/sh
# Build a mainline kernel for Tizen: Arch's config (all common drivers as modules)
# + kernel/mainline-tizen.fragment (Smack, Tizen logger, built-in initramfs, boot drivers).
# usage: ./build-mainline.sh <workdir> [version]   (needs ~25 GB free in <workdir>)
set -eu
W=${1:?workdir}; V=${2:-7.3.5}
R=$(cd "$(dirname "$0")" && pwd)
E=$(ls -d "$R"/src/kernel/emulator-kernel-*/ 2>/dev/null | head -1)
[ -n "$E" ] || { echo "run ./build-kernel.sh first (needs the Tizen emulator kernel source for drivers/tizen and ramfs/)"; exit 1; }
mkdir -p "$W" && cd "$W"
[ -f linux-$V.tar.xz ] || curl -LO https://cdn.kernel.org/pub/linux/kernel/v${V%%.*}.x/linux-$V.tar.xz
[ -d linux-$V ] || tar xf linux-$V.tar.xz
cd linux-$V
cp -r "$E/drivers/tizen" drivers/ && rm -f drivers/tizen/*.o drivers/tizen/built-in.a drivers/tizen/.*.cmd
cp "$E/include/uapi/linux/logger.h" include/uapi/linux/
grep -q 'drivers/tizen/Kconfig' drivers/Kconfig || sed -i 's|^endmenu$|source "drivers/tizen/Kconfig"\n\nendmenu|' drivers/Kconfig
grep -q 'tizen/' drivers/Makefile || echo 'obj-y				+= tizen/' >> drivers/Makefile
cp -r "$E/ramfs" .
cp "$R/kernel/arch-$V.config" .config
./scripts/kconfig/merge_config.sh -m .config "$R/kernel/mainline-tizen.fragment"
./scripts/config -d DEBUG_INFO_DWARF5 -d DEBUG_INFO_DWARF4 -d DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT -d DEBUG_INFO_BTF -e DEBUG_INFO_NONE
make olddefconfig
make -j"$(nproc)" bzImage modules
echo "built: $PWD/arch/x86/boot/bzImage; install with tools/install-mainline.sh $PWD"
