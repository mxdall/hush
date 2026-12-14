/* Hush service worker: shows a notification when a push arrives */
self.addEventListener('install', function (e) { self.skipWaiting(); });
self.addEventListener('activate', function (e) { e.waitUntil(self.clients.claim()); });

self.addEventListener('push', function (event) {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (e) {
    data = { body: event.data ? event.data.text() : '' };
  }
  const title = data.title || 'Hush';
  const body = data.body || 'New message';
  event.waitUntil(self.registration.showNotification(title, {
    body: body,
    icon: 'https://qgdicbumwnqahjxunlma.supabase.co/storage/v1/object/public/media/a1344dd3-fc27-459c-badc-247d966e0d5c/icons/icon-192-v2.png',
    badge: 'https://qgdicbumwnqahjxunlma.supabase.co/storage/v1/object/public/media/a1344dd3-fc27-459c-badc-247d966e0d5c/icons/icon-192-v2.png',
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
