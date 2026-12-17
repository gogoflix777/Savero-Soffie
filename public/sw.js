// Savero & Soffie — High Performance Service Worker
// Enables instant repeat loads (0ms from Cache), full offline resilience,
// and real native Mobile / Web Push notifications even in background/closed state.

const CACHE_NAME = 'savero-soffie-v4';
const IMMUTABLE_ASSETS_CACHE = 'savero-soffie-assets-v4';
const PRECACHE_ASSETS = [
  '/',
  '/manifest.json',
  '/logo/logo%20couple%203d.webp'
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(PRECACHE_ASSETS))
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys.map((key) => {
          if (key !== CACHE_NAME && key !== IMMUTABLE_ASSETS_CACHE) return caches.delete(key);
        })
      )
    )
  );
  self.clients.claim();
});

// ==========================================================================
// NATIVE WEB PUSH & BACKGROUND NOTIFICATIONS
// ==========================================================================

// Handle push notification events delivered by browser push service / server
self.addEventListener('push', (event) => {
  let data = {
    title: 'Savero & Soffie ♥',
    body: 'Ada kabar cinta baru untukmu!',
    icon: '/logo/logo%20couple%203d.png',
    badge: '/logo/logo%20couple%203d.png',
    tag: 'savero-soffie-push',
    url: '/'
  };

  if (event.data) {
    try {
      const payload = event.data.json();
      data = { ...data, ...payload };
    } catch {
      const text = event.data.text();
      if (text) data.body = text;
    }
  }

  const options = {
    body: data.body,
    icon: data.icon || '/logo/logo%20couple%203d.png',
    badge: data.badge || '/logo/logo%20couple%203d.png',
    tag: data.tag || `ss-push-${Date.now()}`,
    renotify: true,
    vibrate: [200, 100, 200, 100, 300],
    data: {
      url: data.url || '/'
    }
  };

  event.waitUntil(self.registration.showNotification(data.title, options));
});

// Handle notification click: focus existing tab or open new window
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const targetUrl = (event.notification.data && event.notification.data.url) || '/';

  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((windowClients) => {
      for (const client of windowClients) {
        if (client.url.includes(self.location.origin) && 'focus' in client) {
          return client.focus();
        }
      }
      if (clients.openWindow) {
        return clients.openWindow(targetUrl);
      }
    })
  );
});

// Listen for messages from client tabs (e.g. background notification triggers)
self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SHOW_NOTIFICATION') {
    const { title, options } = event.data;
    if (title && options) {
      self.registration.showNotification(title, options);
    }
  }
});

// ==========================================================================
// ASSET FETCHING & CACHING
// ==========================================================================

self.addEventListener('fetch', (event) => {
  const { request } = event;
  const url = new URL(request.url);

  // Skip non-GET and cross-origin external API requests (Supabase, Google APIs)
  if (request.method !== 'GET') return;
  if (url.origin.includes('supabase.co') || url.pathname.startsWith('/api/')) return;

  // Navigation requests: Network First, falling back to cached shell
  if (request.mode === 'navigate') {
    event.respondWith(
      fetch(request)
        .then((response) => {
          if (response.status === 200) {
            const clone = response.clone();
            caches.open(CACHE_NAME).then((cache) => cache.put(request, clone));
          }
          return response;
        })
        .catch(() => caches.match('/').then((cached) => cached || caches.match(request)))
    );
    return;
  }

  // Hashed Vite assets (/assets/*): Cache-First (immutable filenames)
  if (url.origin === self.location.origin && url.pathname.startsWith('/assets/')) {
    event.respondWith(
      caches.open(IMMUTABLE_ASSETS_CACHE).then((cache) =>
        cache.match(request).then((cached) => {
          if (cached) return cached;
          return fetch(request).then((networkResponse) => {
            if (networkResponse && networkResponse.status === 200) {
              cache.put(request, networkResponse.clone());
            }
            return networkResponse;
          });
        })
      )
    );
    return;
  }

  // Same-origin images & Google Fonts: Stale-While-Revalidate (skip untamed cross-origin map tiles)
  const isStatic =
    (url.origin === self.location.origin && /\.(webp|png|jpg|svg|woff2|woff|ttf)$/i.test(url.pathname)) ||
    url.hostname.includes('fonts.gstatic.com') ||
    url.hostname.includes('fonts.googleapis.com');

  if (isStatic) {
    event.respondWith(
      caches.match(request).then((cached) => {
        const fetchPromise = fetch(request)
          .then((networkResponse) => {
            if (networkResponse && networkResponse.status === 200) {
              const clone = networkResponse.clone();
              caches.open(CACHE_NAME).then((cache) => cache.put(request, clone));
            }
            return networkResponse;
          })
          .catch(() => cached);

        return cached || fetchPromise;
      })
    );
  }
});
