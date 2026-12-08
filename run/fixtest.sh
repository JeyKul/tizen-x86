#!/bin/sh
cd "$(dirname "$0")"
: > fixtest.log
exec timeout ${T:-120} qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 4G -machine q35 -vga none \
  -kernel ${KERNEL:-../kernel/boot/bzImage.x86_64} -append "console=ttyS0,115200 ibt=off rw" \
  -drive file=fixtest-rootfs.img,format=raw,if=none,id=d0 -device ahci,id=ahci -device ide-hd,drive=d0,bus=ahci.0 \
  -drive file=fixtest-sysdata.img,format=raw,if=none,id=d1 -device ide-hd,drive=d1,bus=ahci.1 \
  -drive file=swap.img,format=raw,if=virtio \
  -device virtio-gpu-gl-pci,max_outputs=2 -display egl-headless -serial file:fixtest.log -nic none
