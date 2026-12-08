# Status / handover (2026-12-08)

Live notes for picking the work up again. The README explains the fixes; this
file is about where things stand and what comes next.

## Machine state (HP ProBook 450 G4, HDD on SATA)

- Boots **mainline 7.3.5-tizen** by default (`loader.conf`: `tizen-mainline.conf`).
  Fallback entries: `tizen-custom.conf` (6.18 emulator kernel + wifi/eth/codec),
  `tizen.conf` (stock), `tizen-debug.conf`.
- Reachable over Wi-Fi: `sdb connect 192.168.0.144:26101`, `tools/tsdb root on`.
  Fallback: LAN direct to the PC (NM shared on `enp0s20f0u1u4c2`), IPv6
  link-local `fe80::3e52:82ff:fe32:a9d6` + socat relay (see README).
  sdbd needs ~1 min after boot before it accepts connections.
- Rootfs was modified live (not only via `apply-fixes.sh`): `/etc/ld.so.preload`,
  Bluetooth units, Arch guest in `/opt/arch`, `/opt/arch-run.sh`,
  `/usr/share/wrt/app/src/runtime.js` patch, mainline modules + linux-firmware.

## Working

QEMU boot; real HW boot; iris GPU (rebuilt Mesa); Wi-Fi; Ethernet; sound
(CX8200 + audio.conf timer/buffering); Bluetooth (+ scan dedup); mouse cursor
(patched Enlightenment); device name/CPU/1920x1080; YouTube TV web app
(`apps/youtube`, signed with Tizen Studio profile `tizenx86`, UA override via
runtime.js patch); mainline kernel with Arch's driver set.

## In progress: Firefox guest ("kiosk apps")

Goal: home-screen app icons (Netflix, YouTube, ...) that start Firefox from the
Arch guest in kiosk mode, with hardware video decode and Widevine, closable via
the on-screen back/home buttons.

Done:
- Arch rootfs (`guest/mkarch.sh`) at `/opt/arch` (1.4 GB): firefox, ffmpeg,
  intel-media-driver, mesa, pipewire, fonts.
- `guest/arch-run.sh`: chroot + `setpriv` as uid 5001 (groups 29,44,201),
  Smack label `User` (needed to receive the compositor's keymap memfd),
  `XDG_RUNTIME_DIR=/run/user/5001`, `MOZ_DISABLE_WAYLAND_PROXY=1`.
- Start detached: `setsid -f /opt/arch-run.sh /usr/bin/firefox --kiosk <url>`
  (plain `&`/`nohup` dies with the sdb session).
- `guest/user.js` in the profile (`/opt/arch/home/owner/.config/mozilla/firefox/*.default-release/`):
  VA-API forced, AV1 off, Widevine enabled.
- Firefox runs fullscreen, plays YouTube, keyboard works.

Open problems:
1. **No hardware decode.** VA-API works in the guest (`gfxtest vaapi`), but
   guest Mesa falls back to llvmpipe on Tizen's Wayland, so Firefox disables HW
   decoding ("Hw codec disabled by gfxVars"). Cause: libds implements
   `zwp_linux_dmabuf_v1` only up to **v3** (no `get_default_feedback`, no
   main device) and there is no `wl_drm`. Plan (option a, recommended):
   add v4 feedback (format table + main_device = renderD128 dev_t + one
   tranche) to libds, rebuild it in `build/sysroot` like Mesa/Enlightenment.
   Option b: patch guest Mesa to open `/dev/dri/renderD128` when no device is
   advertised.
2. **Pointer clicks don't reach Firefox** (cursor visible, keyboard OK).
   Firefox uses `zxdg_shell_v6`; check with `WAYLAND_DEBUG=1` whether
   `wl_pointer.enter/button` events arrive at all.
3. **No audio** from Firefox: run `pipewire-pulse` in the guest against
   Tizen's pipewire socket (`/run/pipewire/pipewire-0`), or ALSA.
4. **Launcher app (next request):** home-screen icon that starts the guest
   Firefox kiosk and closes it with the on-screen back/home buttons. Ideas:
   - a native Tizen app (tpk, built in the sysroot, signed with Tizen Studio)
     or a web app whose start page calls a small root helper service
     (systemd unit / D-Bus-activated) that runs `setsid -f /opt/arch-run.sh firefox --kiosk <url>`;
   - closing: the home/back bar sends hardware keys (XF86Back/XF86Home) via
     tizen_keyrouter; Firefox won't handle them. Either have the launcher app
     stay alive and kill Firefox when it gets back/home (app lifecycle
     pause/terminate), or grab the keys with tizen_keyrouter in a helper.
   - The guest window is not a Tizen app, so the task switcher and the
     home button may not know about it; check how E20 treats a foreign
     zxdg_shell_v6 client (policy/zone stacking) when the home screen is raised.
5. Widevine/Netflix test (CDM download happens on first DRM playback).

## Other open items

- Lag: compositor keeps the GPU ~40% busy at idle (continuous redraw).
- Previous mainline boot froze once (cause unknown; journal rotated).
- On-screen terminal.
- `apply-fixes.sh` needs locally built binaries (`hwdbg/*.so`, `enlightenment`,
  Mesa) that are not in git; add a script that builds them.

## Gotchas

- `pkill -f <name>` in an sdb shell matches the shell's own command line and
  kills it: use `pkill -x`.
- Files written from the sdb shell get Smack label `User::Shell`; relabel
  system files with `chsmack -a _` (modules/firmware/units), and
  `/usr/lib/systemd/system` refuses direct `sdb push` (go via `/tmp` + cp).
- `sdb push` can corrupt large files while reporting success: chunk + md5sum.
- Restarting `display-manager` reboots the whole system.
- `debugfs` on the HDD: run `e2fsck -fy` first (journal replay), never
  rm+write in one session.
- Home SSD is ~98% full: big builds go to `/mnt/builddrive`
  (`tizen-x86-kernel/`, `tizen-x86-arch/`).
