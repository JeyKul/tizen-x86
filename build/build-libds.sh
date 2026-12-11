#!/bin/sh
# Build Tizen's libds (gles+pixman renderers, like the "normal" RPM variant)
# inside the Tizen sysroot (run via podman --rootfs). Source in /libds-src.
set -e
cd /libds-src
export CFLAGS="-O2 -g"
export PKG_CONFIG_PATH=/opt/mesa-pc
[ -d build-gles ] || meson setup --prefix /usr --libdir /usr/lib64 --bindir /usr/bin \
	-Dtests=false -Drenderers=gles,pixman build-gles 2>&1 | tail -15
ninja -C build-gles 2>&1 | grep -E "FAILED|error:|warning: .*dmabuf|Linking target src/libds.so" | head -30
ls -la build-gles/src/libds.so*
