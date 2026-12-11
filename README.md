# Tizen on a real x86 PC

Running **Tizen Unified (Tizen 11, headed/Wayland)** on a normal x86_64 laptop,
without the Tizen SDK emulator. First in plain QEMU, then on real hardware
(HP ProBook 450 G4, Core i7-7500U, HD 620, Intel 7265 Wi-Fi).

Starting point is the official `tizen-headed-emulator64-wayland` image from
download.tizen.org. It is built for the SDK's QEMU fork ("maru"), but turns out to
boot on stock QEMU and, after fixing a handful of emulator-only assumptions, on
bare metal with GPU acceleration, Wi-Fi and sound.

## Status

| | QEMU (stock) | ProBook 450 G4 |
|---|---|---|
| Boot to UI (TV-style home) | ✅ | ✅ |
| GPU acceleration | ✅ virgl | ✅ iris (rebuilt Mesa) |
| Wi-Fi | – | ✅ iwlwifi 7265, WPA3 |
| Ethernet | ✅ virtio | ✅ r8169, USB r8152/ax88179/cdc |
| Sound | – | ✅ pipewire, HDA (Conexant CX8200) |
| Keyboard / touchpad clicks | ✅ | ✅ |
| Mouse cursor visible | ? | ✅ patched Enlightenment + cursor theme |
| Remote shell (`sdb`) | ✅ | ✅ over Wi-Fi |
| Bluetooth | – | ✅ mainline kernel (btusb/btintel), Tizen stack |
| Mainline kernel (7.3.5, Arch config) | ✅ | ✅ modules + linux-firmware |
| Model / CPU name / resolution | – | ✅ shown correctly |
| YouTube (web app) | – | ✅ YouTube TV interface (leanback) |

## Quick start: QEMU

```sh
./fetch.sh          # downloads image + emulator kernel into dl/, img/, kernel/
cd run              # create overlays + swap disk once:
qemu-img create -f qcow2 -F raw -b ../img/emulator-rootfs.img  rootfs.qcow2
qemu-img create -f qcow2 -F raw -b ../img/emulator-sysdata.img sysdata.qcow2
truncate -s 1G swap.img && mkswap -L emulator-swap swap.img
./boot.sh           # GTK window with virgl
```

Required for QEMU (all in `run/boot.sh`):

- `ibt=off` on the kernel command line. The stock kernel hits a CET/IBT `BUG` in
  `exc_control_protection` with `-cpu host` on CPUs that support IBT.
- A swap disk labeled `emulator-swap`, otherwise systemd waits 90 s for it.
- **Don't pass `root=`**. The built-in initramfs finds `emulator-rootfs`,
  `emulator-sysdata` (→ `/opt`) and `emulator-user` by label. With `root=` it skips `/opt`.
- `virtio-gpu-gl-pci` + `-display gtk,gl=on`, and `-vga none` (otherwise the GTK
  window shows the empty VGA head). Without virgl every DALi app segfaults in
  Mesa's software path (see bug 4).

## Real hardware

```sh
sudo ./flash-hdd.sh /dev/sdX   # GPT: ESP (systemd-boot) + rootfs 32G + sysdata 16G + swap 8G
```

`flash-hdd.sh` refuses to run unless the target is the specific disk model it
was written for. **Edit the safety check before using it on your disk.** It calls
`apply-fixes.sh`, which patches the unmounted rootfs with `debugfs` (no root
mount needed, works with a user ACL on the block device):

```sh
sudo setfacl -m u:$USER:rw /dev/sdX /dev/sdX[1-4]
./apply-fixes.sh /dev/sdX2
```

The custom kernel goes to the ESP with mtools:

```sh
./build-kernel.sh
mcopy -o -i /dev/sdX1 kernel/custom/bzImage ::/tizen/bzImage-custom
```

Boot command line: `console=tty0 ibt=off rw`.

## What was broken, and why

Each of these is an emulator-only assumption in the image. Root causes come from
journals, crash dumps (`/opt/usr/share/crash/dump/*.zip` contain backtraces) and
the source RPMs in `repos/emulator/source` (debuginfo in `repos/emulator/debug`).

### 1. Boot hangs 5 minutes at "Platform Extension Migration"
`platform-extension-run-with-timeout.sh` creates its lock file with `mktemp` in
`/tmp`. On real hardware `tmp.mount` lands a moment later and hides the file, so
the timer can't be cancelled, and a stray `sleep 300` keeps the log pipe (and
the unit) alive.
**Fix:** drop-in `After=tmp.mount` for `platform-extension-migration.service`.

