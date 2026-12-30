import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import {
  CABA_USEFUL_CONTACTS,
  I18N_STRINGS,
  SUPPORTED_LANGS,
  formatCoordinates,
  localizeLayerChipLabel,
  localizeParkingText,
  localizeReportCategory,
  localizeReportSchedule,
  localizeRuleLabel,
  resolveAppLang,
  t,
} from '../src/core/i18n.ts';
import { ALL_LAYER_CHIP_KEYS } from '../src/types/parking.ts';

function extractPlaceholders(value) {
  const matches = value.match(/\{[a-zA-Z0-9_]+\}/g) ?? [];
  return [...new Set(matches)].sort();
}

function collectFiles(dir, exts) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...collectFiles(full, exts));
    } else if (exts.some((ext) => entry.name.endsWith(ext))) {
      out.push(full);
    }
  }
  return out;
}

test('ES, EN, and PT catalogs have identical key sets, non-empty values, and matching placeholders', () => {
  const esKeys = Object.keys(I18N_STRINGS.es).sort();
  assert.ok(esKeys.length >= 250, `Expected rich i18n catalog, got ${esKeys.length} keys`);

  for (const lang of SUPPORTED_LANGS) {
    const langKeys = Object.keys(I18N_STRINGS[lang]).sort();
    assert.deepEqual(langKeys, esKeys, `Key mismatch for language "${lang}"`);

    for (const key of esKeys) {
      const val = I18N_STRINGS[lang][key];
      assert.equal(typeof val, 'string', `${lang}.${key} must be a string`);
      assert.ok(val.trim().length > 0, `${lang}.${key} must not be empty`);

      const esPh = extractPlaceholders(I18N_STRINGS.es[key]);
      const langPh = extractPlaceholders(val);
      assert.deepEqual(
        langPh,
        esPh,
        `Placeholder mismatch for "${key}" in "${lang}": expected ${JSON.stringify(esPh)}, got ${JSON.stringify(langPh)}`,
      );
    }
  }
});

test('Web i18n catalog and Flutter ParkingStrings catalog stay 100% in sync', () => {
  const dartPath = path.resolve('mobile/lib/core/i18n/parking_strings.dart');
  const dartSrc = fs.readFileSync(dartPath, 'utf8');
  const esBlockMatch = dartSrc.match(/static const Map<String, String> _es = \{([\s\S]*?)\n  \};/);
  assert.ok(esBlockMatch, 'Could not locate _es in parking_strings.dart');

  const dartKeys = [...esBlockMatch[1].matchAll(/^\s*'([a-zA-Z0-9_]+)'\s*:/gm)].map((m) => m[1]).sort();
  const webKeys = Object.keys(I18N_STRINGS.es).sort();
  assert.deepEqual(dartKeys, webKeys, 'Flutter _es keys must match Web ES_STRINGS keys 1:1');
});

test('resolveAppLang maps system locales cleanly to es / en / pt', () => {
  assert.equal(resolveAppLang('es', 'en-US'), 'es');
  assert.equal(resolveAppLang('en', 'es-AR'), 'en');
  assert.equal(resolveAppLang('pt', 'es-AR'), 'pt');
  assert.equal(resolveAppLang('system', 'pt-BR'), 'pt');
  assert.equal(resolveAppLang('system', 'en-GB'), 'en');
  assert.equal(resolveAppLang('system', 'es-AR'), 'es');
  assert.equal(resolveAppLang('system', 'fr-FR'), 'es');
});

test('formatCoordinates formats Decimal and DMS accurately', () => {
  assert.equal(formatCoordinates(-34.60372, -58.38159, 'decimal'), '-34.60372, -58.38159');
  const dms = formatCoordinates(-34.60372, -58.38159, 'dms');
  assert.match(dms, /^34°36'13\.4"S 58°22'53\.7"W$/);
});

test('All layer chips, rule labels, report categories, schedules, and CABA useful numbers localize in ES/EN/PT', () => {
  for (const lang of SUPPORTED_LANGS) {
    for (const chip of ALL_LAYER_CHIP_KEYS) {
      const label = localizeLayerChipLabel(chip, lang);
      assert.ok(label.trim().length > 0, `Empty chip label for ${lang}/${chip}`);
    }
    for (const rule of [0, 1, 2, 3, 4, 5, 6]) {
      assert.ok(localizeRuleLabel(rule, lang).trim().length > 0);
    }
    for (const cat of [
      'no_parking',
      'no_stopping',
      'bus_bay',
      'ciclovia',
      'metered_change',
      'garage_closed',
      'allowed_change',
      'other',
    ]) {
      assert.ok(localizeReportCategory(cat, lang).trim().length > 0);
    }
    for (const sched of ['24h', 'weekdays_7_21', 'metered', 'other']) {
      assert.ok(localizeReportSchedule(sched, lang).trim().length > 0);
    }
    for (const contact of CABA_USEFUL_CONTACTS) {
      assert.ok(t(lang, contact.titleKey).trim().length > 0);
      assert.ok(t(lang, contact.subtitleKey).trim().length > 0);
    }
  }
  assert.ok(localizeParkingText('Permitido estacionar 24 h', 'en').includes('Parking allowed'));
  assert.ok(localizeParkingText('Permitido estacionar 24 h', 'pt').includes('Estacionamento permitido'));
});

test('No binary language ternaries (lang === "en" ? ...) that drop PT to ES in src/ or mobile/lib/', () => {
  const webFiles = collectFiles(path.resolve('src'), ['.ts', '.tsx']);
  const dartFiles = collectFiles(path.resolve('mobile/lib'), ['.dart']);
  const binaryTernaryWeb = /\blang\s*===\s*['"]en['"]\s*\?/;
  const binaryTernaryDart = /\blang\s*==\s*AppLang\.en\s*\?/;

  for (const file of webFiles) {
    const content = fs.readFileSync(file, 'utf8');
    assert.equal(
      binaryTernaryWeb.test(content),
      false,
      `Forbidden binary language ternary found in ${file}`,
    );
  }
  for (const file of dartFiles) {
    const content = fs.readFileSync(file, 'utf8');
    assert.equal(
      binaryTernaryDart.test(content),
      false,
      `Forbidden binary language ternary found in ${file}`,
    );
  }
});

test('Every tr.s("key") in mobile/lib/ and t(lang, "key") in src/ resolves to a defined ES/EN/PT key', () => {
  const validKeys = new Set(Object.keys(I18N_STRINGS.es));
  const dartFiles = collectFiles(path.resolve('mobile/lib'), ['.dart']);
  const webFiles = collectFiles(path.resolve('src'), ['.ts', '.tsx']);

  const missingDart = [];
  for (const file of dartFiles) {
    const content = fs.readFileSync(file, 'utf8');
    for (const hit of content.matchAll(/\btr\.s\(\s*'([a-zA-Z0-9_]+)'/g)) {
      if (!validKeys.has(hit[1])) missingDart.push(`${path.basename(file)}:${hit[1]}`);
    }
  }
  assert.deepEqual(missingDart, [], `Undefined Dart tr.s() keys: ${missingDart.join(', ')}`);

  const missingWeb = [];
  for (const file of webFiles) {
    const content = fs.readFileSync(file, 'utf8');
    for (const hit of content.matchAll(/\bt\(\s*[a-zA-Z0-9_.]+\s*,\s*'([a-zA-Z0-9_]+)'/g)) {
      if (!validKeys.has(hit[1])) missingWeb.push(`${path.basename(file)}:${hit[1]}`);
    }
  }
  assert.deepEqual(missingWeb, [], `Undefined Web t() keys: ${missingWeb.join(', ')}`);
});

