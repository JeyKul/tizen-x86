// Tizen web apps disallow inline scripts (default CSP), so the redirect lives here.
// The TV user agent for youtube.com/tv comes from /etc/wrt-ua-overrides.json (runtime patch).
location.replace("https://www.youtube.com/tv");
