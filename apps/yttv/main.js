// Asks the local kiosk helper (guest/kiosk-helper.py, runs as root) to start
// YouTube TV in the guest Firefox. The app stays open underneath Firefox: if
// it exited, Tizen would raise the home screen over Firefox. The helper ends
// Firefox and this app when the home screen comes back or Firefox quits.
var HELPER = "http://127.0.0.1:8765";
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

fetch(HELPER + "/launch/yttv").then(function () { poll(60); })
    .catch(function () { msg.textContent = "Kiosk helper not reachable."; });

document.addEventListener("tizenhwkey", function (e) {
    if (e.keyName === "back") quit();
});
