#!/bin/sh
set -e
U=https://download.tizen.org/snapshots/TIZEN/Tizen/Tizen-Unified/tizen-unified_20261208.065531/repos/emulator/packages/
B=https://download.tizen.org/snapshots/TIZEN/Tizen/Tizen-Base/tizen-base_20261130.045135/repos/standard/packages/
eval "set -- $(cat /e20-deps.txt)"
dnf -y --installroot=/sysroot --releasever=/ --nogpgcheck --setopt=install_weak_deps=False \
  --use-host-config --disablerepo='*' --repofrompath=tu,$U --repofrompath=tb,$B --enablerepo=tu --enablerepo=tb \
  --setopt=tu.gpgcheck=0 --setopt=tb.gpgcheck=0 install --skip-unavailable "$@" 2>&1 | tail -25
