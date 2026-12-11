#!/usr/bin/env python3
# Root helper that starts guest Firefox kiosk apps for the Tizen launcher apps.
#
# A launcher web app requests http://127.0.0.1:8765/launch/<app>. Only the
# apps listed in APPS can be started, nothing else is accepted. Each app gets
# its own Firefox profile (own cookies/logins, own user agent). The helper
# makes sure pipewire-pulse runs in the guest (Firefox audio).
#
# One kiosk app runs at a time and stays in memory: Home only puts it behind
# the home screen, launching it again brings it back to the front. Launching
# a different app closes the running one first.
import http.server
import os
import re
import shutil
import signal
import subprocess
import threading
import time

ARCH = "/opt/arch"
RUN = "/opt/arch-run.sh"
PROFILES = "/home/owner/.config/kiosk"  # inside the guest
BASE_PREFS = "/opt/kiosk/user.js"
PORT = 8765

COBALT_UA = "Mozilla/5.0 (Linux; Android 12) Cobalt/22.2.3-gold (PS4)"
APPS = {
    "yttv": {"url": "https://www.youtube.com/tv", "ua": COBALT_UA,
             "launcher": "KioskYouTV.yttv"},
    # the trailing slash matters for Jellyfin behind a /jellyfin/ base URL
    "jellyfin": {"url": "https://jey.kulovac.de/jellyfin/",
                 "launcher": "KioskJelly.jellyfin"},
    # diagnostics, no launcher icon: curl 127.0.0.1:8765/launch/drminfo
    "drminfo": {"url": "https://tools.axinom.com/capabilities/drminfo"},
}

lock = threading.Lock()
current = {"proc": None, "app": None, "shown": False, "raised": 0.0,
           "started": -60.0}


def log(msg):
    print(msg, flush=True)


def guest(*args, **kw):
    return subprocess.Popen([RUN, *args], stdin=subprocess.DEVNULL,
                            start_new_session=True, **kw)


def pulse_running():
    sock = "/run/user/5001/pulse/native"
    if not os.path.exists(sock):
        return False
    return subprocess.run(["pgrep", "-x", "pipewire-pulse"],
                          stdout=subprocess.DEVNULL).returncode == 0


