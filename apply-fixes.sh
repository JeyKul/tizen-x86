#!/bin/sh
# Apply real-HW fixes to an unmounted Tizen rootfs partition via debugfs.
# Each fix is skipped if its file already exists.
set -eu
cd "$(dirname "$0")/hwdbg"
P=${1:-/dev/sda2}

missing() { debugfs -R "stat $1" "$P" 2>&1 | grep -q 'not found'; }
dbg() { debugfs -w "$P" -f - | grep -vE '^debugfs'; }
# put <dir> <name> <src> <mode>
put() { printf 'mkdir %s\nsif %s uid 0\nsif %s gid 0\nwrite %s %s/%s\nsif %s/%s uid 0\nsif %s/%s gid 0\nsif %s/%s mode 0100%s\n' \
	"$1" "$1" "$1" "$3" "$1" "$2" "$1" "$2" "$1" "$2" "$1" "$2" "$4"; }

# Replay the ext4 journal first: after a hard power-off it holds metadata
# debugfs ignores, and the next mount would replay it over our writes.
e2fsck -fy "$P" >/dev/null || [ $? -le 1 ]

S=/etc/systemd/system
missing $S/platform-extension-migration.service.d/after-tmp.conf &&
	put $S/platform-extension-migration.service.d after-tmp.conf after-tmp.conf 644 | dbg
missing $S/hwdbg.service && {
	put $S hwdbg.service hwdbg.service 644
	printf 'mkdir %s/sysinit.target.wants\nsymlink %s/sysinit.target.wants/hwdbg.service %s/hwdbg.service\n' $S $S $S
} | dbg
missing /etc/udev/rules.d/90-tizen-hw-internal.rules &&
	put /etc/udev/rules.d 90-tizen-hw-internal.rules 90-tizen-hw-internal.rules 644 | dbg
missing /usr/lib64/libtdm-hwfix.so &&
	put /usr/lib64 libtdm-hwfix.so libtdm-hwfix.so 755 | dbg
missing $S/display-manager.service.d/hwfix.conf &&
	put $S/display-manager.service.d hwfix.conf hwfix.conf 644 | dbg
# Mesa rebuilt with iris/crocus (stock x86 build has only i915/softpipe/virgl)
if missing /hal/lib64/.mesa-iris; then
	M="libgallium-24.3.4.so libglapi.so.0.0.0 gbm/dri_gbm.so driver/libEGL.so.1.0.0 driver/libGLESv1_CM.so.1.1.0 driver/libGLESv2.so.2.0.0"
	# remove first, settle with e2fsck, then write: rm+write in one debugfs session cross-links blocks
	for f in $M; do printf 'rm /hal/lib64/%s\nrm /hal/lib64/%s.disabled\n' $f $f; done | dbg 2>/dev/null || true
	e2fsck -fy "$P" >/dev/null 2>&1 || [ $? -le 1 ]
	{
	for f in $M; do put /hal/lib64/$(dirname $f) $(basename $f) mesa/$(basename $f) 755; done
	printf 'write /dev/null /hal/lib64/.mesa-iris\n'
	} | dbg
fi
# Wi-Fi HAL backend (net-config needs one; iwlwifi + firmware are in the kernel)
missing /hal/lib64/libhal-backend-wifi.so &&
	put /hal/lib64 libhal-backend-wifi.so libhal-backend-wifi.so 755 | dbg
# HAL identity/screen: model, CPU, 1920x1080, wifi feature on (model "Emulator" makes net-config fake Wi-Fi)
if missing /hal/etc/config/.hw-identity; then
	printf 'rm /hal/etc/config/model-config.xml\nrm /hal/etc/system_info_db\n' | dbg 2>/dev/null || true
	e2fsck -fy "$P" >/dev/null 2>&1 || [ $? -le 1 ]
	{ put /hal/etc/config model-config.xml hal-model-config.xml 644; put /hal/etc system_info_db hal-system_info_db 644
	  printf 'write /dev/null /hal/etc/config/.hw-identity\n'; } | dbg
