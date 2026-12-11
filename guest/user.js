// Firefox prefs for the Tizen guest (Intel HD 620 / Kaby Lake)
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("media.hardware-video-decoding.force-enabled", true);
user_pref("widget.dmabuf.force-enabled", true);
user_pref("gfx.webrender.all", true);
// Kaby Lake has no AV1 decoder: make YouTube serve VP9/H.264, which it can decode in hardware
user_pref("media.av1.enabled", false);
// Widevine (EME): let Firefox download the CDM without asking
user_pref("media.eme.enabled", true);
user_pref("media.gmp-widevinecdm.visible", true);
user_pref("media.gmp-widevinecdm.enabled", true);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.aboutwelcome.enabled", false);
// sdb restarts kill Firefox; never ask for Troubleshoot Mode on the next start
user_pref("toolkit.startup.max_resumed_crashes", -1);
