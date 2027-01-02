import test from 'node:test';
import assert from 'node:assert/strict';

import { buildParkingReminderIcs } from '../src/core/calendarIcs.ts';
import {
  fmtArtDayTag,
  fmtArtShort,
  formatFeriaWeeklyDay,
  formatFeriaWeeklySchedule,
} from '../src/core/parkingRules.ts';

test('ST-09 Web: fmtArtDayTag and fmtArtShort localize across ES / EN / PT', () => {
  // Monday 2026-08-17 09:00 ART = 2026-08-17T12:00:00Z
  const monMs = Date.UTC(2026, 7, 17, 12, 0, 0);
  const tueMs = Date.UTC(2026, 7, 18, 12, 0, 0);

  assert.equal(fmtArtDayTag(monMs, 'es'), 'Lun 17/08');
  assert.equal(fmtArtDayTag(monMs, 'en'), 'Mon 17/08');
  assert.equal(fmtArtDayTag(monMs, 'pt'), 'Seg 17/08');

  assert.equal(fmtArtShort(monMs, monMs, 'es'), 'Hoy Lun 17 09:00');
  assert.equal(fmtArtShort(monMs, monMs, 'en'), 'Today Mon 17 09:00');
  assert.equal(fmtArtShort(monMs, monMs, 'pt'), 'Hoje Seg 17 09:00');

  assert.equal(fmtArtShort(tueMs, monMs, 'es'), 'Mañana Mar 18 09:00');
  assert.equal(fmtArtShort(tueMs, monMs, 'en'), 'Tomorrow Tue 18 09:00');
  assert.equal(fmtArtShort(tueMs, monMs, 'pt'), 'Amanhã Ter 18 09:00');
});

test('ST-09 Web: formatFeriaWeeklyDay and formatFeriaWeeklySchedule localize across ES / EN / PT', () => {
  assert.equal(formatFeriaWeeklyDay(3, '', 'es'), 'Todos los miércoles');
  assert.equal(formatFeriaWeeklyDay(3, '', 'en'), 'Every Wednesday');
  assert.equal(formatFeriaWeeklyDay(3, '', 'pt'), 'Todas as quartas');

  assert.equal(
    formatFeriaWeeklySchedule({ dow: 6, h0: 480, h1: 840, lang: 'en' }),
    'Every Saturday · 08:00–14:00 h',
  );
  assert.equal(
    formatFeriaWeeklySchedule({ dow: 6, h0: 480, h1: 840, lang: 'pt' }),
    'Todos os sábados · 08:00–14:00 h',
  );
});

test('ST-09 Web: buildParkingReminderIcs localizes SUMMARY, VALARM and PRODID in ES / EN / PT', () => {
  const targetMs = Date.UTC(2026, 8, 10, 11, 0, 0); // 08:00 ART
  const es = buildParkingReminderIcs({
    street: 'Av. Santa Fe',
    altura: '2400',
    barrio: 'Recoleta',
    targetMs,
    leadMin: 30,
    isMetered: true,
    lang: 'es',
  });
  const en = buildParkingReminderIcs({
    street: 'Av. Santa Fe',
    altura: '2400',
    barrio: 'Recoleta',
    targetMs,
    leadMin: 30,
    isMetered: true,
    lang: 'en',
  });
  const pt = buildParkingReminderIcs({
    street: 'Av. Santa Fe',
    altura: '2400',
    barrio: 'Recoleta',
    targetMs,
    leadMin: 30,
    isMetered: true,
    lang: 'pt',
  });

  assert.match(es, /PRODID:-\/\/Baquia Estacionar\/\/CABA Parking\/\/ES/);
  assert.match(es, /Activar Blinkay/);
  assert.match(en, /PRODID:-\/\/Baquia Estacionar\/\/CABA Parking\/\/EN/);
  assert.match(en, /Activate Blinkay/);
  assert.match(pt, /PRODID:-\/\/Baquia Estacionar\/\/CABA Parking\/\/PT/);
  assert.match(pt, /Ativar Blinkay/);
});
