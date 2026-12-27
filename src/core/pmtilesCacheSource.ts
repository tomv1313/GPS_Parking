import { EtagMismatch, type RangeResponse, type Source } from 'pmtiles';

export const PMTILES_CACHE_NAME = 'baquia-pmtiles-v1';
const META_ETAG_KEY = 'baquia_pmtiles_etag_v1';
const META_BUILD_KEY = 'baquia_pmtiles_build_v1';
const HEADER_REVALIDATE_MS = 6 * 60 * 60_000; // Re-check archive ETag at most once every 6 hours
const META_CHECKED_KEY = 'baquia_pmtiles_checked_v1';
const MAX_CACHED_SLICES = 220;

const CURRENT_PMTILES_BUILD =
  typeof __PMTILES_BUILD_HASH__ === 'string' && __PMTILES_BUILD_HASH__
    ? __PMTILES_BUILD_HASH__
    : '';

function normalizeStrongEtag(raw: string | null): string | undefined {
  if (!raw || raw.startsWith('W/')) return undefined;
  return raw;
}

/**
 * CacheStorage-backed PMTiles byte-range Source.
 *
 * Solves two major free-tier Cloud Run & offline issues:
 *   1. `pmtiles`'s built-in `FetchSource` forces `cache: "no-store"` on Windows Chrome/Edge/Brave,
 *      causing every pan/reload to re-download byte ranges from Cloud Run.
 *   2. Service Workers cannot natively store HTTP 206 Partial Content responses via `cache.put`.
 *
 * By storing each verified `(offset, length)` slice as an HTTP 200 synthetic entry inside
 * `baquia-pmtiles-v1` (keyed by URL + ETag + byte range) and purging on archive hash/ETag change,
 * returning visits & offline sessions consume 0 bytes of Cloud Run egress and never hit HTTP 416.
 */
export class CachedPmtilesSource implements Source {
  private readonly url: string;
  private activeEtag: string | undefined;
  private inflight = new Map<string, Promise<RangeResponse>>();
  private cacheCheckedCount = 0;

  constructor(url: string) {
    this.url = url;
    try {
      const prevBuild = window.localStorage.getItem(META_BUILD_KEY) || '';
      if (CURRENT_PMTILES_BUILD && prevBuild !== CURRENT_PMTILES_BUILD) {
        window.localStorage.setItem(META_BUILD_KEY, CURRENT_PMTILES_BUILD);
        window.localStorage.removeItem(META_ETAG_KEY);
        window.localStorage.removeItem(META_CHECKED_KEY);
        this.activeEtag = undefined;
        void this.purgeAllSlices();
      } else {
        const saved = window.localStorage.getItem(META_ETAG_KEY);
        if (saved) this.activeEtag = saved;
      }
    } catch {
      // ignore
    }
  }

  getKey(): string {
    return this.url;
  }

  private sliceKey(offset: number, length: number, etag?: string): string {
    const tag = etag || this.activeEtag || 'v0';
    return `${this.url}?pm_etag=${encodeURIComponent(tag)}&o=${offset}&l=${length}`;
  }

  private async openCache(): Promise<globalThis.Cache | null> {
    if (typeof caches === 'undefined') return null;
    try {
      return await caches.open(PMTILES_CACHE_NAME);
    } catch {
      return null;
    }
  }

  private async purgeAllSlices(): Promise<void> {
    const cache = await this.openCache();
    if (!cache) return;
    try {
      const keys = await cache.keys();
      await Promise.all(
        keys.filter((req) => req.url.startsWith(this.url)).map((req) => cache.delete(req)),
      );
    } catch {
      // ignore
    }
  }

  private async purgeStaleSlices(newEtag: string): Promise<void> {
    this.activeEtag = newEtag;
    try {
      window.localStorage.setItem(META_ETAG_KEY, newEtag);
      window.localStorage.setItem(META_CHECKED_KEY, String(Date.now()));
    } catch {
      // ignore
    }
    const cache = await this.openCache();
    if (!cache) return;
    try {
      const keys = await cache.keys();
      const needle = `pm_etag=${encodeURIComponent(newEtag)}&`;
      await Promise.all(
        keys
          .filter((req) => req.url.startsWith(this.url) && !req.url.includes(needle))
          .map((req) => cache.delete(req)),
      );
    } catch {
      // ignore
    }
  }

  private shouldRevalidateHeader(): boolean {
    if (!this.activeEtag) return true;
    try {
      const last = Number(window.localStorage.getItem(META_CHECKED_KEY) || 0);
      return !Number.isFinite(last) || Date.now() - last > HEADER_REVALIDATE_MS;
    } catch {
      return false;
    }
  }