def ensure_pulse():
    if pulse_running():
        return
    shutil.rmtree("/run/user/5001/pulse", ignore_errors=True)
    guest("/usr/bin/env", "PIPEWIRE_REMOTE=/run/pipewire/pipewire-0",
          "/usr/bin/pipewire-pulse",
          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(50):
        if os.path.exists("/run/user/5001/pulse/native"):
            return
        time.sleep(0.1)
    log("pipewire-pulse did not come up")


def prepare_profile(name, app):
    d = ARCH + PROFILES + "/" + name
    os.makedirs(d, exist_ok=True)
    prefs = open(BASE_PREFS).read()
    if app.get("ua"):
        prefs += 'user_pref("general.useragent.override", "%s");\n' % app["ua"]
    # no --kiosk: a fullscreen window covers Tizen's navigation bar (it sits in
    # a lower layer). Instead a maximized normal window without browser UI.
    prefs += 'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);\n'
    with open(d + "/user.js", "w") as f:
        f.write(prefs)
    os.makedirs(d + "/chrome", exist_ok=True)
    with open(d + "/chrome/userChrome.css", "w") as f:
        f.write("#navigator-toolbox, #navigator-toolbox-background, #sidebar-box,"
                " #sidebar-main { display: none !important; }\n"
                ":root, #main-window, #browser { background: #000 !important; }\n"
                "#browser, #tabbrowser-tabbox, #tabbrowser-tabpanels { border: none !important; }\n"
                ":root { --chrome-content-separator-color: transparent !important;"
                " --toolbox-border-bottom-color: transparent !important; }\n")
    with open(d + "/xulstore.json", "w") as f:
        f.write('{"chrome://browser/content/browser.xhtml":{"main-window":'
                '{"sizemode":"maximized","width":"1920","height":"1080"}}}\n')
    # files created here get this service's Smack label, which Firefox
    # (label User) may not read: label them "*" like arch-run.sh does $HOME
    for p in (ARCH + PROFILES, d, d + "/user.js", d + "/chrome",
              d + "/chrome/userChrome.css", d + "/xulstore.json"):
        os.chown(p, 5001, 100)
        os.setxattr(p, "security.SMACK64", b"*")
    return PROFILES + "/" + name


def kill_launcher(name):
    # the launcher web app stays open under Firefox (if it exits, Tizen raises
    # the home screen over Firefox); end it together with its kiosk
    appid = APPS.get(name, {}).get("launcher")
    if appid:
        subprocess.run(["su", "-", "owner", "-c", "app_launcher -k " + appid],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def stop_current(kill_launcher_app=True):
    proc = current["proc"]
    name = current["app"]
    if proc and proc.poll() is None:
        # arch-run.sh execs down to firefox, so proc.pid is Firefox's main
        # process: SIGTERM makes it shut down cleanly and write cookies and
        # site storage (logins); give it time before forcing
        proc.send_signal(signal.SIGTERM)
        try:
            proc.wait(20)
        except subprocess.TimeoutExpired:
            subprocess.run(["pkill", "-9", "-x", "firefox"])
    current["proc"] = current["app"] = None
    current["shown"] = False
    if name and kill_launcher_app:
        kill_launcher(name)


def running(name=None):
    proc = current["proc"]
    return proc is not None and proc.poll() is None and name in (None, current["app"])


def launch(name):
    app = APPS[name]
    with lock:
        if running(name):
            raise_window(current["proc"].pid)
            log("resumed %s" % name)
            return
        # safety brake: never switch apps faster than every 5 s, so no bug
        # can make the screen flicker between apps
        if time.monotonic() - current["started"] < 5:
            log("ignored %s: last start was less than 5 s ago" % name)
            return
        current["started"] = time.monotonic()
        # switching apps, strictly one step after the other (the new
        # launcher's "Starting ..." screen is in front meanwhile):
        # 1. push the old launcher to the bottom, 2. close the old Firefox,
        # 3. end the old launcher, 4. put the new launcher back on top
        # (ending/closing windows makes E20 and Tizen raise whatever is
        # next), 5. start the new Firefox
        old = current["app"]
        if old:
            lower_launcher(old)
            stop_current(kill_launcher_app=False)
            time.sleep(0.3)
            kill_launcher(old)
            time.sleep(0.5)
            activate_launcher(name)
        subprocess.run(["pkill", "-x", "firefox"])  # also one started by hand
        ensure_pulse()
        profile = prepare_profile(name, app)
        current["proc"] = guest("/usr/bin/env", "MOZ_CRASHREPORTER_DISABLE=1",
                                "/usr/bin/firefox", "--no-remote",
                                "--profile", profile, app["url"],
                                stdout=subprocess.DEVNULL,
                                stderr=open("/tmp/kiosk-%s.log" % name, "w"))
        current["app"] = name
    log("launched %s" % name)
    threading.Thread(target=watch, args=(current["proc"],), daemon=True).start()


ROW = re.compile(r"^\s*\d+\s+(0x[0-9a-f]+)\s+\d+\s+(\d+)\s")


def e20_id_high():
    """winfo -topvwins prints only the low 32 bits of a window id correctly
    (the id is E20's client pointer); the high bits come from E20's heap."""
    pid = subprocess.run(["pgrep", "-x", "enlightenment"], capture_output=True,
                         text=True).stdout.split()
    if not pid:
        return 0
    with open("/proc/%s/maps" % pid[0]) as f:
        for line in f:
            if line.rstrip().endswith("[heap]"):
                return int(line.split("-")[0], 16) >> 32 << 32
    return 0


def windows():
    """(win_id, pid, line) for E20's top-level windows, topmost first."""
    out = subprocess.run(["winfo", "-topvwins"], capture_output=True, text=True).stdout
    high = e20_id_high()
    seen = set()
    for line in out.splitlines():
        m = ROW.match(line)
        if m and m.group(1) not in seen:
            seen.add(m.group(1))
            yield "0x%x" % (high | (int(m.group(1), 16) & 0xffffffff)), m.group(2), line


def winop(win, op):
    subprocess.run(["winfo", "-basic_op_gen", win, op],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def mapped(line):
    tok = line.split()
    return any(t == "V" and i > 8 and tok[i - 1] == "1" for i, t in enumerate(tok))


def raise_window(pid):
    """Bring the kiosk to the front: E20's "activate" is only a request the
    guest app ignores, so lower the Tizen windows above it instead (the
    launcher app and the home screen). Only once Firefox's window is mapped,
    otherwise the home screen shows through until it appears, and at most
    every 3 s, so repeated requests can't make the screen flicker."""
    wins = list(windows())
    fx = [w for w, wpid, line in wins
          if wpid == str(pid) and "Mozilla Firefox" in line and mapped(line)]
    if not fx:
        return False
    if time.monotonic() - current["raised"] < 3:
        return True
    current["raised"] = time.monotonic()
    above = set(pgrep("org.tizen.homescreen/bin/runner"))
    for app in APPS.values():
        above.update(pgrep(app["launcher"]))
    lower = []
    for win, wpid, line in wins:
        if win == fx[0]:
            break
        if wpid in above:
            lower.append(win)
    # bottom-most first: the launcher ("Starting ...") stays on top until
    # the end, so the home screen never shows in between
    for win in reversed(lower):
        winop(win, "lower")
    winop(fx[0], "activate")
    return True


def launcher_op(name, op):
    """lower/activate a launcher app's window (Tizen apps act on these)"""
    appid = APPS.get(name, {}).get("launcher")
    if not appid:
        return
    pids = set(pgrep(appid))
    for win, wpid, line in windows():
        if wpid in pids:
            winop(win, op)


def lower_launcher(name):
    launcher_op(name, "lower")


def activate_launcher(name):
    launcher_op(name, "activate")


def pgrep(pattern):
    return subprocess.run(["pgrep", "-f", pattern], capture_output=True,
                          text=True).stdout.split()


def homescreen_visibility():
    """E20's visibility of the home screen window: 0 = fully visible."""
    pid = pgrep("org.tizen.homescreen/bin/runner")
    if not pid:
        return None
    for win, wpid, line in windows():
        if wpid != pid[0]:
            continue
        tok = line.split()
        # ... Dep Opaq Vsbt Icon Vis Map(V/N) HWC_ST ...
        for i, t in enumerate(tok):
            if i > 8 and t in ("V", "N"):
                return int(tok[i - 3])
    return None


def watch(proc):
    # Firefox's window maps underneath the launcher app ("Starting ..."
    # screen): bring it to the front once it is mapped and has drawn
    for _ in range(120):
        if proc.poll() is not None:
            break
        if any(wpid == str(proc.pid) and "Mozilla Firefox" in line and mapped(line)
               for _, wpid, line in windows()):
            time.sleep(1)  # first frame
            raise_window(proc.pid)
            break
        time.sleep(0.5)
    while proc.poll() is None:
        time.sleep(1)
        if not current["shown"] and homescreen_visibility() not in (None, 0):
            current["shown"] = True  # the kiosk came in front of the home screen
    log("firefox exited (%s)" % proc.returncode)
    with lock:  # Firefox quit by itself
        if current["proc"] is proc:
            stop_current()


class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, code, body):
        self.send_response(code)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(body.encode())

    def do_GET(self):
        parts = self.path.strip("/").split("/")
        if len(parts) == 2 and parts[0] == "launch" and parts[1] in APPS:
            threading.Thread(target=launch, args=(parts[1],), daemon=True).start()
            return self.reply(200, "ok\n")
        if parts == ["status"]:
            return self.reply(200, "shown\n" if running() and current["shown"] else
                              "starting\n" if running() else "idle\n")
        if parts == ["close"]:
            with lock:
                stop_current()
            return self.reply(200, "ok\n")
        self.reply(404, "unknown\n")

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    log("kiosk helper on 127.0.0.1:%d" % PORT)
    srv.serve_forever()
