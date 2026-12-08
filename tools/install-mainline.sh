#!/bin/sh
# Install the mainline kernel (bzImage, modules, firmware) onto a running Tizen PC over sdb.
# usage: tools/install-mainline.sh <kernel-build-dir> [firmware-dir]
set -eu
K=${1:?kernel build dir}
FW=${2:-/usr/lib/firmware}
T="$(dirname "$0")/tsdb"
V=$(make -s -C "$K" kernelrelease)
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

make -s -C "$K" INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1 modules_install
rm -f "$STAGE/lib/modules/$V/build" "$STAGE/lib/modules/$V/source"
echo "kernel $V, modules: $(du -sh "$STAGE/lib/modules/$V" | cut -f1)"

"$T" root on >/dev/null
"$T" shell 'mount -o remount,rw /'
# one archive instead of thousands of small sdb pushes (toybox has tar)
tar -C "$STAGE/lib/modules" -cf "$STAGE/modules.tar" "$V"
"$T" push "$STAGE/modules.tar" /tmp/modules.tar
"$T" shell "rm -rf /usr/lib/modules/$V; toybox tar -xf /tmp/modules.tar -C /usr/lib/modules && rm /tmp/modules.tar && chsmack -r -a _ /usr/lib/modules/$V"
"$T" shell "depmod -a $V && echo depmod ok"
# linux-firmware as shipped by the host (zstd-compressed; the kernel decompresses it)
tar -C "$FW" -cf "$STAGE/firmware.tar" .
"$T" push "$STAGE/firmware.tar" /var/tmp/firmware.tar
"$T" shell "toybox tar -xf /var/tmp/firmware.tar -C /usr/lib/firmware && rm /var/tmp/firmware.tar && chsmack -r -a _ /usr/lib/firmware && echo firmware ok"
"$T" push "$K/arch/x86/boot/bzImage" /tmp/bzImage-mainline
"$T" shell 'E=$(blkid -L TIZENBOOT); mkdir -p /tmp/esp && mount -t vfat $E /tmp/esp &&
	cp /tmp/bzImage-mainline /tmp/esp/tizen/bzImage-mainline &&
	printf "title   Tizen (mainline %s)\nlinux   /tizen/bzImage-mainline\noptions console=tty0 rw systemd.hostname=localhost\n" '"$V"' > /tmp/esp/loader/entries/tizen-mainline.conf &&
	sync && ls -la /tmp/esp/tizen /tmp/esp/loader/entries && umount /tmp/esp'
echo "installed; select 'Tizen (mainline $V)' in the boot menu"
