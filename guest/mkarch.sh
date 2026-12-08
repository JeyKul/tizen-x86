#!/bin/sh
set -e
pacman-key --init >/dev/null 2>&1; pacman-key --populate archlinux >/dev/null 2>&1
mkdir -p /target/var/lib/pacman /target/var/cache/pacman/pkg
pacman --root /target --cachedir /target/var/cache/pacman/pkg -Sy --noconfirm --needed \
  filesystem bash coreutils glibc firefox ffmpeg intel-media-driver libva-utils mesa \
  pipewire pipewire-pulse wireplumber noto-fonts ttf-dejavu xdg-utils ca-certificates 2>&1 | tail -5
rm -rf /target/var/cache/pacman/pkg/*
du -sh /target