fi
# pipewire: emulator audio HAL needs libm preloaded
missing $S/pipewire.service.d/libm.conf &&
	put $S/pipewire.service.d libm.conf pipewire-libm.conf 644 | dbg
# ALSA mixer state: Master is 0% by default on the Conexant codec (udev runs alsactl restore)
missing /var/lib/alsa/asound.state &&
	put /var/lib/alsa asound.state asound.state 644 | dbg
# audio.conf: the speaker sink never starts the PCM in IRQ mode on real HDA; use timer + buffering
if missing /hal/etc/multimedia/.hw-audio; then
	printf 'rm /hal/etc/multimedia/audio.conf\n' | dbg 2>/dev/null || true
	e2fsck -fy "$P" >/dev/null 2>&1 || [ $? -le 1 ]
	{ put /hal/etc/multimedia audio.conf hal-audio.conf 644; printf 'write /dev/null /hal/etc/multimedia/.hw-audio\n'; } | dbg
fi
# web runtime: per-URL user agent overrides (/etc/wrt-ua-overrides.json), used for youtube.com/tv
missing /etc/wrt-ua-overrides.json &&
	put /etc wrt-ua-overrides.json wrt-ua-overrides.json 644 | dbg
if missing /usr/share/wrt/app/src/.tzx86-ua; then
	printf 'rm /usr/share/wrt/app/src/runtime.js\n' | dbg 2>/dev/null || true
	e2fsck -fy "$P" >/dev/null 2>&1 || [ $? -le 1 ]
	{ put /usr/share/wrt/app/src runtime.js wrt-runtime.js 644; printf 'write /dev/null /usr/share/wrt/app/src/.tzx86-ua\n'; } | dbg
fi
# cursor theme (the image ships an empty /usr/share/icons/default) + patched enlightenment (hwfix/e20-cursor-map.patch)
if [ -f cursors-adwaita.tgz ] && missing /usr/share/icons/default/cursors/left_ptr; then
	t=$(mktemp -d); tar xzf cursors-adwaita.tgz -C "$t"
	{ printf 'mkdir /usr/share/icons/default/cursors\n'
	  for f in "$t"/cursors/*; do printf 'write %s /usr/share/icons/default/cursors/%s\n' "$(readlink -f "$f")" "$(basename "$f")"; done; } | dbg
	rm -rf "$t"
fi
if [ -f enlightenment ] && missing /usr/bin/.tzx86-e20; then
	printf 'rm /usr/bin/enlightenment\n' | dbg 2>/dev/null || true
	e2fsck -fy "$P" >/dev/null 2>&1 || [ $? -le 1 ]
	{ put /usr/bin enlightenment enlightenment 550; printf 'write /dev/null /usr/bin/.tzx86-e20\n'; } | dbg
fi
# Bluetooth HAL backend (bluetooth-frwk needs one; btusb comes with the mainline kernel)
missing /hal/lib64/libhal-backend-bluetooth.so &&
	put /hal/lib64 libhal-backend-bluetooth.so libhal-backend-bluetooth.so 755 | dbg
# Bluetooth: bt-service unit + D-Bus activation live in bluetooth-frwk-profile_common, which the
# emulator image lacks (Settings calls org.projectx.bt, which then doesn't exist)
missing /usr/lib/systemd/system/bluetooth-frwk.service && {
	put /usr/lib/systemd/system bluetooth-frwk.service bluetooth-frwk.service 644
	put /usr/share/dbus-1/system-services org.projectx.bt.service org.projectx.bt.service 644
	printf 'symlink /etc/systemd/system/multi-user.target.wants/bluetooth-frwk.service /usr/lib/systemd/system/bluetooth-frwk.service\n'
} | dbg
# Bluetooth scan dedup for the Flutter homescreen/settings (hwfix/btdedup), loaded via ld.so.preload
missing /usr/lib64/libbt-discovery-dedup.so && {
	put /usr/lib64 libbt-discovery-dedup.so libbt-discovery-dedup.so 755
	put /etc ld.so.preload ld.so.preload 644
} | dbg
e2fsck -fn "$P" | tail -1