### 2. storaged destroys the rootfs (exec "Permission denied", then init panic)
storaged's block module treats any `/dev/sd*` partition as an SD card, mounts it
and "fixes" permissions recursively: mode 0660, Smack label `*`, group
`priv_externalstorage`, applied **to the running rootfs**. In QEMU the disks are
`vd*` and are ignored.
**Fix:** udev rule setting `TIZEN_STORAGE_INTERNAL=1` (the module checks for the
value `1`) on our partitions.

### 3. Enlightenment aborts with "double free" (black screen)
`hal-backend-tdm-drm` 2.2.5 builds one output per DRM connector and never resets
`crtc_id` between connectors. i915 on Kaby Lake has 5 connectors but 3 CRTCs, so
the extra outputs get a nonexistent pipe without a primary plane, init fails,
and the error path frees `mode_res`/`plane_res` twice.
**Fix:** `hwfix/tdm-hwfix.c`, an `LD_PRELOAD` shim for the display manager that
wraps `drmModeGetResources` to report only connected connectors.

### 4. Every DALi app segfaults (`drisw_init_screen`)
Tizen's x86 Mesa is built with only `i915` (Gen2/3), `softpipe` and `virgl`.
There is no driver for any modern Intel GPU, so EGL falls back to software, and
that path crashes in Tizen's EGL platform code.
**Fix:** rebuild Tizen's Mesa 24.3.4 (with all Tizen patches) adding
`iris,crocus` (see "Building Mesa" below).

### 5. No Wi-Fi
- The kernel has no Wi-Fi drivers → custom kernel with `iwlwifi`/`iwlmvm` and
  firmware built in (`CONFIG_EXTRA_FIRMWARE`).
- HAL `model-config.xml` sets `tizen.org/feature/network.wifi=false`.
- HAL `model_name` is `Emulator`. HAL string keys override the platform layer,
  and net-config checks for exactly that string and switches to a fake-Wi-Fi
  emulation mode.
- net-config loads drivers through the Wi-Fi HAL, and the image has no backend.
  `hwfix/halwifi/hal-backend-wifi.c` is a minimal backend (driver and firmware are
  already in the kernel, so start/stop just return success).

### Battery low warning on every boot
The battery HAL backend (`hal-backend-device-emulator`) reads the emulator's
virtual battery (`/sys/class/power_supply/battery`, `/sys/devices/platform/jack`),
which doesn't exist on real hardware, so deviced got no capacity (`-19`) and
warned "battery low". `hwfix/halbattery/hal-backend-battery.c` replaces
`/hal/lib64/libhal-backend-device-battery.so`: it reports the first
power_supply of type `Battery` (BAT0) and the `Mains` supply (AC), updated by
udev power_supply events plus a 30 s poll. Built in the sysroot with
`hal-api-device-devel`: `gcc -shared -fPIC $(pkg-config --cflags --libs glib-2.0 libudev)`.

### 6. No sound / Settings → Volume hangs
Three separate problems:
- `pipewire` fails to start because the emulator audio HAL
  (`libhal-backend-audio.so`) calls `pow()` without linking libm. This also hangs
  the Volume page. **Fix:** `Environment=LD_PRELOAD=libm.so.6` drop-in.
- The kernel only has the generic HDA codec parser. HP's CX8200 needs
  `snd_hda_codec_conexant` (its fixup switches the speaker amp), so the custom
  kernel enables Conexant/Realtek/HDMI codecs. Master also boots at 0 %; a stored
  `asound.state` fixes that (udev runs `alsactl restore`).
- In `/hal/etc/multimedia/audio.conf` the speaker sink runs in IRQ/fd mode and
  relies on ALSA auto-start, which never triggers on this HAL (the PCM stays in
  PREPARED with half a buffer queued). **Fix:** `api.tizen.timer = 10` and
  `api.tizen.buffering-msec = 40`, so the sink calls `audio_hal_start` itself.

Test with `altonegen` (OpenAL → pipewire). `pw-play` is not a good test here.

### 7. CPU shows as "Emulator", resolution 1280×720
Same HAL `model-config.xml`: `platform.processor`, `model_name`, `manufacturer`,
`screen.width/height`. Updated in the XML and in `/hal/etc/system_info_db`
(`system_info_init_db ... -o /hal/etc/system_info_db`).

### 8. No mouse cursor
- `/usr/share/icons/default` contains no cursors at all. Enlightenment's own
  cursor manager (`use_cursor_shape` in `e.json`) loads an Xcursor theme from
  there, so one is installed (Adwaita).
