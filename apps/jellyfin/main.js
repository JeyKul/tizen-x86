// Asks the local kiosk helper (guest/kiosk-helper.py, runs as root) to start
// this app (<body data-app>) in the guest Firefox. The app stays open
// underneath Firefox: if it exited, Tizen would raise the home screen over
// Firefox. When it comes back to the front (icon tapped again after Home),
// the helper raises the running Firefox instead of starting a new one. The
// helper ends this app when Firefox quits or another kiosk app starts.
var HELPER = "http://127.0.0.1:8765";
var APP = document.body.dataset.app;
var msg = document.getElementById("msg");

function quit() {
    try { tizen.application.getCurrentApplication().exit(); } catch (e) { window.close(); }
}

function poll(tries) {
    fetch(HELPER + "/status").then(function (r) { return r.text(); }).then(function (s) {
        if (s.trim() === "shown") return;
        if (tries > 0) return setTimeout(function () { poll(tries - 1); }, 500);
        msg.textContent = "Firefox did not start.";
    }).catch(function () { msg.textContent = "Kiosk helper not reachable."; });
}

function launch() {
    fetch(HELPER + "/launch/" + APP).then(function () { poll(60); })
        .catch(function () { msg.textContent = "Kiosk helper not reachable."; });
}

launch();

document.addEventListener("visibilitychange", function () {
    if (document.visibilityState === "visible") launch();
});

document.addEventListener("tizenhwkey", function (e) {
    if (e.keyName === "back") quit();
});
