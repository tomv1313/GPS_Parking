import assert from 'node:assert/strict';
import test from 'node:test';

import { artDateTimeToEpochMs, evaluateVeredaWindow } from '../src/core/parkingRules.ts';
import { evaluateWebParkHereRestrictions } from '../src/core/parkHereRestrictions.ts';
import {
  applyAlertProfile,
  resolveAlertProfiles,
  saveAlertProfileConfig,
} from '../src/core/preferences.ts';
import {
  calculateParkingRoute,
  computeRouteBounds,
  decodePolyline6,
  formatRouteDistance,
  formatRouteDuration,
} from '../src/core/routing.ts';

function encodePolyline6(pts) {
  let out = '';
  let prevLat = 0;
  let prevLng = 0;
  const encodeSigned = (val) => {
    let v = val < 0 ? ~(val << 1) : val << 1;
    let s = '';
    while (v >= 0x20) {
      s += String.fromCharCode((0x20 | (v & 0x1f)) + 63);
      v >>= 5;
    }
    s += String.fromCharCode(v + 63);
    return s;
  };
  for (const [lng, lat] of pts) {
    const iLat = Math.round(lat * 1e6);
    const iLng = Math.round(lng * 1e6);
    out += encodeSigned(iLat - prevLat) + encodeSigned(iLng - prevLng);
    prevLat = iLat;
    prevLng = iLng;
  }
  return out;
}

test('Routing — OSRM driving route, Valhalla polyline6 walking fallback, and offline straight-line fallback', async () => {
  const origin = { lng: -58.415, lat: -34.595 };
  const destOsrm = { lng: -58.409, lat: -34.591 };

  // 1. OSRM success
  const osrmRes = await calculateParkingRoute({
    origin,
    destination: destOsrm,
    destinationLabel: 'Dental Assistance',
    mode: 'driving',
    fetchImpl: async (url) => {
      assert.ok(String(url).includes('router.project-osrm.org/route/v1/driving/'));
      return new Response(
        JSON.stringify({
          routes: [
            {
              distance: 840,
              duration: 185,
              geometry: {
                coordinates: [
                  [-58.415, -34.595],
                  [-58.412, -34.593],
                  [-58.409, -34.591],
                ],
              },
            },
          ],
        }),
        { status: 200, headers: { 'Content-Type': 'application/json' } },
      );
    },
  });
  assert.equal(osrmRes.provider, 'osrm');
  assert.equal(osrmRes.isStraightLineFallback, false);
  assert.equal(osrmRes.points.length, 3);
  assert.equal(formatRouteDistance(osrmRes.distanceMeters), '840 m');
  assert.equal(formatRouteDuration(osrmRes.durationSeconds), '3 min');
  const [[west, south], [east, north]] = computeRouteBounds(osrmRes);
  assert.ok(west < -58.415 && east > -58.409);
  assert.ok(south < -34.595 && north > -34.591);

  // 2. OSRM fails -> Valhalla polyline6 walking fallback to parked car
  const destValhalla = { lng: -58.402, lat: -34.588 };
  const shape = encodePolyline6([
    [-58.415, -34.595],
    [-58.408, -34.592],
    [-58.402, -34.588],
  ]);
  const valhallaRes = await calculateParkingRoute({
    origin,
    destination: destValhalla,
    destinationLabel: 'Av. Santa Fe 2400',
    mode: 'walking',
    isToParkedCar: true,
    fetchImpl: async (url) => {
      if (String(url).includes('project-osrm.org')) {
        return new Response('rate limited', { status: 429 });
      }
      assert.ok(String(url).includes('valhalla1.openstreetmap.de/route'));
      return new Response(
        JSON.stringify({
          trip: {
            summary: { length: 1.42, time: 1080 },
            legs: [{ shape }],
          },
        }),
        { status: 200, headers: { 'Content-Type': 'application/json' } },
      );
    },
  });
  assert.equal(valhallaRes.provider, 'valhalla');
  assert.equal(valhallaRes.isStraightLineFallback, false);
  assert.equal(valhallaRes.isToParkedCar, true);
  assert.equal(valhallaRes.points.length, 3);
  assert.equal(formatRouteDistance(valhallaRes.distanceMeters), '1.4 km');
  assert.equal(formatRouteDuration(valhallaRes.durationSeconds), '18 min');
  assert.equal(decodePolyline6(shape).length, 3);

  // 3. Offline mode skips network and yields straight-line fallback
  let calledNetwork = false;
  const offlineRes = await calculateParkingRoute({
    origin,
    destination: { lng: -58.398, lat: -34.585 },
    destinationLabel: 'Garage Offline',
    mode: 'walking',
    offlineMode: true,
    fetchImpl: async () => {
      calledNetwork = true;
      throw new Error('Should not fetch in offlineMode');
    },
  });
  assert.equal(calledNetwork, false);
  assert.equal(offlineRes.provider, 'straight_line');
  assert.equal(offlineRes.isStraightLineFallback, true);
  assert.equal(offlineRes.points.length, 2);
});

