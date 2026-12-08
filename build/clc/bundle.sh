#!/bin/sh
set -e
dnf -y -q install llvm-libs clang-libs spirv-llvm-translator spirv-tools-libs libdrm >/dev/null 2>&1 || true
mkdir -p /w/out/lib
for l in $(ldd /w/out/intel_clc | awk '/=>/{print $3} /ld-linux/{print $1}'); do cp -L "$l" /w/out/lib/; done
ls /w/out/lib | wc -l
