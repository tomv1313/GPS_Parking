import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT = path.resolve(__dirname, '..');

async function importTsModule(relPath) {
  const absPath = path.join(ROOT, relPath);
  const res = await build({
    entryPoints: [absPath],
    bundle: true,
    write: false,
    format: 'esm',
    platform: 'neutral',
    target: 'es2022',
    mainFields: ['module', 'main'],
  });
  const code = res.outputFiles[0].text;
  const dataUrl = `data:text/javascript;base64,${Buffer.from(code, 'utf8').toString('base64')}`;
  return import(dataUrl);
}

test('[P0-PARKING] Web i18n calls supply all required {placeholder} tokens across src/', async () => {
  const i18nMod = await importTsModule('src/core/i18n.ts');
  const esStrings = i18nMod.I18N_STRINGS?.es;
  assert.ok(esStrings || typeof i18nMod.t === 'function');

  // Extract keys that contain {placeholder} tokens directly from src/core/i18n.ts
  const i18nSrc = fs.readFileSync(path.join(ROOT, 'src/core/i18n.ts'), 'utf8');
  const keysWithPlaceholders = new Map();
  const keyRe = /^\s*([a-zA-Z0-9_]+)\s*:\s*'([^']*\{[a-zA-Z0-9_]+\}[^']*)'/gm;
  let m;
  while ((m = keyRe.exec(i18nSrc)) !== null) {
    const [, key, val] = m;
    const placeholders = [...val.matchAll(/\{([a-zA-Z0-9_]+)\}/g)].map((x) => x[1]);
    if (!keysWithPlaceholders.has(key)) {
      keysWithPlaceholders.set(key, new Set(placeholders));
    }
  }

  // Verify SettingsModal passes required placeholders for alarmToneSystemDefault and webCustomAudioNote
  const settingsSrc = fs.readFileSync(path.join(ROOT, 'src/components/SettingsModal.tsx'), 'utf8');
  assert.match(
    settingsSrc,
    /t\(lang,\s*'alarmToneSystemDefault',\s*\{[\s\S]*?preset:/,
    'SettingsModal must pass { preset } to alarmToneSystemDefault'
  );
  assert.match(
    settingsSrc,
    /t\(lang,\s*'webCustomAudioNote',\s*\{\s*label:/,
    'SettingsModal must pass { label } to webCustomAudioNote'
  );
  assert.equal(
    /t\(lang,\s*'alarmToneSystemDefault'\)/.test(settingsSrc),
    false,
    'Must not call alarmToneSystemDefault without interpolation vars'
  );
  assert.equal(
    /t\(lang,\s*'webCustomAudioNote'\)/.test(settingsSrc),
    false,
    'Must not call webCustomAudioNote without interpolation vars'
  );

  // Also ensure interpolated outputs never leak literal {placeholder} in ES/EN/PT
  for (const lang of ['es', 'en', 'pt']) {
    const toneStr = i18nMod.t(lang, 'alarmToneSystemDefault', { preset: 'Default' });
    assert.equal(/\{[a-zA-Z0-9_]+\}/.test(toneStr), false, `Unreplaced token in ${lang} alarmToneSystemDefault`);
    const audioStr = i18nMod.t(lang, 'webCustomAudioNote', { label: 'alarm.mp3' });
    assert.equal(/\{[a-zA-Z0-9_]+\}/.test(audioStr), false, `Unreplaced token in ${lang} webCustomAudioNote`);
  }
  // Static scan over src/ ensuring no 2-arg t(lang, 'key') calls exist for keys requiring placeholders.
  const violations = [];
  function walkSrc(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) {
        walkSrc(full);
      } else if (entry.name.endsWith('.ts') || entry.name.endsWith('.tsx')) {
        const src = fs.readFileSync(full, 'utf8');
        const twoArgRe = /\bt\(\s*[a-zA-Z0-9_.]+\s*,\s*'([a-zA-Z0-9_]+)'\s*\)/g;
        let hit;
        while ((hit = twoArgRe.exec(src)) !== null) {
          const key = hit[1];
          if (keysWithPlaceholders.has(key)) {
            violations.push(`${path.relative(ROOT, full)}: t(..., '${key}') missing {${[...keysWithPlaceholders.get(key)].join(', ')}}`);
          }
        }
      }
    }
  }
  walkSrc(path.join(ROOT, 'src'));
  assert.deepEqual(violations, [], `Uninterpolated Web t() calls:\n${violations.join('\n')}`);
  assert.ok(keysWithPlaceholders.size > 10);
});

test('[P0-PARKING] server.js CSP includes media-src blob:, returns JSON 400/413, and Web reliability fixes hold', () => {
  const serverSrc = fs.readFileSync(path.join(ROOT, 'server.js'), 'utf8');
  assert.ok(serverSrc.includes("media-src 'self' blob:"), 'CSP must allow blob: audio playback');
  assert.ok(serverSrc.includes('PAYLOAD_TOO_LARGE'), 'JSON error handler must return 413 JSON');
  assert.ok(serverSrc.includes('INVALID_JSON'), 'JSON error handler must return 400 JSON');

  const lazyClientSrc = fs.readFileSync(path.join(ROOT, 'src/firebase/lazyClient.ts'), 'utf8');
  assert.ok(
    lazyClientSrc.includes('modulePromise = null'),
    'lazyClient must clear rejected modulePromise so retries work'
  );

  const appSrc = fs.readFileSync(path.join(ROOT, 'src/App.tsx'), 'utf8');
  assert.ok(
    appSrc.includes('const nowHour = toArtParts(nowMs).hour;'),
    'Web quiet hours must use ART UTC-3 hour via toArtParts(nowMs)'
  );

  const mapSrc = fs.readFileSync(path.join(ROOT, 'src/components/ParkingMap.tsx'), 'utf8');
  assert.ok(
    mapSrc.includes('fallbackAppliedRef.current = false'),
    'ParkingMap must reset fallbackAppliedRef across darkMode toggles'
  );
  assert.ok(
    mapSrc.includes('navigator.onLine === false'),
    'ParkingMap must use offline fallback style on initial offline mount'
  );
});
