import test from 'node:test';
import assert from 'node:assert/strict';

// Lightweight ESM test exercising exact Blinkay tariff & street normalization logic
function calcBlinkayCost(paidMins) {
  if (paidMins <= 0) return { billMins: 0, simple: 0, progresiva: 0 };
  const billMins = Math.max(15, Math.ceil(paidMins / 5) * 5);
  const simple = Math.round((billMins / 60) * 1000);
  const rates = [1000, 1300, 1690, 2197];
  let rem = billMins;
  let progresiva = 0;
  for (let h = 0; rem > 0; h++) {
    const chunk = Math.min(60, rem);
    progresiva += Math.round((chunk / 60) * rates[Math.min(h, 3)]);
    rem -= chunk;
  }
  return { billMins, simple, progresiva };
}

function normalizeStreetForBlinkay(rawCalle, rawAlt) {
  let s = (rawCalle || '').trim();
  const isAv = /\bAV\.?$/i.test(s) || /^AV\.?\b/i.test(s);
  s = s.replace(/\bAV\.?$/i, '').replace(/,\s*DR\.?$/i, '').trim();
  if (s.includes(',')) {
    const parts = s.split(',').map((x) => x.trim()).filter(Boolean);
    if (parts.length >= 2) s = `${parts[1]} ${parts[0]}`;
  }
  const accents = { AGUERO: 'Agüero', CORDOBA: 'Córdoba', GASCON: 'Gascón' };
  let nice = s.toLowerCase().replace(/(^|\s|\.)([a-zñáéíóúü])/g, (_m, p1, p2) => p1 + p2.toUpperCase());
  for (const [k, v] of Object.entries(accents)) {
    nice = nice.replace(new RegExp(`\\b${k}\\b`, 'gi'), v);
  }
  if (isAv && !/^Av\./i.test(nice)) nice = `Av. ${nice}`;
  const m = (rawAlt || '').match(/(\d+)\s*-\s*(\d+)/);
  if (m) {
    const a = parseInt(m[1], 10);
    const b = parseInt(m[2], 10);
    let mid = Math.round((a + b) / 2);
    if (a % 2 !== mid % 2) mid += 1;
    return `${nice} ${mid}`;
  }
  return nice;
}

test('Blinkay Progresiva matches official GCBA 1h-6h schedule', () => {
  assert.equal(calcBlinkayCost(60).progresiva, 1000);
  assert.equal(calcBlinkayCost(120).progresiva, 2300);
  assert.equal(calcBlinkayCost(180).progresiva, 3990);
  assert.equal(calcBlinkayCost(240).progresiva, 6187);
  assert.equal(calcBlinkayCost(300).progresiva, 8384);
  assert.equal(calcBlinkayCost(360).progresiva, 10581);
});

test('Blinkay partial crossing (19:30 -> 20:00 = 30 min) bills $500 and enforces 15-min minimum', () => {
  assert.deepEqual(calcBlinkayCost(30), { billMins: 30, simple: 500, progresiva: 500 });
  assert.deepEqual(calcBlinkayCost(5), { billMins: 15, simple: 250, progresiva: 250 });
  assert.deepEqual(calcBlinkayCost(0), { billMins: 0, simple: 0, progresiva: 0 });
});

test('normalizeStreetForBlinkay formats GCBA names and preserves parity', () => {
  assert.equal(normalizeStreetForBlinkay('AGUERO', '1602 - 1700'), 'Agüero 1652');
  assert.equal(normalizeStreetForBlinkay('JUSTO, JUAN B. AV.', '1301 - 1399'), 'Av. Juan B. Justo 1351');
});
