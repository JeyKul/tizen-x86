#!/bin/sh
set -e
dnf -y -q install gcc gcc-c++ meson ninja-build python3-mako python3-pyyaml python3-packaging bison flex \
  llvm-devel clang-devel libclc-devel spirv-llvm-translator-devel spirv-tools-devel libdrm-devel expat-devel \
  zlib-devel libzstd-devel 2>&1 | tail -3
llvm-config --version
cd /w/mesa-src && rm -rf bclc
meson setup bclc -Dgallium-drivers=iris -Dvulkan-drivers= -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled \
  -Dgles1=disabled -Dgles2=disabled -Dopengl=false -Dllvm=enabled -Dshared-llvm=enabled \
  -Dintel-clc=enabled -Dinstall-intel-clc=true -Dstatic-libclc=all 2>&1 | grep -E 'ERROR|intel|clc|LLVM' | head -20
ninja -C bclc src/intel/compiler/intel_clc 2>&1 | tail -3
cp bclc/src/intel/compiler/intel_clc /w/out/
ldd /w/out/intel_clc
