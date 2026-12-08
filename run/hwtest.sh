#!/bin/sh
# Boot the real HDD (as sda via AHCI) in QEMU, snapshot mode: never writes the disk.
cd "$(dirname "$0")"
: > hwtest.log
exec timeout ${T:-150} qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 4G -machine q35 -vga none \
  -kernel ../kernel/boot/bzImage.x86_64 -append "console=ttyS0,115200 ibt=off rw" \
  -drive file=${DISK:-/dev/sda},format=raw,if=none,id=d0,snapshot=on -device ahci,id=ahci -device ide-hd,drive=d0,bus=ahci.0 \
  -device virtio-gpu-gl-pci -display ${DISP:-egl-headless} -serial file:hwtest.log -nic none
