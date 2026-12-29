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
const GPS_RESYNC_MIN_INTERVAL_MS = 5 * 60_000;
const GPS_SKEW_CHANGE_THRESHOLD_MS = 15_000;
const SLEEP_DRIFT_TOLERANCE_MS = 2_000;

let anchorWallMs = Date.now();

let currentStatus: Readonly<ClockStatus> = Object.freeze({
  source: 'device',
  syncedAtPerfMs: typeof performance !== 'undefined' ? performance.now() : 0,
  syncedEpochMs: anchorWallMs,
  skewMs: 0,
  hasSignificantSkew: false,
});

function perfNow(): number {
  return typeof performance !== 'undefined' ? performance.now() : Date.now();
}

export function getOfficialNowMs(): number {
  const nowWall = Date.now();
  if (currentStatus.source === 'device') {
    return nowWall;
  }
  const nowPerf = perfNow();
  const perfElapsed = Math.max(0, nowPerf - currentStatus.syncedAtPerfMs);
  const wallElapsed = Math.max(0, nowWall - anchorWallMs);
  // performance.now() pauses during OS sleep / mobile tab suspension.
  // When wall time advances past monotonic time, recover using wallElapsed
  // (preserving measured server/GPS skewMs) and re-anchor cleanly.
  if (wallElapsed > perfElapsed + SLEEP_DRIFT_TOLERANCE_MS) {
    const recoveredEpoch = Math.round(currentStatus.syncedEpochMs + wallElapsed);
    anchorWallMs = nowWall;
    currentStatus = Object.freeze({
      ...currentStatus,
      syncedAtPerfMs: nowPerf,
      syncedEpochMs: recoveredEpoch,
    });
    return recoveredEpoch;
  }
  return Math.round(currentStatus.syncedEpochMs + perfElapsed);
}

export function getClockStatus(): ClockStatus {
  return currentStatus;
}

export function applyExternalSync(epochMs: number, source: ClockSource): ClockStatus {
  if (!Number.isFinite(epochMs) || epochMs < 1_700_000_000_000) {
    return currentStatus;
  }
  const nowPerf = perfNow();
  const nowWall = Date.now();
  const skewMs = epochMs - nowWall;
  const hasSignificantSkew = Math.abs(skewMs) > SKEW_THRESHOLD_MS;

  anchorWallMs = nowWall;

  // Keep internal anchor fresh, and preserve object identity if user-visible fields
  // didn't meaningfully change so React setState bails out without re-rendering.
  const sameVisible =
    currentStatus.source === source &&
    currentStatus.hasSignificantSkew === hasSignificantSkew &&
    Math.abs(currentStatus.skewMs - skewMs) < 5_000;

  if (sameVisible) {
    // Update monotonic anchor internally without forcing a React re-render
    currentStatus = Object.freeze({
      ...currentStatus,
      syncedAtPerfMs: nowPerf,
      syncedEpochMs: epochMs,
    });
    return currentStatus;
  }

  currentStatus = Object.freeze({
    source,
    syncedAtPerfMs: nowPerf,
    syncedEpochMs: epochMs,
    skewMs,
    hasSignificantSkew,
  });
  return currentStatus;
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
  return currentStatus;
}

export async function syncOfficialClockIfStale(minIntervalMs = 30 * 60_000): Promise<ClockStatus> {
  if (
    currentStatus.source === 'server' &&
    perfNow() - currentStatus.syncedAtPerfMs < minIntervalMs
  ) {
    return currentStatus;
  }
  return syncOfficialClock();
}

export function syncFromGpsTimestamp(gpsEpochMs: number): ClockStatus {
  // Only adopt GPS timestamp if we haven't synced with server yet
  if (currentStatus.source === 'server') {
    return currentStatus;
  }
  if (!Number.isFinite(gpsEpochMs) || gpsEpochMs < 1_700_000_000_000) {
    return currentStatus;
  }
  if (
    currentStatus.source === 'gps' &&
    perfNow() - currentStatus.syncedAtPerfMs < GPS_RESYNC_MIN_INTERVAL_MS &&
    Math.abs(gpsEpochMs - Date.now() - currentStatus.skewMs) < GPS_SKEW_CHANGE_THRESHOLD_MS
  ) {
    return currentStatus;
  }
  return applyExternalSync(gpsEpochMs, 'gps');
}
