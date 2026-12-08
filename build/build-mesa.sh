#!/bin/sh
set -e
cd /mesa-src
rm -rf build
meson setup --prefix /hal build/ \
  --buildtype=plain -Dc_args="-O2 -g" -Dcpp_args="-O2 -g" \
  -Dc_link_args="-lttrace" -Dcpp_link_args="-lttrace" \
  -Dlibdir=/hal/lib64 \
  -Dgallium-va=disabled -Dgallium-vdpau=disabled -Dgallium-xa=disabled \
  -Dglx=disabled -Ddraw-use-llvm=false -Dllvm=disabled -Dgbm=enabled \
  -Dplatforms="tizen" \
  -Dgallium-drivers=i915,softpipe,virgl,iris,crocus \
  -Dvulkan-drivers= -Dintel-clc=system 2>&1 | tail -30
ninja -C build -j$(nproc) 2>&1 | tail -15
DESTDIR=/mesa-out ninja -C build install >/dev/null
