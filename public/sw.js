const SHELL_CACHE = 'baquia-estacionar-v3';
const ASSETS_CACHE = 'baquia-estacionar-assets-v1';
const BASEMAP_CACHE = 'baquia-openfreemap-v1';
const PRESERVED_CACHES = new Set([SHELL_CACHE, ASSETS_CACHE, BASEMAP_CACHE, 'baquia-pmtiles-v1']);
const STATIC_ASSETS = ['/', '/manifest.webmanifest', '/icon.svg'];
const MAX_BASEMAP_ENTRIES = 180;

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

async function trimBasemapCache(cache) {
  try {
    const keys = await cache.keys();
    if (keys.length > MAX_BASEMAP_ENTRIES) {
      const excess = keys.length - MAX_BASEMAP_ENTRIES;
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
              cache
                .put(request, res.clone())
                .then(() => trimBasemapCache(cache))
                .catch(() => {});
            }
            return res;
          })
          .catch(() => cached || new Response('', { status: 504 }));
        return cached || netPromise;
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

  // Content-hashed Vite bundles (/assets/*): persistent cache-first across app deploys
  if (url.pathname.startsWith('/assets/')) {
    event.respondWith(
      caches.open(ASSETS_CACHE).then(async (cache) => {
        const cached = await cache.match(request);
        if (cached) return cached;
        const res = await fetch(request);
        if (res.ok && res.status === 200) {
          cache.put(request, res.clone()).catch(() => {});
        }
        return res;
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
              cache.put(request, res.clone()).catch(() => {});
            }
            return res;
          })
          .catch(() => cached || new Response('', { status: 504 }));
        return cached || net;
      }),
    );
    return;
  }

  // Navigation / index.html: network-first with offline cache fallback (strictly for navigate requests)
  if (request.mode === 'navigate') {
    event.respondWith(
      fetch(request)
        .then((res) => {
          if (res.ok && res.status === 200) {
            const clone = res.clone();
            caches.open(SHELL_CACHE).then((c) => c.put(request, clone)).catch(() => {});
          }
          return res;
        })
        .catch(() => caches.match(request).then((c) => c || caches.match('/'))),
    );
  }
});