  private async trimCacheIfNeeded(cache: globalThis.Cache): Promise<void> {
    this.cacheCheckedCount += 1;
    if (this.cacheCheckedCount % 25 !== 0) return;
    try {
      const keys = await cache.keys();
      if (keys.length > MAX_CACHED_SLICES) {
        const excess = keys.length - MAX_CACHED_SLICES;
        await Promise.all(keys.slice(0, excess).map((k) => cache.delete(k)));
      }
    } catch {
      // ignore
    }
  }

  async getBytes(
    offset: number,
    length: number,
    _passedSignal?: AbortSignal,
    etag?: string,
  ): Promise<RangeResponse> {
    const lookupEtag = etag || this.activeEtag;
    const isHeaderRead = offset === 0 && length <= 16384;
    const mustRevalidate = isHeaderRead && this.shouldRevalidateHeader();

    const cache = await this.openCache();
    const cacheUrl = this.sliceKey(offset, length, lookupEtag);

    if (cache && !mustRevalidate) {
      try {
        const hit = await cache.match(cacheUrl);
        if (hit) {
          const data = await hit.arrayBuffer();
          return {
            data,
            etag: hit.headers.get('x-pmtiles-etag') || lookupEtag,
            cacheControl: hit.headers.get('cache-control') || undefined,
          };
        }
      } catch {
        // fall through to network
      }
    }

    const dedupKey = `${offset}:${length}:${lookupEtag || ''}`;
    const existingPromise = this.inflight.get(dedupKey);
    if (existingPromise) {
      return existingPromise;
    }

    let work!: Promise<RangeResponse>;
    work = (async (): Promise<RangeResponse> => {
      try {
        // Do not pass a single caller's AbortSignal into a shared deduplicated slice fetch:
        // rapid pinch-zoom aborts intermediate tile requests and would otherwise reject other
        // callers sharing the same directory/slice promise.
        const res = await fetch(this.url, {
          headers: {
            Range: `bytes=${offset}-${offset + length - 1}`,
          },
        });

        if (res.status === 416) {
          this.activeEtag = undefined;
          try {
            window.localStorage.removeItem(META_ETAG_KEY);
            window.localStorage.removeItem(META_CHECKED_KEY);
          } catch {
            // ignore
          }
          await this.purgeAllSlices();
          throw new EtagMismatch('PMTiles range 416');
        }
        if (!res.ok) {
          throw new Error(`PMTiles HTTP ${res.status}`);
        }

        const respEtag = normalizeStrongEtag(res.headers.get('etag'));
        if (etag && respEtag && respEtag !== etag) {
          await this.purgeStaleSlices(respEtag);
          throw new EtagMismatch(`ETag changed: ${etag} -> ${respEtag}`);
        }

        if (respEtag && respEtag !== this.activeEtag) {
          await this.purgeStaleSlices(respEtag);
        } else if (isHeaderRead) {
          try {
            window.localStorage.setItem(META_CHECKED_KEY, String(Date.now()));
          } catch {
            // ignore
          }
        }

        const buf = await res.arrayBuffer();
        const finalEtag = respEtag || this.activeEtag;

        if (cache && buf.byteLength > 0) {
          const storeUrl = this.sliceKey(offset, length, finalEtag);
          const headers = new Headers({
            'Content-Type': 'application/octet-stream',
            'Cache-Control': res.headers.get('cache-control') || 'public, max-age=604800',
          });
          if (finalEtag) headers.set('x-pmtiles-etag', finalEtag);
          cache
            .put(storeUrl, new Response(buf.slice(0), { status: 200, headers }))
            .then(() => this.trimCacheIfNeeded(cache))
            .catch(() => {});
        }

        return {
          data: buf,
          etag: finalEtag,
          cacheControl: res.headers.get('cache-control') || undefined,
          expires: res.headers.get('expires') || undefined,
        };
      } catch (err) {
        // Offline resilience: if header revalidation failed due to offline network, serve cached header
        if (cache && mustRevalidate) {
          const fallbackHit = await cache.match(cacheUrl);
          if (fallbackHit) {
            const data = await fallbackHit.arrayBuffer();
            return {
              data,
              etag: fallbackHit.headers.get('x-pmtiles-etag') || lookupEtag,
            };
          }
        }
        throw err;
      } finally {
        if (this.inflight.get(dedupKey) === work) {
          this.inflight.delete(dedupKey);
        }
      }
    })();

    this.inflight.set(dedupKey, work);
    return work;
  }
}