- Enlightenment's system cursor (`e_pointer_update_cursor_surface`) had two bugs
  that only show on real GPUs (`hwfix/e20-cursor-map.patch`):
  - it copied the pixels through `tbm_surface_get_info()`, which only gives a
    transient mapping; on GBM/iris buffers the writes are lost (invisible cursor).
    Fixed with `tbm_surface_map(..., WRITE)`/`tbm_surface_unmap()`;
  - `tbm_surface_create()` lets GBM pick a tiled layout, but the scene renderer
    samples it as linear (garbled cursor). Fixed by allocating with
    `tbm_surface_internal_alloc()` and a CPU-write usage, which the GBM backend
    turns into `GBM_BO_USE_LINEAR`.
- Build: install the spec's BuildRequires into the sysroot (`build/mkroot-e20.sh`),
  copy the patched source to `build/sysroot/e20-src` and run `build/build-e20.sh`
  via `podman run --rootfs build/sysroot`; strip the result to `hwdbg/enlightenment`.

Note: restarting `display-manager` makes Tizen reboot the whole system.

## Mainline kernel

Besides the Tizen emulator kernel (6.18) there is a mainline build: Linux 7.3.5
with **Arch Linux's config** (every common driver as a module) plus
`kernel/mainline-tizen.fragment`:

