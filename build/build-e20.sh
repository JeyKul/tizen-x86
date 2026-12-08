#!/bin/sh
# Build Tizen's Enlightenment inside the Tizen sysroot (run via podman --rootfs).
set -e
cd /e20-src
export CFLAGS="-O2 -g -DE_LOGGING=2 -DUSE_E_APPINFO" CXXFLAGS="-O2 -g"
[ -d builddir ] || meson setup builddir --prefix /usr --libdir /usr/lib64 --bindir /usr/bin -Dtests=false -Dpixmap_lifetime_probe=false 2>&1 | tail -15
ninja -C builddir -j"$(nproc)" 2>&1 | grep -E "FAILED|error:|^\[[0-9]+/[0-9]+\] Linking target src/bin/enlightenment$" | head -20
ls -la builddir/src/bin/enlightenment
