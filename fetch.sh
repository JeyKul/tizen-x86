#!/bin/sh
# Download the Tizen Unified emulator64 image + its kernel and unpack them.
# Uses the "latest" snapshot; pin SNAP to reproduce an exact build.
set -eu
cd "$(dirname "$0")"
SNAP=${SNAP:-latest}
B=https://download.tizen.org/snapshots/TIZEN/Tizen/Tizen-Unified/$SNAP
IMG=$B/images/emulator/tizen-headed-emulator64-wayland
mkdir -p dl img kernel
tgz=$(curl -sL $IMG/ | grep -oE 'tizen-unified_[^"]*emulator64-wayland\.tar\.gz' | head -1)
[ -f dl/$tgz ] || curl -L -o dl/$tgz $IMG/$tgz
tar xzf dl/$tgz -C img
krpm=$(curl -sL $B/repos/emulator/packages/x86_64/ | grep -oE 'emulator-kernel-[0-9][^"]*x86_64\.rpm' | head -1)
[ -f dl/$krpm ] || curl -L -o dl/$krpm $B/repos/emulator/packages/x86_64/$krpm
bsdtar xf dl/$krpm -C kernel
ls -la img kernel/boot
