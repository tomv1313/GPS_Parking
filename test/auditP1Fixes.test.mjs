import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, '..');

describe('GPS_Parking P1 Audit Remediation', () => {
  it('pins @baquia/kit and all 7 Dart packages to an immutable v1.4.x tag', () => {
    const pkg = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
    assert.match(pkg.dependencies['@baquia/kit'], /v1\.4\.\d+\.tar\.gz$/);
    const pubspec = fs.readFileSync(path.join(root, 'mobile/pubspec.yaml'), 'utf8');
    const refs = pubspec.match(/ref:\s+v1\.4\.\d+/g) || [];
    assert.equal(refs.length, 7);
  });

  it('normalizes navigation cache keys to root in public/sw.js', () => {
    const sw = fs.readFileSync(path.join(root, 'public/sw.js'), 'utf8');
    assert.match(sw, /c\.put\('\/',\s*clone\)/);
    assert.doesNotMatch(sw, /c\.put\(request,\s*clone\)/);
  });

  it('propagates Login CSRF state nonce across Firebase client, App.tsx bridge, and Android deep link', () => {
    const client = fs.readFileSync(path.join(root, 'src/firebase/client.ts'), 'utf8');
    assert.match(client, /export async function requestMobileLinkCode\(\s*state\?: string/);
    assert.match(client, /cleanState \? \{ state: cleanState \} : \{\}/);

    const app = fs.readFileSync(path.join(root, 'src/App.tsx'), 'utf8');
    assert.match(app, /mobileLoginState/);
    assert.match(app, /buildMobileDeepLink/);
    assert.match(app, /baquiaparking:\/\/auth\?code=/);
    assert.match(app, /resolveHolidayName\(artStart\.isoDate,\s*HOLIDAY_MAP\)/);
    assert.match(app, /resolveHolidayName\(tomorrowIso,\s*HOLIDAY_MAP\)/);
  });

  it('hardens Kotlin boot recovery, AtomicReference TTS timeout, USAGE_ALARM, and external URL schemes', () => {
    const scheduler = fs.readFileSync(
      path.join(root, 'mobile/android/app/src/main/kotlin/ar/com/hqsolutions/estacionar/ParkingAlarmScheduler.kt'),
      'utf8'
    );
    assert.match(scheduler, /val useAlarmStream = !useVoiceCallUsage/);
    assert.match(scheduler, /AtomicReference<TextToSpeech\?>/);
    assert.match(scheduler, /mainHandler\.postDelayed\(timeout,\s*6_000L\)/);
    assert.match(scheduler, /val missedPrimary =/);
    assert.match(scheduler, /showOngoingNotification\(context,\s*payload\)/);

    const bridge = fs.readFileSync(
      path.join(root, 'mobile/android/app/src/main/kotlin/ar/com/hqsolutions/estacionar/ParkingNativeBridge.kt'),
      'utf8'
    );
    assert.match(bridge, /val state = uri\.getQueryParameter\("state"\)/);
    assert.match(bridge, /"market"/);
    assert.match(bridge, /"tel"/);
    assert.match(bridge, /Intent\.ACTION_DIAL/);
  });
});
