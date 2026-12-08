#!/bin/sh
# Run a program from the Arch guest userspace (/opt/arch) on Tizen's Wayland
# compositor, as the Tizen user "owner" with GPU (video) and display access.
R=/opt/arch
for d in dev dev/pts dev/shm proc sys run tmp; do
	grep -q " $R/$d " /proc/mounts || { mkdir -p "$R/$d"; mount --bind "/$d" "$R/$d"; }
done
cp -L /etc/resolv.conf "$R/etc/resolv.conf" 2>/dev/null
mkdir -p "$R/home/owner" && chown 5001:100 "$R/home/owner" && chsmack -a "*" "$R/home/owner"
# run with the generic app label: the compositor passes its keymap as a
# System::Run memfd, which Smack only lets User* labels receive
echo User > /proc/self/attr/current
exec chroot "$R" /usr/bin/setpriv --reuid=5001 --regid=100 --groups=29,44,201 --inh-caps=-all \
	/usr/bin/env -i HOME=/home/owner USER=owner PATH=/usr/bin \
	XDG_RUNTIME_DIR=/run/user/5001 WAYLAND_DISPLAY=wayland-0 MOZ_ENABLE_WAYLAND=1 MOZ_DISABLE_WAYLAND_PROXY=1 \
	LIBVA_DRIVER_NAME=iHD LANG=C.UTF-8 "$@"
