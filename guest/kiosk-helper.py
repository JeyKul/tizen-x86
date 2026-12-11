#!/usr/bin/env python3
# Root helper that starts guest Firefox kiosk apps for the Tizen launcher apps.
#
# A launcher web app requests http://127.0.0.1:8765/launch/<app>. Only the
# apps listed in APPS can be started, nothing else is accepted. Each app gets
# its own Firefox profile (own cookies/logins, own user agent). The helper
# makes sure pipewire-pulse runs in the guest (Firefox audio) and closes the
# kiosk when the home screen comes back to the front (home button).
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
}

lock = threading.Lock()
current = {"proc": None, "app": None, "shown": False}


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
        f.write("#navigator-toolbox, #sidebar-box, #sidebar-main { visibility: collapse !important; }\n"
                "#navigator-toolbox { display: none !important; }\n"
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
    # the home screen over Firefox); end it together with the kiosk
    appid = APPS.get(name, {}).get("launcher")
    if appid:
        subprocess.run(["su", "-", "owner", "-c", "app_launcher -k " + appid],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def stop_current():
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
    if name:
        kill_launcher(name)


def launch(name):
    app = APPS[name]
    with lock:
        stop_current()
        subprocess.run(["pkill", "-x", "firefox"])  # also one started by hand
        ensure_pulse()
        profile = prepare_profile(name, app)
        current["proc"] = guest("/usr/bin/firefox", "--no-remote",
                                "--profile", profile, app["url"],
                                stdout=subprocess.DEVNULL,
                                stderr=open("/tmp/kiosk-%s.log" % name, "w"))
        current["app"] = name
    log("launched %s" % name)
    threading.Thread(target=watch_home, args=(current["proc"],), daemon=True).start()


ROW = re.compile(r"^\s*\d+\s+0x[0-9a-f]+\s+\d+\s+(\d+)\s")


def homescreen_visibility():
    """E20's visibility of the home screen window: 0 = fully visible."""
    pid = subprocess.run(["pgrep", "-f", "org.tizen.homescreen/bin/runner"],
                         capture_output=True, text=True).stdout.split()
    if not pid:
        return None
    out = subprocess.run(["winfo", "-topvwins"], capture_output=True, text=True).stdout
    for line in out.splitlines():
        m = ROW.match(line)
        if not m or m.group(1) != pid[0]:
            continue
        tok = line.split()
        # ... Dep Opaq Vsbt Icon Vis Map(V/N) HWC_ST ...
        for i, t in enumerate(tok):
            if i > 8 and t in ("V", "N"):
                return int(tok[i - 3])
    return None


def watch_home(proc):
    covered = False
    while proc.poll() is None:
        time.sleep(1)
        vis = homescreen_visibility()
        if vis is None:
            continue
        if vis != 0:
            covered = True  # the kiosk is in front of the home screen
            current["shown"] = True
        elif covered:
            log("home screen in front: closing kiosk")
            with lock:
                if current["proc"] is proc:
                    stop_current()
            return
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
            running = current["proc"] is not None and current["proc"].poll() is None
            return self.reply(200, "shown\n" if running and current["shown"] else
                              "starting\n" if running else "idle\n")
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