test('Alarm profiles — vibrationOnly guardrail enforces hapticAlerts=true and promotes off->gentle across soft/medium/intense', () => {
  const defaults = resolveAlertProfiles(undefined);
  for (const mode of ['soft', 'medium', 'intense']) {
    let state = {
      alertProfile: mode,
      alertProfiles: defaults,
      ...defaults[mode],
    };
    // First disable haptics + vibration pattern
    state = {
      ...state,
      ...saveAlertProfileConfig(state, { hapticAlerts: false, vibrationPattern: 'off' }),
    };
    assert.equal(state.hapticAlerts, false);
    assert.equal(state.vibrationPattern, 'off');

    // Now enable vibrationOnly -> must auto-restore hapticAlerts=true & gentle pattern so alarm is never silently dead
    state = {
      ...state,
      ...saveAlertProfileConfig(state, { vibrationOnly: true }),
    };
    assert.equal(state.vibrationOnly, true);
    assert.equal(state.hapticAlerts, true);
    assert.equal(state.vibrationPattern, 'gentle');

    // Re-applying the mode recalls the safeguarded persisted profile
    const recalled = applyAlertProfile(state, mode);
    assert.equal(recalled.vibrationOnly, true);
    assert.equal(recalled.hapticAlerts, true);
    assert.equal(recalled.vibrationPattern, 'gentle');
  }
});

test('ParkHereModal restrictions — classifies free, prohibited, dynamic avenue crossing, metered, Mapillary conflict & context alerts (ES/EN/PT)', () => {
  const holidays = new Map();
  const mon10 = artDateTimeToEpochMs('2027-01-04', '10:00');

  // 1. Free 24h curb without alerts -> none
  const freeDraft = {
    lat: -34.59,
    lng: -58.4,
    street: 'ARENALES',
    altura: '1800',
    lado: 'D',
    barrio: 'RECOLETA',
    rule: 0,
    tarifa: '',
  };
  const freeEv = evaluateVeredaWindow(0, mon10, 2, holidays, mon10, 0);
  const freeRes = evaluateWebParkHereRestrictions(freeDraft, freeEv, 'es');
  assert.equal(freeRes.severity, 'none');
  assert.equal(freeRes.reasons.length, 0);

  // 2. Prohibited 24h + bus stop + context alert -> prohibited with up to 4 deduplicated reasons
  const prohibEv = evaluateVeredaWindow(2, mon10, 2, holidays, mon10, 0);
  const prohibRes = evaluateWebParkHereRestrictions(
    {
      ...freeDraft,
      rule: 2,
      hasBusStop: true,
      hasCajon: true,
      contextAlerts: ['Escuela cercana (±10 m en horario escolar)'],
    },
    prohibEv,
    'es',
  );
  assert.equal(prohibRes.severity, 'prohibited');
  assert.equal(prohibRes.reasons.length, 4);

  // 3. Avenue at Monday 05:30: 1h stay is free (temp -> none), 3h stay crosses 07:00 (ave_cross -> prohibited!)
  const earlyMon = artDateTimeToEpochMs('2027-01-04', '05:30');
  const ave1h = evaluateVeredaWindow(1, earlyMon, 1, holidays, earlyMon, 0);
  assert.equal(evaluateWebParkHereRestrictions({ ...freeDraft, rule: 1 }, ave1h, 'es').severity, 'none');
  const ave3h = evaluateVeredaWindow(1, earlyMon, 3, holidays, earlyMon, 0);
  assert.equal(evaluateWebParkHereRestrictions({ ...freeDraft, rule: 1 }, ave3h, 'es').severity, 'prohibited');

  // 4. Metered Blinkay during paid window -> caution; Mapillary conflict elevates even free curb to prohibited (EN & PT)
  const metEv = evaluateVeredaWindow(5, mon10, 2, holidays, mon10, 0);
  assert.equal(evaluateWebParkHereRestrictions({ ...freeDraft, rule: 5, tarifa: 'simple' }, metEv, 'en').severity, 'caution');
  const conflictPt = evaluateWebParkHereRestrictions(
    { ...freeDraft, hasMapillaryConflict: true },
    freeEv,
    'pt',
  );
  assert.equal(conflictPt.severity, 'prohibited');
  assert.ok(conflictPt.reasons[0].length > 10);
});
