const SHELL_CACHE = 'baquia-estacionar-v3';
const ASSETS_CACHE = 'baquia-estacionar-assets-v1';
const BASEMAP_CACHE = 'baquia-openfreemap-v1';
const PRESERVED_CACHES = new Set([SHELL_CACHE, ASSETS_CACHE, BASEMAP_CACHE, 'baquia-pmtiles-v1']);
const STATIC_ASSETS = ['/', '/manifest.webmanifest', '/icon.svg'];
const MAX_BASEMAP_ENTRIES = 180;
const MAX_ASSETS_ENTRIES = 80;

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(SHELL_CACHE).then((cache) => cache.addAll(STATIC_ASSETS)).catch(() => {}),
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => !PRESERVED_CACHES.has(k)).map((k) => caches.delete(k))),
    ),
  );
  self.clients.claim();
});

async function trimCache(cache, maxEntries) {
  try {
    const keys = await cache.keys();
    if (keys.length > maxEntries) {
      const excess = keys.length - maxEntries;
      await Promise.all(keys.slice(0, excess).map((k) => cache.delete(k)));
    }
  } catch {
    // ignore
  }
}

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET' || request.headers.has('range')) return;
  const url = new URL(request.url);

  // Bounded cache for OpenFreeMap basemap styles, fonts, and vector tiles
  if (url.hostname === 'tiles.openfreemap.org') {
    const isStyle = url.pathname.startsWith('/styles/');
    event.respondWith(
      caches.open(BASEMAP_CACHE).then(async (cache) => {
        const cached = await cache.match(request);
        if (cached && !isStyle) return cached;
        const netPromise = fetch(request)
          .then((res) => {
            if (res.ok && res.status === 200) {
              const write = cache
                .put(request, res.clone())
                .then(() => trimCache(cache, MAX_BASEMAP_ENTRIES))
                .catch(() => {});
              event.waitUntil(write);
            }
            return res;
          })
          .catch(() => cached || new Response('', { status: 504 }));
        if (cached) {
          event.waitUntil(netPromise);
          return cached;
        }
        return netPromise;
      }),
    );
    return;
  }

  // Never intercept .pmtiles (handled by CachedPmtilesSource), API calls, or external Auth/Firestore/Nominatim calls
  if (
    url.pathname.endsWith('.pmtiles') ||
    url.pathname.startsWith('/api/') ||
    url.origin !== self.location.origin
  ) {
    return;
  }

  // Content-hashed Vite bundles (/assets/*): persistent cache-first with bounded eviction & offline fallback
  if (url.pathname.startsWith('/assets/')) {
    event.respondWith(
      caches.open(ASSETS_CACHE).then(async (cache) => {
        const cached = await cache.match(request);
        if (cached) return cached;
        try {
          const res = await fetch(request);
          if (res.ok && res.status === 200) {
            event.waitUntil(
              cache
                .put(request, res.clone())
                .then(() => trimCache(cache, MAX_ASSETS_ENTRIES))
                .catch(() => {}),
            );
          }
          return res;
        } catch {
          return new Response('', { status: 504 });
        }
      }),
    );
    return;
  }

  // Static metadata & icons: stale-while-revalidate for fast startup in poor signal
  if (
    url.pathname.startsWith('/data/') ||
    url.pathname === '/icon.svg' ||
    url.pathname === '/manifest.webmanifest'
  ) {
    event.respondWith(
      caches.open(SHELL_CACHE).then(async (cache) => {
        const cached = await cache.match(request);
        const net = fetch(request)
          .then((res) => {
            if (res.ok && res.status === 200) {
              event.waitUntil(cache.put(request, res.clone()).catch(() => {}));
            }
            return res;
          })
          .catch(() => cached || new Response('', { status: 504 }));
        if (cached) {
          event.waitUntil(net);
          return cached;
        }
        return net;
      }),
    );
    return;
  }

  // Navigation / index.html: network-first with offline cache fallback (strictly for navigate requests).
  // Normalize cache key to '/' so query parameters (?mobileLogin=1&state=...) never bloat SHELL_CACHE.
  if (request.mode === 'navigate') {
    event.respondWith(
      fetch(request)
        .then((res) => {
          if (res.ok && res.status === 200) {
            const clone = res.clone();
            event.waitUntil(
              caches.open(SHELL_CACHE).then((c) => c.put('/', clone)).catch(() => {}),
            );
          }
          return res;
        })
        .catch(() => caches.match('/')),
    );
  }
});
