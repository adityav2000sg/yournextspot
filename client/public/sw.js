const CACHE = "yns-passport-v3";
self.addEventListener("install", event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    const shell = await fetch("/", { cache: "reload" });
    if (!shell.ok) throw new Error("App shell unavailable");
    const html = await shell.clone().text();
    const assets = [...html.matchAll(/(?:src|href)="(\/assets\/[^"]+)"/g)].map(m => m[1]);
    await cache.addAll([...assets, "/manifest.webmanifest", "/app-icon-192.png", "/app-icon-512.png"]);
    await cache.put("/", shell);
    await self.skipWaiting();
  })());
});
self.addEventListener("activate", event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k.startsWith("yns-") && k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener("fetch", event => {
  const { request } = event;
  const url = new URL(request.url);
  if (request.method !== "GET" || url.origin !== self.location.origin) return;
  if (request.mode === "navigate" && !/^\/(api|media|\.netlify)\//.test(url.pathname)) {
    event.respondWith(fetch(request).catch(() => caches.match("/").then(r => r || Response.error())));
  } else if (url.pathname.startsWith("/assets/")) {
    event.respondWith(caches.match(request).then(hit => hit || fetch(request).then(async res => {
      if (res.ok) await (await caches.open(CACHE)).put(request, res.clone());
      return res;
    })));
  }
});
