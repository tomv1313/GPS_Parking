/**
 * Official Buenos Aires (America/Argentina/Buenos_Aires, UTC-3) clock anchored to a monotonic timer.
 *
 * Sync priority:
 *   1. /api/time JSON + HTTP Date header (online, sub-second accuracy)
 *   2. GPS fix timestamp (offline fallback when Geolocation delivers a fresh fix)
 *   3. Device clock projected to America/Argentina/Buenos_Aires (last resort, flagged as unsynced)
 */

export type ClockSource = 'server' | 'gps' | 'device';

export interface ClockStatus {
  source: ClockSource;
  syncedAtPerfMs: number;
  syncedEpochMs: number;
  skewMs: number; // officialNowMs - device Date.now() at sync time
  hasSignificantSkew: boolean; // |skewMs| > 90s
}

const SKEW_THRESHOLD_MS = 90_000;

let currentStatus: ClockStatus = {
  source: 'device',
  syncedAtPerfMs: typeof performance !== 'undefined' ? performance.now() : 0,
  syncedEpochMs: Date.now(),
  skewMs: 0,
  hasSignificantSkew: false,
};

function perfNow(): number {
  return typeof performance !== 'undefined' ? performance.now() : Date.now();
}

export function getOfficialNowMs(): number {
  const elapsed = Math.max(0, perfNow() - currentStatus.syncedAtPerfMs);
  return Math.round(currentStatus.syncedEpochMs + elapsed);
}

export function getClockStatus(): ClockStatus {
  return { ...currentStatus };
}

export function applyExternalSync(epochMs: number, source: ClockSource): ClockStatus {
  if (!Number.isFinite(epochMs) || epochMs < 1_700_000_000_000) {
    return getClockStatus();
  }
  const skewMs = epochMs - Date.now();
  currentStatus = {
    source,
    syncedAtPerfMs: perfNow(),
    syncedEpochMs: epochMs,
    skewMs,
    hasSignificantSkew: Math.abs(skewMs) > SKEW_THRESHOLD_MS,
  };
  return getClockStatus();
}

export async function syncOfficialClock(): Promise<ClockStatus> {
  const tReq = perfNow();
  try {
    const res = await fetch('/api/time', { cache: 'no-store' });
    const rttHalf = (perfNow() - tReq) / 2;
    if (res.ok) {
      const data = (await res.json()) as { serverTimeMs?: number };
      if (typeof data.serverTimeMs === 'number' && Number.isFinite(data.serverTimeMs)) {
        return applyExternalSync(Math.round(data.serverTimeMs + rttHalf), 'server');
      }
      const dateHdr = res.headers.get('date');
      if (dateHdr) {
        const parsed = Date.parse(dateHdr);
        if (Number.isFinite(parsed)) {
          return applyExternalSync(Math.round(parsed + rttHalf), 'server');
        }
      }
    }
  } catch {
    // Offline: keep existing server/GPS sync if we already had one, otherwise fall back cleanly
  }
  return getClockStatus();
}

export async function syncOfficialClockIfStale(minIntervalMs = 5 * 60_000): Promise<ClockStatus> {
  if (
    currentStatus.source === 'server' &&
    perfNow() - currentStatus.syncedAtPerfMs < minIntervalMs
  ) {
    return getClockStatus();
  }
  return syncOfficialClock();
}

export function syncFromGpsTimestamp(gpsEpochMs: number): ClockStatus {
  // Only adopt GPS timestamp if we haven't synced with server yet
  if (currentStatus.source === 'server') {
    return getClockStatus();
  }
  return applyExternalSync(gpsEpochMs, 'gps');
}