- `CONFIG_SECURITY_SMACK` in the LSM list (Tizen's MAC),
- Tizen's `drivers/tizen/logger.c` (`/dev/log_*` for dlog), copied from the emulator kernel,
- the emulator kernel's built-in busybox initramfs (finds rootfs/sysdata by label),
- storage needed for the rootfs built in (NVMe, AHCI, SCSI disk, ext4, xhci, usb-storage).

```sh
./build-mainline.sh /some/big/disk        # ~25 GB, ~10 min on 24 threads
tools/install-mainline.sh /some/big/disk/linux-7.3.5   # modules + linux-firmware + ESP entry, over sdb
```

Modules and firmware are installed on the running system and **must carry the
Smack label `_`**. Files unpacked from an `sdb shell` get `User::Shell`, and then
`modprobe` (running as `_`) can't read them and no drivers load. The script
relabels with `chsmack -r -a _`. Arch's default hostname is overridden with
`systemd.hostname=localhost`.

Bluetooth: `btusb`/`btintel` load with the mainline kernel. On the Tizen side:
- `network.bluetooth=true` in the HAL model config (it is `false` there, like Wi-Fi);
- a Bluetooth HAL backend (`hwfix/halbt`). `start()` just returns success:
  bt-core starts/stops `bluez-start.service` itself and runs unprivileged;
- `bluetooth-frwk.service` + `org.projectx.bt.service` (D-Bus activation of
  `bt-service`). They come from the `bluetooth-frwk-profile_common` subpackage,
  which the emulator image doesn't include, so Settings could not switch BT on;
- the settings UI (part of the Flutter homescreen) appends every DeviceFound
  event, and bt-service sends one per BlueZ property change (RSSI), so a phone
  showed up hundreds of times. `hwfix/btdedup` wraps
  `bt_adapter_set_device_discovery_state_changed_cb` and reports each address
  once per scan (again only when its name first becomes known). It is loaded
  through `/etc/ld.so.preload` because launchpad starts the homescreen.

## Guest apps: Firefox from an Arch userspace (work in progress)

`guest/` runs desktop Linux apps on Tizen's compositor: an Arch rootfs in
`/opt/arch` (`guest/mkarch.sh`, built with `pacman --root` in a container),
started by `guest/arch-run.sh` via `chroot` + `setpriv` as user `owner`
(groups audio/video/display) on Tizen's Wayland socket.

Findings so far:
- Firefox's built-in Wayland proxy fails against Enlightenment: `MOZ_DISABLE_WAYLAND_PROXY=1`.
- Enlightenment passes the keymap as a `System::Run` memfd; Smack only lets
  `User*` labels receive it (`smack_file_receive`), so the launcher switches
  to the `User` label before exec.
- Firefox runs in kiosk mode and plays YouTube (keyboard works).
- Firefox renders on the GPU (Mesa iris in the guest, WebRender). That needed
  three compositor fixes, all built in the Tizen sysroot:
  - **libds `zwp_linux_dmabuf_v1` v4** (`hwfix/libds-guest-clients.patch`, built with
    `build/build-libds.sh`): libds only had v3, so guest Mesa got no main
    device and fell back to llvmpipe. v4 adds default/surface feedback with a
    format table and `main_device` = `/dev/dri/renderD128`. The protocol XML is
    vendored (the sysroot has wayland-protocols 1.18). The format table is an
    `shm_open` file like the keymap: a memfd carries the compositor's Smack
    label `System`, which `User` clients may not receive.
  - **libds renderer imports dmabuf buffers**: the GLES renderer could only
    texture tbm and shm buffers, so `linux-dmabuf` buffers drew nothing (black
    window, cursor trails). It now creates the EGLImage with
    `EGL_EXT_image_dma_buf_import`.
  - **Pointer input** (`hwfix/e20-guest-clients.patch`): `wl_seat` is
    advertised as v7 but `wl_pointer.frame` was never sent, and GTK (seat v5+)
    waits for it. Also, an empty input region (Firefox's render subsurface) was
    never forwarded to the input thread, because the empty region equalled the
    initial one and subsurfaces are never "first mapped": the subsurface took
    pointer focus and GTK dropped every click.
  - **xdg-shell v6 popups** (libds): `create_positioner` was a TODO, so the
    first popup (menus, YouTube TV) got an "invalid object" error and
    Firefox lost its connection. A popup was also put on its own popup list,
    so destroying it sent `popup_done` to itself in a loop until Firefox
    crashed. Popup geometry now comes from the positioner.
  - **No auto-iconify for plain Wayland clients** (E20): E20 iconifies
    covered windows and uniconifies them once visible again, but an iconified
    window never counts as visible; clients without `tizen_policy` are never
    told, so a covered Firefox stayed hidden for good.
- Firefox audio: `pipewire-pulse` from the guest, connected to Tizen's
  PipeWire (`PIPEWIRE_REMOTE=/run/pipewire/pipewire-0`).
- `toolkit.startup.max_resumed_crashes = -1` in `guest/user.js`: killing
  Firefox from sdb otherwise brings up the Troubleshoot Mode dialog.
- Don't debug with `WAYLAND_DEBUG=1`: it slows Firefox enough that its window
  does not map. `winfo -protocol_trace <file>` on the compositor side works.
- `guest/user.js` disables AV1 (no HW decoder on Kaby Lake).
- `sdb push` occasionally corrupts large files although it reports success:
  push in chunks and compare checksums.

## Kiosk apps: home screen icons for guest Firefox

`apps/yttv` (YouTube TV) and `apps/jellyfin` are tiny Tizen web apps. They
ask `guest/kiosk-helper.py` (root service, `guest/kiosk-helper.service`,
`127.0.0.1:8765`, fixed app list only) to start Firefox for them:

- one Firefox profile per app (`~/.config/kiosk/<app>`, own cookies/logins,
  own user agent: the Cobalt UA for youtube.com/tv), same Firefox install;
- one kiosk app at a time, kept in memory: Home puts it behind the home
  screen, tapping its icon again brings it back; another app closes it
  (SIGTERM, Firefox saves logins) first;
- no `--kiosk` (a fullscreen window covers Tizen's navigation bar): a
  maximized window with the browser UI hidden by `userChrome.css`;
- the launcher app stays open underneath Firefox (if it exits, Tizen raises
  the home screen over Firefox). Raising Firefox means lowering the Tizen
  windows above it: `winfo -basic_op_gen <win> activate` is only a request
  that Tizen apps act on. `winfo -topvwins` prints only the low 32 bits of a
  window id correctly; the high bits come from E20's heap address;
- app switches run strictly in sequence (lower old launcher, close old
  Firefox, end old launcher, raise new launcher, start new Firefox) and at
  most every 5 s: closing windows makes E20/Tizen raise whatever is next,
  and two live launchers once triggered each other in a loop.

Signing: `tizen package -t wgt -s tizenx86 -- apps/<app>`; Tizen package ids
are exactly 10 alphanumeric characters. Install as `owner` from a file the
installer can read (Smack label `*`): `su - owner -c "pkgcmd -i -t wgt -p <file>"`.

`tools/screenrec start|stop|sheet` records the screen at 15 fps (ffmpeg from
the guest, `kmsgrab` + VA-API). kmsgrab only sees the primary plane, so the
script turns hardware composition off while recording (`winfo -hwc 0`).

## Building Mesa with iris

Tizen's build dependencies are installed from Tizen's own RPM repos into a
sysroot using Fedora's `dnf --installroot` in podman, then Mesa is built inside
that sysroot with `podman run --rootfs`:

```sh
cd build
podman run --rm -v $PWD/mkroot.sh:/mkroot.sh:ro -v $PWD/sysroot:/sysroot:Z \
    registry.fedoraproject.org/fedora:43 /mkroot.sh
```

Mesa 24.3 needs `intel_clc` for iris's internal shaders. That needs LLVM, clang,
libclc and SPIRV-LLVM-Translator, which Tizen doesn't ship. `build/clc/` builds
it from upstream 24.3.4 in a Fedora 41 container (LLVM 19, libclc embedded) and
bundles it with its libraries and loader into the sysroot at `/opt/clc`, with
clang's OpenCL headers at `/opt/clc/lib/clang/19/include`. Then
`build/build-mesa.sh` runs meson with Tizen's spec flags plus
`-Dgallium-drivers=i915,softpipe,virgl,iris,crocus -Dintel-clc=system`.
The resulting libs replace the stock ones under `/hal/lib64`.

## Remote access

The image runs `sdbd` (TCP 26101). The `sdb` client comes from the SDK package
repo (`sdb_*_ubuntu-64.zip`), no full SDK install needed:

```sh
sdb connect <ip>:26101
sdb -s <ip>:26101 root on
sdb -s <ip>:26101 shell
```

Without IPv4 a link-local IPv6 relay works:
`socat TCP4-LISTEN:26111,bind=127.0.0.1,fork 'TCP6:[fe80::…%iface]:26101'`
(sdb then lists it as `emulator-26111`).

## Pitfalls

- `debugfs` ignores the ext4 journal. After a hard power-off the next mount
  replays the journal over anything written with `debugfs` in between. Always
  `e2fsck -fy` first (`apply-fixes.sh` does).
- In one `debugfs` session, `rm` followed by `write` can cross-link blocks.
  Remove, run `e2fsck`, then write.
- `CONFIG_EXTRA_FIRMWARE` is needed because the drivers are built in and probe
  before the rootfs is mounted.

## Status

See [STATUS.md](STATUS.md) for the current state and next steps.

## Repo layout

| Path | What |
|---|---|
| `fetch.sh` | download image + kernel |
| `run/boot.sh` | QEMU launcher; `run/hwtest.sh` boots a real disk via AHCI in snapshot mode |
| `flash-hdd.sh`, `apply-fixes.sh` | write disk, apply all fixes |
| `hwdbg/` | files installed by `apply-fixes.sh` (drop-ins, udev rule, configs) |
| `hwfix/` | sources: DRM connector shim, Wi-Fi HAL backend |
| `build-kernel.sh`, `kernel/tizen-pc.config` | PC kernel |
| `build/` | Tizen sysroot + Mesa/intel_clc build scripts |

Not in git (downloaded or built): images, SDK, kernel/Mesa sources and binaries,
firmware, sysroot, logs.

## Credits / licenses

Tizen is © Samsung and contributors; images, packages and SDK tools are
downloaded from download.tizen.org under their respective licenses. Mesa (MIT),
Linux (GPL-2.0), linux-firmware (various, redistributable), Adwaita cursors
(CC-BY-SA). The scripts and small sources in this repo are written for this
project.

## Apps: YouTube web app

`apps/youtube` is a minimal Tizen web app that opens youtube.com in Tizen's
web runtime (Chromium 130). Notes:

- Tizen only installs signed packages. Hand-rolled signing with the SDK's bundled
  test CAs fails on current images: the old public distributor certificate
  expired in 2022. Use Tizen Studio's CLI, which creates a proper author
  certificate and ships a current distributor certificate:
  ```sh
  ./web-cli_Tizen_Studio_6.1_ubuntu-64.bin --accept-license ~/tizen-studio
  tizen certificate -a myauthor -p <pw> -n "<name>" -f myauthor
  tizen security-profiles add -n myprofile -a ~/tizen-studio-data/keystore/author/myauthor.p12 -p <pw>
  tizen cli-config "profiles.path=$HOME/tizen-studio-data/profile/profiles.xml"
  tizen package -t wgt -s myprofile -- apps/youtube
  sdb push apps/youtube/YouTube.wgt /tmp/ && sdb shell pkgcmd -i -t wgt -p /tmp/YouTube.wgt
  ```
- The default CSP for web apps blocks inline `<script>`/`<style>`; keep them in files.
- The app's CSP also applies to remote pages; `config.xml` sets a permissive
  `tizen:content-security-policy`, otherwise YouTube's inline scripts are blocked.
- `youtube.com/tv` only serves TV devices. The `chromium-arguments` metadata
  does not change the UA, so `hwfix/wrt/runtime.js` patches the Electron-based
  web runtime (`/usr/share/wrt/app/src/runtime.js`): on navigation to a URL listed
  in `/etc/wrt-ua-overrides.json` it reloads with that user agent via
  `loadURL(url, {userAgent})`. The shipped config maps `youtube.com/tv` to a
  Cobalt UA, which gets the TV interface (controlled with arrow keys/Enter).
- Official Samsung TV apps can't be installed: they come from Samsung's store,
  are signed with Samsung's certificates and tied to Samsung TV firmware.
