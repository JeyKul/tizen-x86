#!/bin/sh
dnf -y -q install clang-resource-filesystem clang-devel >/dev/null 2>&1
f=$(find / -name opencl-c-base.h -not -path '/proc/*' -not -path '/w/*' 2>/dev/null | head -1); echo "$f"
d=$(dirname "$f"); mkdir -p /w/out/clanginc; cp -a "$d/." /w/out/clanginc/; echo "$d" > /w/out/clanginc.path
