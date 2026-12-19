/* Hush service worker: notifications, plus the offline app shell.
   The shell is precached under a versioned cache so a launch with no network
   opens the app instead of the browser's error page. Bump VERSION with each
   release: install fills the new cache, activate deletes the old ones. */
const VERSION = 'v93cd2f0c';
const CACHE = 'hush-' + VERSION;

const SHELL = [
  '/hush/',
  '/hush/index.html',
  '/hush/manifest.webmanifest',
  '/hush/icon-192.png',
  '/hush/icon-512.png',
  '/hush/apple-touch-icon-180.png',
  '/hush/vendor/supabase.js'
];

function withTimeout(promise, ms) {
  return new Promise(function (resolve, reject) {
    const t = setTimeout(function () { reject(new Error('timeout')); }, ms);
    promise.then(function (v) { clearTimeout(t); resolve(v); }, function (e) { clearTimeout(t); reject(e); });
  });
}

self.addEventListener('install', function (e) {
  e.waitUntil((async function () {
    const cache = await caches.open(CACHE);
    /* one at a time: a single miss must not sink the whole install */
    await Promise.all(SHELL.map(async function (url) {
      try { await cache.add(new Request(url, { cache: 'reload' })); } catch (err) {}
    }));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', function (e) {
  e.waitUntil((async function () {
    const keys = await caches.keys();
    await Promise.all(keys.filter(function (k) {
      return k.indexOf('hush-') === 0 && k !== CACHE;
    }).map(function (k) { return caches.delete(k); }));
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', function (e) {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (url.pathname.indexOf('/hush/') !== 0) return;

  if (req.mode === 'navigate') {
    const isShell = url.pathname === '/hush/' || url.pathname === '/hush/index.html';
    /* the owner panel is not the app shell: it is always fetched, never served
       from a stored copy, so a fix cannot be hidden behind a cached page */
    if (url.pathname === '/hush/owner.html') {
      e.respondWith(fetch(req).catch(function () { return caches.match(req); }));
      return;
    }
    e.respondWith((async function () {
      const cache = await caches.open(CACHE);
      try {
        const fresh = await withTimeout(fetch(req), 4000);
        /* a 404 or a 5xx is not the app: fall through to what we stored */
        if (fresh && fresh.ok) {
          /* only the app itself is the shell. Any other page, the owner panel
             included, keeps its own cache entry: storing it as index.html used
             to replace the app with whatever page was opened last. */
          cache.put(isShell ? '/hush/index.html' : url.origin + url.pathname, fresh.clone());
          return fresh;
        }
      } catch (err) {}
      const stored = await cache.match(isShell ? '/hush/index.html' : url.origin + url.pathname);
      const page = stored || (isShell ? ((await cache.match('/hush/index.html')) || (await cache.match('/hush/'))) : null);
      return page || Response.error();
    })());
    return;
  }

  e.respondWith((async function () {
    const cache = await caches.open(CACHE);
    /* the page asks for style.css?v=93: key on the path so a version bump in
       the HTML still finds what install stored */
    const key = url.origin + url.pathname;

    /* The code itself goes to the network first. Cache-first is what makes the
       app open with no signal, but it also meant a deploy could pair a fresh
       index.html with yesterday's app.js: new buttons on screen, no handlers
       behind them. Fall back to the stored copy the moment the network fails,
       so offline still works. */
    const netFirst = [
      '/hush/app.js', '/hush/style.css',
      '/hush/owner.js', '/hush/owner.css'
    ].indexOf(url.pathname) >= 0;
    if (netFirst) {
      try {
        const fresh = await withTimeout(fetch(req), 3000);
        if (fresh && fresh.ok) {
          cache.put(key, fresh.clone());
          return fresh;
        }
      } catch (err) {}
      const stored = await cache.match(key);
      if (stored) return stored;
      return Response.error();
    }

    const hit = await cache.match(key);
    if (hit) {
      /* serve what we have, refresh it quietly */
      fetch(req).then(function (res) { if (res && res.ok) cache.put(key, res.clone()); }).catch(function () {});
      return hit;
    }
    try {
      const res = await fetch(req);
      if (res && res.ok) cache.put(key, res.clone());
      return res;
    } catch (err) {
      return Response.error();
    }
  })());
});

self.addEventListener('push', function (event) {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (e) {
    data = { body: event.data ? event.data.text() : '' };
  }
  const title = data.title || 'Hush';
  const body = data.body || 'New message';
  event.waitUntil(self.registration.showNotification(title, {
    body: body,
    icon: 'https://mxdall.github.io/hush/icon-192.png',
    badge: 'https://mxdall.github.io/hush/icon-192.png',
    tag: data.tag || 'hush-message',
    renotify: true,
    data: { url: data.url || '/hush/' }
  }));
});

self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  const url = (event.notification.data && event.notification.data.url) || '/hush/';
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (list) {
    for (let i = 0; i < list.length; i++) {
      const c = list[i];
      if (c.url.indexOf('/hush/') > -1 && 'focus' in c) return c.focus();
    }
    if (self.clients.openWindow) return self.clients.openWindow(url);
  }));
});
