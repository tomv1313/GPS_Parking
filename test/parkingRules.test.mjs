import test from 'node:test';
import assert from 'node:assert/strict';
import {
  artDateTimeToEpochMs,
  buildHolidayMap,
  calcBlinkayCost,
  computeFeriaDowStates,
  computeSessionAlarmTarget,
  evalFeriaWindow,
  evalRegimeWindow,
  evaluateVeredaWindow,
  fmtArtShort,
  normalizeStreetForBlinkay,
  toArtParts,
} from '../src/core/parkingRules.ts';
import { buildParkingReminderIcs } from '../src/core/calendarIcs.ts';
import { sanitizePreferences } from '../src/core/preferences.ts';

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

test('fmtArtShort includes explicit weekday and day number to avoid midnight ambiguity', () => {
  const sun0356 = artDateTimeToEpochMs('2026-12-27', '03:56'); // Sunday 27 Dec 03:56 ART
  const mon0700 = artDateTimeToEpochMs('2026-12-28', '07:00'); // Monday 28 Dec 07:00 ART
  const tue0700 = artDateTimeToEpochMs('2026-12-29', '07:00'); // Tuesday 29 Dec 07:00 ART

  assert.equal(fmtArtShort(sun0356, sun0356), 'Hoy Dom 27 03:56');
  assert.equal(fmtArtShort(mon0700, sun0356), 'Mañana Lun 28 07:00');
  assert.equal(fmtArtShort(tue0700, sun0356), 'Mar 29/12 07:00');

  const ev = evaluateVeredaWindow(3, sun0356, 3, HOLIDAYS);
  assert.match(ev.headline, /Mañana Lun 28 07:00/);
  assert.match(ev.detail, /Mañana Lun 28 07:00/);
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

test('National holidays (e.g. Dec 25 / Jul 9) exempt avenues, Blinkay, Centro REBAC, schools, banks, and embassies', () => {
  const xmasNoon = artDateTimeToEpochMs('2026-12-25', '12:00'); // Fri holiday
  for (const reg of ['ave', 'med', 'centro', 'school', 'banco', 'embajada']) {
    const w = evalRegimeWindow(reg, xmasNoon, 4, HOLIDAYS);
    assert.equal(w.nowActive, false, `${reg} must be exempt on holiday`);
    assert.equal(w.activeMins, 0, `${reg} activeMins must be 0 on holiday`);
  }
});

test('Ley 5.786 Centro REBAC (11-16h), Escuelas (7-19h), Bancos (10-15h), Embajadas (9-17h) evaluate weekday windows accurately', () => {
  const mon1000 = artDateTimeToEpochMs('2026-12-28', '10:00'); // Mon 10:00 ART
  const centro = evalRegimeWindow('centro', mon1000, 3, HOLIDAYS); // 10:00 -> 13:00 crosses 11:00
  assert.equal(centro.nowActive, false);
  assert.equal(centro.crossesIntoActive, true);
  assert.equal(toArtParts(centro.firstOnMs).hour, 11);

  const school = evalRegimeWindow('school', mon1000, 2, HOLIDAYS);
  assert.equal(school.nowActive, true);

  const banco = evalRegimeWindow('banco', mon1000, 2, HOLIDAYS);
  assert.equal(banco.nowActive, true);
  const mon1530 = artDateTimeToEpochMs('2026-12-28', '15:30');
  assert.equal(evalRegimeWindow('banco', mon1530, 2, HOLIDAYS).nowActive, false);
  assert.equal(evalRegimeWindow('embajada', mon1530, 2, HOLIDAYS).nowActive, true);
});

test('FIAB street fair evaluator warns when parking overnight before fair morning', () => {
  // Monday 22:00 for 11h (until Tuesday 09:00) where Tuesday fair runs 08:00-14:00 (dow=2)
  const mon2200 = artDateTimeToEpochMs('2026-12-28', '22:00');
  const tueFair = evalFeriaWindow(2, 8 * 60, 14 * 60, mon2200, 11);
  assert.equal(tueFair.nowActive, false);
  assert.equal(tueFair.crossesIntoActive, true);
  assert.equal(toArtParts(tueFair.firstOnMs).dow, 2);
  assert.equal(toArtParts(tueFair.firstOnMs).hour, 8);

  const dowStates = computeFeriaDowStates(mon2200, 11);
  assert.deepEqual(dowStates.activeNowDows, []);
  assert.deepEqual(dowStates.crossingDows, [2]);
});

test('sanitizePreferences migrates v1/v2/v3 visibleLayerChips to include v2, v3, and v4 chips', () => {
  const migrated = sanitizePreferences({
    visibleLayerChips: ['veredas', 'busZones', 'garages'],
  });
  assert.equal(migrated.layerChipsVersion, 4);
  assert.ok(migrated.visibleLayerChips.includes('entornos'));
  assert.ok(migrated.visibleLayerChips.includes('zonasRestringidas'));
  assert.ok(migrated.visibleLayerChips.includes('extrasUrbanos'));
  assert.ok(migrated.visibleLayerChips.includes('delitoAutomotor'));
  assert.ok(migrated.visibleLayerChips.includes('cargadoresEv'));
  assert.ok(migrated.visibleLayerChips.includes('estadiosAcarreo'));
  assert.ok(migrated.visibleLayerChips.includes('ochavas'));
  assert.ok(migrated.visibleLayerChips.includes('driveways'));
  assert.ok(migrated.visibleLayerChips.includes('reservas5m'));

  // Explicit v2 user hiding entornos stays hidden, while new v3 & v4 chips are added
  const explicitV2 = sanitizePreferences({
    layerChipsVersion: 2,
    visibleLayerChips: ['veredas', 'busZones'],
  });
  assert.equal(explicitV2.layerChipsVersion, 4);
  assert.ok(!explicitV2.visibleLayerChips.includes('entornos'));
  assert.ok(explicitV2.visibleLayerChips.includes('delitoAutomotor'));
  assert.ok(explicitV2.visibleLayerChips.includes('ochavas'));

  // Explicit v3 user hiding delitoAutomotor stays hidden, while new v4 chips are added
  const explicitV3 = sanitizePreferences({
    layerChipsVersion: 3,
    visibleLayerChips: ['veredas', 'busZones'],
  });
  assert.equal(explicitV3.layerChipsVersion, 4);
  assert.ok(!explicitV3.visibleLayerChips.includes('delitoAutomotor'));
  assert.ok(explicitV3.visibleLayerChips.includes('ochavas'));
  assert.ok(explicitV3.visibleLayerChips.includes('driveways'));
  assert.ok(explicitV3.visibleLayerChips.includes('reservas5m'));

  // Explicit v4 user hiding ochavas must be respected
  const explicitV4 = sanitizePreferences({
    layerChipsVersion: 4,
    visibleLayerChips: ['veredas', 'busZones'],
  });
  assert.ok(!explicitV4.visibleLayerChips.includes('ochavas'));
});

test('normalizeStreetForBlinkay formats GCBA names, Spanish accents, and preserves parity', () => {
  assert.equal(normalizeStreetForBlinkay('AGUERO', '1602 - 1700'), 'Agüero 1652');
  assert.equal(normalizeStreetForBlinkay('JUSTO, JUAN B. AV.', '1301 - 1399'), 'Av. Juan B. Justo 1351');
  assert.equal(normalizeStreetForBlinkay('ENTRE RIOS AV.', '202 - 298'), 'Av. Entre Ríos 250');
  assert.equal(normalizeStreetForBlinkay('BOLIVAR', '401 - 499'), 'Bolívar 451');
  assert.equal(normalizeStreetForBlinkay('RODRIGUEZ PENA', '1002 - 1098'), 'Rodríguez Peña 1050');
});

test('buildParkingReminderIcs produces valid RFC 5545 VEVENT + VALARM with custom lead minutes and ART day label', () => {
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
  assert.match(ics, /Activar Blinkay \(Mar 29\/12 08:00\)/);
  assert.match(ics, /Mar 29\/12 07:15 ART/);
  assert.match(ics, /Agüero 1652/);
  assert.match(ics, /END:VCALENDAR/);
});

test('syncFromGpsTimestamp preserves object identity when server clock is synced (prevents 1 Hz re-renders)', async () => {
  const { applyExternalSync, syncFromGpsTimestamp, getClockStatus } = await import(
    '../src/core/officialClock.ts'
  );
  const now = Date.now();
  const s1 = applyExternalSync(now, 'server');
  const s2 = syncFromGpsTimestamp(now + 1000);
  assert.equal(s2, s1);
  assert.equal(getClockStatus(), s1);
});

test('GPS_Parking client & server quota safeguards remain intact (firestore/lite, PMTiles cache, strong ETag, precompression)', async () => {
  const fs = await import('node:fs');
  const clientSrc = fs.readFileSync(new URL('../src/firebase/client.ts', import.meta.url), 'utf8');
  assert.ok(clientSrc.includes("from 'firebase/firestore/lite'"), 'Must use firestore/lite bundle');
  assert.ok(!clientSrc.includes('onSnapshot'), 'Must not open persistent onSnapshot streams');

  const lazySrc = fs.readFileSync(new URL('../src/firebase/lazyClient.ts', import.meta.url), 'utf8');
  assert.ok(lazySrc.includes("hint === '0'"), 'Must store explicit signed-out sentinel');

  const mapSrc = fs.readFileSync(new URL('../src/components/ParkingMap.tsx', import.meta.url), 'utf8');
  assert.ok(mapSrc.includes('CachedPmtilesSource'), 'Must wrap PMTiles with CacheStorage Source');
  assert.ok(mapSrc.includes('memo(function ParkingMap'), 'ParkingMap must be memoized');

  const srvSrc = fs.readFileSync(new URL('../server.js', import.meta.url), 'utf8');
  assert.ok(srvSrc.includes('PMTILES_ETAG'), 'Must emit strong content-hash ETag for PMTiles');
  assert.ok(srvSrc.includes("ETag"), 'Must expose ETag header');
  assert.ok(!srvSrc.includes('no-cache, no-store, must-revalidate'), 'sw.js should allow 304 validation');

  const swSrc = fs.readFileSync(new URL('../public/sw.js', import.meta.url), 'utf8');
  assert.ok(swSrc.includes('baquia-pmtiles-v1'), 'SW activate must preserve PMTiles CacheStorage');
  assert.ok(swSrc.includes('baquia-estacionar-assets-v1'), 'SW must split persistent immutable assets cache');
});

test('evaluateVeredaWindow distinguishes convivencia (solo dársenas), peatonal, and metered convivencia bays', () => {
  const monNoon = artDateTimeToEpochMs('2026-12-28', '12:00');
  const conv1 = evaluateVeredaWindow(2, monNoon, 2, HOLIDAYS, monNoon, 1);
  assert.equal(conv1.severity, 'danger');
  assert.match(conv1.headline, /CALLE DE CONVIVENCIA/i);
  assert.match(conv1.detail, /dársenas/i);

  const conv2 = evaluateVeredaWindow(2, monNoon, 2, HOLIDAYS, monNoon, 2);
  assert.equal(conv2.severity, 'danger');
  assert.match(conv2.headline, /PEATONAL/i);
  assert.match(conv2.detail, /circular y estacionar/i);

  const conv3Prohib = evaluateVeredaWindow(2, monNoon, 2, HOLIDAYS, monNoon, 3);
  assert.equal(conv3Prohib.severity, 'danger');
  assert.match(conv3Prohib.headline, /SOLO DÁRSENAS/i);

  const conv3Med = evaluateVeredaWindow(5, monNoon, 2, HOLIDAYS, monNoon, 3);
  assert.equal(conv3Med.severity, 'paid');
  assert.match(conv3Med.detail, /dársenas\/sector demarcado/i);
});

test('buildStreetInspectLinks generates valid exact-coordinate links for Street View, Mapillary, KartaView, Satellite, and Mapa BA', async () => {
  const { buildStreetInspectLinks } = await import('../src/core/streetLinks.ts');
  const links = buildStreetInspectLinks(-34.601155, -58.435742);
  assert.equal(links.length, 5);
  const byId = Object.fromEntries(links.map((l) => [l.id, l.href]));
  assert.equal(
    byId.streetview,
    'https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=-34.601155,-58.435742',
  );
  assert.equal(
    byId.mapillary,
    'https://www.mapillary.com/app/?lat=-34.601155&lng=-58.435742&z=19&focus=photo',
  );
  assert.equal(byId.kartaview, 'https://kartaview.org/map/@-34.601155,-58.435742,18z');
  assert.equal(
    byId.satellite,
    'https://www.google.com/maps/@-34.601155,-58.435742,19z/data=!3m1!1e3',
  );
  assert.equal(
    byId.mapaba,
    'https://mapa.buenosaires.gob.ar/mapas/?lat=-34.601155&lng=-58.435742&zl=18&modo=transporte',
  );
});

test('formatFeriaWeeklySchedule outputs "Todos los <día>" only for constant weekly days and sanitizes highlightSelectedElement', async () => {
  const { formatFeriaWeeklyDay, formatFeriaWeeklySchedule } = await import('../src/core/parkingRules.ts');
  const { sanitizePreferences } = await import('../src/core/preferences.ts');

  assert.equal(formatFeriaWeeklyDay(2, 'Martes'), 'Todos los martes');
  assert.equal(formatFeriaWeeklyDay(3, 'Miercoles'), 'Todos los miércoles');
  assert.equal(formatFeriaWeeklyDay(-1, 'Fechas especiales'), 'Fechas especiales');
  assert.equal(
    formatFeriaWeeklySchedule({ dow: 2, h0: 480, h1: 840, dia: 'Martes', horario: 'Martes 08:00–14:00 h' }),
    'Todos los martes · 08:00–14:00 h',
  );
  assert.equal(
    formatFeriaWeeklySchedule({ dow: -1, horario: '1er domingo del mes 10:00–18:00 h' }),
    '1er domingo del mes 10:00–18:00 h',
  );

  const prefs = sanitizePreferences({ highlightSelectedElement: false });
  assert.equal(prefs.highlightSelectedElement, false);
});

test('formatCabaAddress and formatCabaBarrio humanize inverted GCBA street names and preserve house numbers', async () => {
  const {
    formatCabaAddress,
    formatCabaBarrio,
    formatCabaPlaceName,
    formatCabaStreetName,
    formatGarageTitle,
    resolveCajonAddress,
    resolveViaTitleAndSubtitle,
  } = await import('../src/core/parkingRules.ts');

  assert.equal(
    formatCabaAddress('Anchorena, Tomas Manuel De, Dr. 441'),
    'Dr. Tomás Manuel de Anchorena 441',
  );
  assert.equal(
    formatCabaAddress('ANCHORENA, TOMAS MANUEL DE, DR. 439'),
    'Dr. Tomás Manuel de Anchorena 439',
  );
  assert.equal(
    formatCabaAddress('Gomez, Valentin 3163'),
    'Valentín Gómez 3163',
  );
  assert.equal(
    formatCabaAddress('JUSTO, JUAN B. AV. 1350'),
    'Av. Juan B. Justo 1350',
  );
  assert.equal(
    formatCabaAddress('PERON, JUAN DOMINGO, TTE. GENERAL', '3362 - 3400'),
    'Tte. Gral. Juan Domingo Perón 3362 - 3400',
  );
  assert.equal(
    formatCabaStreetName('GIANANTONIO, CARLOS A. DR.'),
    'Dr. Carlos A. Gianantonio',
  );
  assert.equal(
    formatCabaStreetName('ARREDONDO, VIRREY'),
    'Virrey Arredondo',
  );
  assert.equal(
    formatCabaStreetName('OLAGUER Y FELIU, VIRREY'),
    'Virrey Olaguer y Feliú',
  );
  assert.equal(
    formatCabaAddress('Alvear, Marcelo T. De1705'),
    'Marcelo T. de Alvear 1705',
  );
  assert.equal(
    formatCabaAddress('Alvear, Marcelo T. De 1335 / Alvear, Marcelo T. De 1337'),
    'Marcelo T. de Alvear 1335 / Marcelo T. de Alvear 1337',
  );
  assert.equal(
    formatCabaAddress('209 Misiones & Alsina, Adolfo'),
    'Misiones 209 y Adolfo Alsina',
  );
  assert.equal(
    formatCabaAddress('1501 Sarmiento'),
    'Sarmiento 1501',
  );
  assert.equal(
    formatCabaAddress('Cerrito 900, entre Paraguay y Alvear, Marcelo T. de'),
    'Cerrito 900, entre Paraguay y Marcelo T. de Alvear',
  );
  assert.equal(
    formatCabaAddress('AGUERO', '1602 - 1700'),
    'Agüero 1602 - 1700',
  );
  assert.equal(
    formatCabaStreetName('11 DE SEPTIEMBRE DE 1888'),
    '11 de Septiembre de 1888',
  );
  assert.equal(formatCabaBarrio('VILLA ORTUZAR'), 'Villa Ortúzar');
  assert.equal(formatCabaBarrio('SAN CRISTOBAL'), 'San Cristóbal');
  assert.equal(formatCabaBarrio('NUNEZ'), 'Núñez');
  assert.equal(
    formatCabaPlaceName('INSTITUTO ARCANGEL SAN MIGUEL'),
    'Instituto Arcángel San Miguel',
  );
  assert.equal(
    formatCabaPlaceName('Subte Línea B · CALLAO - MAESTRO ALFREDO BRAVO'),
    'Subte Línea B · Callao - Maestro Alfredo Bravo',
  );
  assert.equal(
    formatCabaPlaceName('Deck gastronómico · MATEDIEZ S.R.L'),
    'Deck gastronómico · Matediez S.R.L.',
  );
  assert.equal(
    formatGarageTitle('Garage PERON, JUAN DOMINGO, TTE. GENERAL 3389', 'PERON, JUAN DOMINGO, TTE. GENERAL 3389', 'Garage comercial'),
    'Garaje comercial',
  );
  assert.equal(
    resolveCajonAddress('Cajón Motos', 'PELLEGRINI, CARLOS'),
    'Carlos Pellegrini',
  );
  assert.deepEqual(
    resolveViaTitleAndSubtitle('carril_exclusivo', 'Carril Exclusivo Av. Córdoba', 'Lun–Vie'),
    { title: 'Carril Exclusivo', subtitle: 'Av. Córdoba' },
  );
  assert.deepEqual(
    resolveViaTitleAndSubtitle('convivencia', 'Enrique Santos Discépolo', '24 horas · calle peatonal'),
    { title: 'Calle peatonal', subtitle: 'Enrique Santos Discépolo' },
  );
});

test('isSelectedFeatureVisibleInLayers hides selected feature when its layer is toggled off or filtered out', async () => {
  const { isSelectedFeatureVisibleInLayers } = await import('../src/core/parkingRules.ts');
  const baseLayers = {
    veredas: true,
    busZones: true,
    garages: false,
    cajones: true,
    entornos: true,
    zonasRestringidas: true,
    extrasUrbanos: true,
    mapillary: false,
    ciclovias: true,
    metrobus: true,
    community: true,
    onlyMapillaryAlerts: false,
    delitoAutomotor: false,
    riesgoHidrico: false,
    cortesTransito: false,
    contenedores: false,
    playasPublicas: false,
    camarasControl: false,
    cargadoresEv: false,
    arboladoRiesgo: false,
    estadiosAcarreo: false,
  };

  const cajon = {
    type: 'cajon',
    lngLat: [-58.4885, -34.57808],
    props: { kind: 'carga_descarga', label: 'OLAZABAL AV. 5344', calle: 'OLAZABAL AV.', barrio: 'Villa Urquiza', horario: 'Lun-Vie 8-20', src: 'gcba_carga' },
  };
  assert.equal(isSelectedFeatureVisibleInLayers(cajon, baseLayers), true);
  assert.equal(isSelectedFeatureVisibleInLayers(cajon, { ...baseLayers, cajones: false }), false);

  const evCharger = {
    type: 'cargador_ev',
    lngLat: [-58.4141, -34.5762],
    props: { nombre: 'YPF Punto Eléctrico', op: 'YPF', conn: 'CCS2', dir: 'Av. del Libertador', barrio: 'Palermo', acceso: 'Público', horas: '24 h', cap: '2' },
  };
  assert.equal(isSelectedFeatureVisibleInLayers(evCharger, baseLayers), false);
  assert.equal(isSelectedFeatureVisibleInLayers(evCharger, { ...baseLayers, cargadoresEv: true }), true);

  const delito = {
    type: 'delito_automotor',
    lngLat: [-58.4, -34.6],
    props: { id: 'hx_1', tot: 12, dia: 5, noc: 7, robo: 2, hurto: 10, niv: 3, niv_d: 2, niv_n: 4, barrio: 'Almagro' },
  };
  assert.equal(isSelectedFeatureVisibleInLayers(delito, baseLayers), false);
  assert.equal(isSelectedFeatureVisibleInLayers(delito, { ...baseLayers, delitoAutomotor: true }), true);

  const normalVereda = {
    type: 'vereda',
    lngLat: [-58.4, -34.6],
    props: { id: 'v1', calle: 'AGUERO', alt: '1602 - 1700', lado: 'D', barrio: 'Recoleta', rule: 0, tar: '', bus: 0, caj: 0, mnp: 0, mcic: 0, mcnf: 0 },
  };
  const alertVereda = { ...normalVereda, props: { ...normalVereda.props, mcnf: 2 } };
  assert.equal(isSelectedFeatureVisibleInLayers(normalVereda, baseLayers), true);
  assert.equal(isSelectedFeatureVisibleInLayers(normalVereda, { ...baseLayers, veredas: false }), false);
  assert.equal(isSelectedFeatureVisibleInLayers(normalVereda, { ...baseLayers, onlyMapillaryAlerts: true }), false);
  assert.equal(isSelectedFeatureVisibleInLayers(alertVereda, { ...baseLayers, onlyMapillaryAlerts: true }), true);
});

test('computeSessionAlarmTarget matches Dart parity across auto, rule_change, fixed departure, and custom_time', () => {
  const now = 1798500000000;
  const base = {
    active: true,
    reminderEnabled: true,
    parkedAtMs: now,
    stayHours: 3,
    nextChangeMs: now + 90 * 60_000,
    reminderLeadMin: 30,
  };

  // Auto: rule changes before stay ends -> alerts before rule change
  const tRuleFirst = computeSessionAlarmTarget(base, now);
  assert.ok(tRuleFirst);
  assert.equal(tRuleFirst.isRuleChange, true);
  assert.equal(tRuleFirst.isCustomTime, false);
  assert.equal(tRuleFirst.triggerAtMs, now + 60 * 60_000);
  assert.equal(tRuleFirst.ruleChangeEarlierMs, null);

  // Auto: 1h stay ends before tomorrow's rule change -> alerts before stay end
  const tStayFirst = computeSessionAlarmTarget(
    { ...base, stayHours: 1, nextChangeMs: now + 18 * 3600_000 },
    now,
  );
  assert.ok(tStayFirst);
  assert.equal(tStayFirst.isRuleChange, false);
  assert.equal(tStayFirst.eventAtMs, now + 60 * 60_000);
  assert.equal(tStayFirst.triggerAtMs, now + 30 * 60_000);

  // rule_change: prioritizes tomorrow's rule change even for a 1h stay
  const tRuleOnly = computeSessionAlarmTarget(
    { ...base, stayHours: 1, nextChangeMs: now + 18 * 3600_000, alarmMode: 'rule_change' },
    now,
  );
  assert.ok(tRuleOnly);
  assert.equal(tRuleOnly.isRuleChange, true);
  assert.equal(tRuleOnly.eventAtMs, now + 18 * 3600_000);

  // custom_time: exact alarm after rule change flags ruleChangeEarlierMs
  const tCustom = computeSessionAlarmTarget(
    {
      ...base,
      alarmMode: 'custom_time',
      customAlarmAtMs: now + 120 * 60_000,
      plannedEndMs: now + 150 * 60_000,
    },
    now,
  );
  assert.ok(tCustom);
  assert.equal(tCustom.isCustomTime, true);
  assert.equal(tCustom.triggerAtMs, now + 120 * 60_000);
  assert.equal(tCustom.ruleChangeEarlierMs, now + 90 * 60_000);

  // buildParkingReminderIcs supports custom_time (TRIGGER:-PT0M) and stay_end
  const icsCustom = buildParkingReminderIcs({
    street: 'Juncal',
    altura: '2650',
    barrio: 'Recoleta',
    targetMs: now + 120 * 60_000,
    leadMin: 30,
    isMetered: false,
    eventKind: 'custom_time',
  });
  assert.match(icsCustom, /TRIGGER:-PT0M/);
  assert.match(icsCustom, /Alarma estacionamiento/);
});





