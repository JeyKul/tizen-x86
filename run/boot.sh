#!/bin/sh
cd "$(dirname "$0")"
exec qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 4G -machine q35 -vga none \
  -kernel ../kernel/boot/bzImage.x86_64 \
  -append "console=ttyS0,115200 rw ibt=off video=Virtual-1:720x1280-32@60 dpi=2950 $EXTRA" \
  -drive file=rootfs.qcow2,if=virtio -drive file=sysdata.qcow2,if=virtio -drive file=swap.img,if=virtio,format=raw \
  -device virtio-gpu-gl-pci,xres=720,yres=1280 -display gtk,gl=on,zoom-to-fit=on \
  -device virtio-tablet-pci -device virtio-keyboard-pci \
  -serial file:serial.log -nic user,model=virtio-net-pci,hostfwd=tcp::26101-:26101,hostfwd=tcp::2222-:22
