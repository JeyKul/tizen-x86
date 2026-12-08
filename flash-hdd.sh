#!/bin/sh
# Write Tizen emulator64 image to a SATA/USB disk for UEFI boot on real HW.
set -eu
cd "$(dirname "$0")"
DEV=${1:-/dev/sda}

lsblk -dno MODEL "$DEV" | grep -q WD10SPZX || { echo "$DEV is not the WD10SPZX, abort"; exit 1; }
lsblk -no LABEL "$DEV" | grep -qE 'PS4LINUX|emulator-rootfs' || { echo "$DEV has no PS4LINUX/Tizen partition, abort"; exit 1; }
grep -q "^$DEV" /proc/mounts && { echo "$DEV is mounted, abort"; exit 1; }

wipefs -a "$DEV"?* 2>/dev/null || true
sgdisk --zap-all "$DEV"
sgdisk -n1:0:+512M -t1:ef00 -c1:TIZENBOOT \
       -n2:0:+32G  -t2:8300 -c2:rootfs \
       -n3:0:+16G  -t3:8300 -c3:sysdata \
       -n4:0:+8G   -t4:8200 -c4:swap "$DEV"
partprobe "$DEV"; udevadm settle

mkfs.vfat -F32 -n TIZENBOOT "${DEV}1"
dd if=img/emulator-rootfs.img  of="${DEV}2" bs=4M conv=fsync status=progress
dd if=img/emulator-sysdata.img of="${DEV}3" bs=4M conv=fsync status=progress
e2fsck -fy "${DEV}2" || true; resize2fs "${DEV}2"
e2fsck -fy "${DEV}3" || true; resize2fs "${DEV}3"
mkswap -L emulator-swap "${DEV}4"
./apply-fixes.sh "${DEV}2"

M=$(mktemp -d)
mount "${DEV}1" "$M"
install -D /usr/lib/systemd/boot/efi/systemd-bootx64.efi "$M/EFI/BOOT/BOOTX64.EFI"
install -D kernel/boot/bzImage.x86_64 "$M/tizen/bzImage"
mkdir -p "$M/loader/entries"
printf 'default tizen.conf\ntimeout 3\n' > "$M/loader/loader.conf"
cat > "$M/loader/entries/tizen.conf" <<EOF
title   Tizen (emulator64 on HW)
linux   /tizen/bzImage
options console=tty0 ibt=off rw
EOF
cat > "$M/loader/entries/tizen-debug.conf" <<EOF
title   Tizen debug (shell on tty9)
linux   /tizen/bzImage
options console=tty0 ibt=off rw systemd.debug_shell loglevel=7
EOF
sync; umount "$M"; rmdir "$M"
lsblk -o NAME,SIZE,FSTYPE,LABEL "$DEV"
echo DONE
