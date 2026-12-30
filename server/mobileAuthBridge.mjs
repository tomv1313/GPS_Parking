import crypto from 'node:crypto';

export const MOBILE_LINK_CODE_TTL_MS = 5 * 60 * 1000;
const LINK_CODE_CHARSET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const MAX_PENDING_CODES = 200;

/**
 * In-memory single-use 6-character OAuth link-code store for the Android
 * browser 1-tap + deep-link (`baquiaparking://auth?code=...`) login flow.
 */
export function createMobileAuthBridge({
  ttlMs = MOBILE_LINK_CODE_TTL_MS,
  maxCodes = MAX_PENDING_CODES,
  nowFn = () => Date.now(),
} = {}) {
  const codes = new Map();
  const rateBuckets = new Map();

  function checkRateLimit(bucketKey, maxHits, windowMs) {
    const now = nowFn();
    let entry = rateBuckets.get(bucketKey);
    if (!entry || now >= entry.resetAtMs) {
      entry = { count: 0, resetAtMs: now + windowMs };
      rateBuckets.set(bucketKey, entry);
      if (rateBuckets.size > 1500) {
        for (const [k, v] of rateBuckets.entries()) {
          if (now >= v.resetAtMs) rateBuckets.delete(k);
        }
      }
    }
    entry.count += 1;
    if (entry.count > maxHits) {
      return {
        ok: false,
        retryAfterSec: Math.max(1, Math.ceil((entry.resetAtMs - now) / 1000)),
      };
    }
    return { ok: true, retryAfterSec: 0 };
  }

  function purgeExpired(now) {
    for (const [k, v] of codes.entries()) {
      if (v.expiresAtMs <= now) codes.delete(k);
    }
  }

  function generateCode() {
    const bytes = crypto.randomBytes(6);
    let out = '';
    for (let i = 0; i < 6; i += 1) {
      out += LINK_CODE_CHARSET[bytes[i] % LINK_CODE_CHARSET.length];
    }
    return out;
  }

  function issueCode({
    uid,
    email = '',
    displayName = '',
    idToken,
    refreshToken = '',
  }) {
    const cleanUid = String(uid || '').trim();
    const cleanToken = String(idToken || '').trim();
    if (!cleanUid || !cleanToken) {
      throw new Error('INVALID_AUTH_SESSION');
    }
    const now = nowFn();
    purgeExpired(now);
    while (codes.size >= maxCodes) {
      const oldest = codes.keys().next().value;
      if (oldest === undefined) break;
      codes.delete(oldest);
    }

    let code = generateCode();
    for (let attempt = 0; attempt < 5 && codes.has(code); attempt += 1) {
      code = generateCode();
    }

    const expiresAtMs = now + ttlMs;
    const cleanRefresh = String(refreshToken || '').trim().slice(0, 2048);
    const rawFirstName = String(displayName || '').trim().split(/\s+/)[0] || '';
    const alias =
      rawFirstName && !rawFirstName.includes('@')
        ? rawFirstName.slice(0, 40)
        : 'Conductor';

    codes.set(code, {
      uid: cleanUid,
      email: String(email || '').trim().slice(0, 160),
      displayName: String(displayName || '').trim().slice(0, 120),
      alias,
      idToken: cleanToken,
      refreshToken: cleanRefresh,
      tokenExpiresAtMs: now + 50 * 60 * 1000,
      expiresAtMs,
    });

    return { code, expiresAtMs };
  }

  function consumeCode(rawCode) {
    const clean = String(rawCode || '')
      .toUpperCase()
      .replace(/[^A-Z0-9]/g, '')
      .trim();
    if (clean.length !== 6) {
      return { ok: false, reason: 'BAD_FORMAT' };
    }
    const entry = codes.get(clean);
    codes.delete(clean); // Single-use regardless of expiration
    if (!entry || entry.expiresAtMs <= nowFn()) {
      return { ok: false, reason: 'INVALID_OR_EXPIRED' };
    }
    return {
      ok: true,
      session: {
        uid: entry.uid,
        email: entry.email,
        displayName: entry.displayName,
        alias: entry.alias,
        idToken: entry.idToken,
        refreshToken: entry.refreshToken || undefined,
        expiresAtMs: entry.tokenExpiresAtMs,
      },
    };
  }

  return {
    checkRateLimit,
    issueCode,
    consumeCode,
    size: () => codes.size,
  };
}
