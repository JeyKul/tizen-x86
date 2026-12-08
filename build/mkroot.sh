#!/bin/sh
# Runs inside a Fedora container: install Tizen RPMs into /sysroot.
set -e
U=https://download.tizen.org/snapshots/TIZEN/Tizen/Tizen-Unified/tizen-unified_20261208.065531/repos/emulator/packages/
B=https://download.tizen.org/snapshots/TIZEN/Tizen/Tizen-Base/tizen-base_20261130.045135/repos/standard/packages/
dnf -y -q install dnf-plugins-core >/dev/null 2>&1 || true
dnf -y --installroot=/sysroot --releasever=/ --nogpgcheck --setopt=install_weak_deps=False \
  --use-host-config --disablerepo='*' --repofrompath=tu,$U --repofrompath=tb,$B --enablerepo=tu --enablerepo=tb \
  --setopt=tu.gpgcheck=0 --setopt=tb.gpgcheck=0 \
  install bash coreutils cpp binutils libstdc++-devel gcc gcc-c++ glibc-devel make meson ninja python3 python3-mako python3-packaging python3-PyYAML \
  bison flex pkg-config 'pkgconfig(expat)' 'pkgconfig(libdrm)' 'pkgconfig(libudev)' 'pkgconfig(wayland-client)' \
  'pkgconfig(wayland-server)' 'pkgconfig(wayland-protocols)' 'pkgconfig(tpl-egl)' 'pkgconfig(libtbm)' 'pkgconfig(libtdm)' \
  'pkgconfig(zlib)' 'pkgconfig(dlog)' 'pkgconfig(libsystemd)' 'pkgconfig(ttrace)' 'pkgconfig(libdrm_intel)' \
  wayland-devel capi-network-bluetooth-devel hal-api-bluetooth-devel hal-api-wifi-devel hal-api-common-devel findutils sed grep gawk tar gzip patch 2>&1 | tail -25
