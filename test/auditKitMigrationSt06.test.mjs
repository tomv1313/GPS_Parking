import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { artDateTimeToEpochMs, evalFeriaWindow } from '../src/core/parkingRules.ts';
import { sanitizePreferences } from '../src/core/preferences.ts';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '..');

test('ST-06 [PARK-01]: evalFeriaWindow catches sub-10-min fair start overlap accurately', () => {
  // 2026-07-04 is Saturday (dow = 6). Fair runs 08:00..14:00 ART.
  const startMs = artDateTimeToEpochMs('2026-07-04', '07:58');
  const res = evalFeriaWindow(6, 8 * 60, 14 * 60, startMs, 5 / 60); // 07:58 -> 08:03
  assert.equal(res.nowActive, false);
  assert.equal(res.crossesIntoActive, true);
  assert.equal(res.firstOnMs, artDateTimeToEpochMs('2026-07-04', '08:00'));

  // Active inside fair at 13:55 staying 15 min -> leaves fair at 14:00
  const insideMs = artDateTimeToEpochMs('2026-07-04', '13:55');
  const resInside = evalFeriaWindow(6, 8 * 60, 14 * 60, insideMs, 15 / 60);
  assert.equal(resInside.nowActive, true);
  assert.equal(resInside.firstOffMs, artDateTimeToEpochMs('2026-07-04', '14:00'));
});

test('ST-06 [PARK-02]: artDateTimeToEpochMs rejects malformed and rollover dates without NaN', () => {
  assert.equal(artDateTimeToEpochMs('invalid', 'bad'), 0);
  assert.equal(artDateTimeToEpochMs('2026-02-31', '10:00'), 0);
  assert.equal(artDateTimeToEpochMs('2026-07-04', '25:00'), 0);
  assert.equal(artDateTimeToEpochMs('2026-13-01', '10:00'), 0);
  assert.ok(artDateTimeToEpochMs('2026-07-04', '08:00') > 0);
});

test('ST-06: sanitizePreferences normalizes cross-app backExitBehavior aliases', () => {
  assert.equal(sanitizePreferences({ backExitBehavior: 'immediate' }).backExitBehavior, 'instant');
  assert.equal(sanitizePreferences({ backExitBehavior: 'double_tap' }).backExitBehavior, 'doubleTap');
  assert.equal(sanitizePreferences({ backExitBehavior: 'confirm_dialog' }).backExitBehavior, 'confirmDialog');
});

test('ST-06: GPS_Parking dead kit duplicates are removed and server/web import @baquia/kit', () => {
  assert.equal(fs.existsSync(path.join(rootDir, 'server/mobileAuthBridge.mjs')), false);
  assert.equal(fs.existsSync(path.join(rootDir, 'src/core/baquiaIcons.ts')), false);
  assert.equal(fs.existsSync(path.join(rootDir, 'src/core/baquiaSharedStrings.ts')), false);

  const serverSrc = fs.readFileSync(path.join(rootDir, 'server.js'), 'utf8');
  assert.match(serverSrc, /from\s+['"]@baquia\/kit\/server-kit['"]/);
  const routingSrc = fs.readFileSync(path.join(rootDir, 'src/core/routing.ts'), 'utf8');
  assert.match(routingSrc, /from\s+['"]@baquia\/kit\/web-kit\/routingCascade['"]/);
  const appSrc = fs.readFileSync(path.join(rootDir, 'src/App.tsx'), 'utf8');
  assert.match(appSrc, /from\s+['"]@baquia\/kit\/web-kit\/audioAlerts['"]/);
});
