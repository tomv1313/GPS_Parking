import test from 'node:test';
import assert from 'node:assert/strict';
import {
  artDateTimeToEpochMs,
  buildHolidayMap,
  calcBlinkayCost,
  evalRegimeWindow,
  evaluateVeredaWindow,
  normalizeStreetForBlinkay,
  toArtParts,
} from '../src/core/parkingRules.ts';
import { buildParkingReminderIcs } from '../src/core/calendarIcs.ts';

const HOLIDAYS = buildHolidayMap([
  { fecha: '2026-12-25', nombre: 'Navidad', tipo: 'inamovible' },
  { fecha: '2026-07-09', nombre: 'Día de la Independencia', tipo: 'inamovible' },
]);

test('Blinkay Progresiva matches official GCBA 1h-6h schedule', () => {
  assert.equal(calcBlinkayCost(60).progresiva, 1000);
  assert.equal(calcBlinkayCost(120).progresiva, 2300);
  assert.equal(calcBlinkayCost(180).progresiva, 3990);
  assert.equal(calcBlinkayCost(240).progresiva, 6187);
  assert.equal(calcBlinkayCost(300).progresiva, 8384);
  assert.equal(calcBlinkayCost(360).progresiva, 10581);
});

test('Blinkay partial crossing (19:30 -> 20:00 = 30 min) bills $500 and enforces 15-min minimum', () => {
  const half = calcBlinkayCost(30);
  assert.equal(half.billMins, 30);
  assert.equal(half.simple, 500);
  assert.equal(half.progresiva, 500);

  const min5 = calcBlinkayCost(5);
  assert.equal(min5.billMins, 15);
  assert.equal(min5.simple, 250);
  assert.equal(min5.progresiva, 250);

  assert.equal(calcBlinkayCost(0).simple, 0);
  assert.equal(calcBlinkayCost(0).progresiva, 0);
});

test('ART timezone conversion is deterministic regardless of host TZ', () => {
  const ms = artDateTimeToEpochMs('2026-12-28', '19:30'); // Mon 2026-12-28 19:30 ART
  const p = toArtParts(ms);
  assert.equal(p.isoDate, '2026-12-28');
  assert.equal(p.dow, 1);
  assert.equal(p.hour, 19);
  assert.equal(p.minute, 30);
});

test('Overnight stay on weekday avenue crosses into 07:00 prohibition with warning', () => {
  const start = artDateTimeToEpochMs('2026-12-28', '22:00'); // Mon 22:00 ART
  const ev = evaluateVeredaWindow(1, start, 11, HOLIDAYS); // until Tue 09:00
  assert.equal(ev.regimeKind, 'ave_cross');
  assert.equal(ev.crossesChange, true);
  assert.equal(ev.dashed, true);
  assert.equal(toArtParts(ev.nextChangeMs).isoDate, '2026-12-29');
  assert.equal(toArtParts(ev.nextChangeMs).hour, 7);
});

test('Friday night -> Saturday morning on avenue is free (no 7-21 prohibition), but Blinkay starts Sat 08:00', () => {
  const friNight = artDateTimeToEpochMs('2026-12-18', '22:00'); // Fri 22:00 (not holiday)
  const ave = evalRegimeWindow('ave', friNight, 12, HOLIDAYS); // Fri 22:00 -> Sat 10:00
  assert.equal(ave.nowActive, false);
  assert.equal(ave.crossesIntoActive, false);
  assert.equal(toArtParts(ave.nextOnMs).dow, 1); // Monday 07:00

  const med = evalRegimeWindow('med', friNight, 12, HOLIDAYS); // Fri 22:00 -> Sat 10:00
  assert.equal(med.nowActive, false);
  assert.equal(med.crossesIntoActive, true);
  assert.equal(med.activeMins, 120); // Sat 08:00-10:00
  assert.equal(toArtParts(med.firstOnMs).dow, 6);
  assert.equal(toArtParts(med.firstOnMs).hour, 8);
});

test('National holidays (e.g. Dec 25 / Jul 9) exempt avenues and Blinkay all day', () => {
  const xmasNoon = artDateTimeToEpochMs('2026-12-25', '12:00'); // Fri holiday
  const ave = evalRegimeWindow('ave', xmasNoon, 4, HOLIDAYS);
  const med = evalRegimeWindow('med', xmasNoon, 4, HOLIDAYS);
  assert.equal(ave.nowActive, false);
  assert.equal(ave.activeMins, 0);
  assert.equal(med.nowActive, false);
  assert.equal(med.activeMins, 0);
});

test('normalizeStreetForBlinkay formats GCBA names, Spanish accents, and preserves parity', () => {
  assert.equal(normalizeStreetForBlinkay('AGUERO', '1602 - 1700'), 'Agüero 1652');
  assert.equal(normalizeStreetForBlinkay('JUSTO, JUAN B. AV.', '1301 - 1399'), 'Av. Juan B. Justo 1351');
  assert.equal(normalizeStreetForBlinkay('ENTRE RIOS AV.', '202 - 298'), 'Av. Entre Ríos 250');
  assert.equal(normalizeStreetForBlinkay('BOLIVAR', '401 - 499'), 'Bolívar 451');
  assert.equal(normalizeStreetForBlinkay('RODRIGUEZ PENA', '1002 - 1098'), 'Rodríguez Peña 1050');
});

test('buildParkingReminderIcs produces valid RFC 5545 VEVENT + VALARM with custom lead minutes', () => {
  const targetMs = artDateTimeToEpochMs('2026-12-29', '08:00');
  const ics = buildParkingReminderIcs({
    street: 'AGUERO',
    altura: '1602 - 1700',
    barrio: 'Recoleta',
    targetMs,
    leadMin: 45,
    isMetered: true,
    blinkayAddress: 'Agüero 1652',
  });
  assert.match(ics, /BEGIN:VCALENDAR/);
  assert.match(ics, /BEGIN:VEVENT/);
  assert.match(ics, /DTSTART:20261229T110000Z/); // 08:00 ART = 11:00 UTC
  assert.match(ics, /TRIGGER:-PT45M/);
  assert.match(ics, /Activar Blinkay/);
  assert.match(ics, /Agüero 1652/);
  assert.match(ics, /END:VCALENDAR/);
});
