// Tizen web apps disallow inline scripts (default CSP), so the redirect lives here.
// youtube.com/tv only serves recognised TV devices; the regular site works in Chromium.
location.replace("https://www.youtube.com/");
