import assert from 'node:assert/strict';
import test from 'node:test';
import { createMobileAuthBridge, MOBILE_LINK_CODE_TTL_MS } from '../server/mobileAuthBridge.mjs';

test('mobileAuthBridge issues single-use 6-char codes and sanitizes alias', () => {
  let now = 1_798_500_000_000;
  const bridge = createMobileAuthBridge({ nowFn: () => now });

  const issued = bridge.issueCode({
    uid: 'uid-abc',
    email: 'tomas@example.com',
    displayName: 'Tomás Vullo',
    idToken: 'fake-id-token-123',
    refreshToken: 'fake-refresh-456',
  });

  assert.match(issued.code, /^[A-Z0-9]{6}$/);
  assert.equal(issued.expiresAtMs, now + MOBILE_LINK_CODE_TTL_MS);

  const first = bridge.consumeCode(` ${issued.code.toLowerCase()} `);
  assert.equal(first.ok, true);
  assert.equal(first.session.uid, 'uid-abc');
  assert.equal(first.session.alias, 'Tomás');
  assert.equal(first.session.idToken, 'fake-id-token-123');
  assert.equal(first.session.refreshToken, 'fake-refresh-456');

  // Single-use: second consume fails
  const second = bridge.consumeCode(issued.code);
  assert.equal(second.ok, false);
  assert.equal(second.reason, 'INVALID_OR_EXPIRED');
});

test('mobileAuthBridge rejects expired codes, bad formats, and email-like aliases', () => {
  let now = 1_798_500_000_000;
  const bridge = createMobileAuthBridge({ nowFn: () => now, ttlMs: 1000 });

  assert.deepEqual(bridge.consumeCode('123'), { ok: false, reason: 'BAD_FORMAT' });

  const issued1 = bridge.issueCode({
    uid: 'u1',
    displayName: 'correo@ejemplo.com',
    idToken: 'tok1',
  });
  const res1 = bridge.consumeCode(issued1.code);
  assert.equal(res1.ok, true);
  assert.equal(res1.session.alias, 'Conductor');

  const issued2 = bridge.issueCode({ uid: 'u2', idToken: 'tok2' });
  now += 1500;
  assert.deepEqual(bridge.consumeCode(issued2.code), {
    ok: false,
    reason: 'INVALID_OR_EXPIRED',
  });
});

test('mobileAuthBridge enforces sliding rate limits', () => {
  let now = 1_798_500_000_000;
  const bridge = createMobileAuthBridge({ nowFn: () => now });

  assert.equal(bridge.checkRateLimit('ip:1', 2, 60_000).ok, true);
  assert.equal(bridge.checkRateLimit('ip:1', 2, 60_000).ok, true);
  const blocked = bridge.checkRateLimit('ip:1', 2, 60_000);
  assert.equal(blocked.ok, false);
  assert.ok(blocked.retryAfterSec >= 1);

  now += 61_000;
  assert.equal(bridge.checkRateLimit('ip:1', 2, 60_000).ok, true);
});
