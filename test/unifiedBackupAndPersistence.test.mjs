import assert from 'node:assert/strict';
import test from 'node:test';

import {
  BAQUIA_ECOSYSTEM_BACKUP_SCHEMA,
  BAQUIA_ECOSYSTEM_BACKUP_VERSION,
  exportPreferencesJson,
  loadPreferences,
  parseImportedPreferencesEnvelope,
  parseImportedPreferencesJson,
  replaceAllPreferences,
  sanitizePreferences,
  savePreferencesPatch,
} from '../src/core/preferences.ts';

function withMockLocalStorage(fn) {
  const store = new Map();
  const mockStorage = {
    getItem: (k) => (store.has(k) ? store.get(k) : null),
    setItem: (k, v) => {
      store.set(String(k), String(v));
    },
    removeItem: (k) => {
      store.delete(String(k));
    },
    clear: () => {
      store.clear();
    },
  };
  const prevStorage = globalThis.localStorage;
  const prevWindow = globalThis.window;
  globalThis.localStorage = mockStorage;
  globalThis.window = { localStorage: mockStorage };
  try {
    return fn(store);
  } finally {
    if (prevStorage === undefined) {
      delete globalThis.localStorage;
    } else {
      globalThis.localStorage = prevStorage;
    }
    if (prevWindow === undefined) {
      delete globalThis.window;
    } else {
      globalThis.window = prevWindow;
    }
  }
}

function buildAllNonDefaultParkingPrefs() {
  return {
    darkMode: true,
    themeMode: 'dark',
    amoledBlack: true,
    language: 'pt',
    unitSystem: 'imperial',
    backExitBehavior: 'confirmDialog',
    keepScreenOnMode: 'charging',
    autoDimSeconds: 60,
    preferredNavApp: 'waze',
    ttsSpeechRate: 1.25,
    ttsVoiceName: 'Google Português',
    ttsAudioDucking: false,
    ttsAudioChannel: 'alarm',
    wifiOnlyHeavyDownloads: true,
    cacheMaxMb: 250,
    stayHours: 5,
    remEnabled: false,
    remLeadMin: 45,
    escalatedReminders: false,
    secondaryLeadMin: 10,
    nightBeforeAlertEnabled: true,
    nightBeforeAlertHour: 22,
    nightQuietModeEnabled: true,
    nightQuietStartHour: 22,
    nightQuietEndHour: 7,
    snoozeMinutes: 15,
    pauseMusicOnAlarm: false,
    duringCallBehavior: 'softInEar',
    btCarDisconnectReminder: true,
    btCarDeviceName: 'Honda Fit BT',
    promptParkingNotePhoto: true,
    autoOfferCalendarIcs: true,
    alertProfile: 'intense',
    alertProfiles: {
      soft: {
        alarmTone: 'chime',
        alarmVolume: 0.4,
        fadeInSeconds: 20,
        vibrationPattern: 'gentle',
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: false,
      },
      medium: {
        alarmTone: 'bell',
        alarmVolume: 0.7,
        fadeInSeconds: 10,
        vibrationPattern: 'rapidPulses',
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: true,
      },
      intense: {
        alarmTone: 'urgent',
        alarmVolume: 0.95,
        fadeInSeconds: 5,
        vibrationPattern: 'intense',
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: true,
      },
    },
    alarmTone: 'urgent',
    alarmToneUri: 'content://media/internal/audio/media/42',
    alarmToneLabel: 'Sirena Urbana',
    alarmVolume: 0.95,
    fadeInSeconds: 5,
    vibrationPattern: 'intense',
    vibrationOnly: false,
    ttsAlerts: true,
    confirmFinishSession: false,
    mapView: { lng: -58.42, lat: -34.59, zoom: 16 },
    nearbyEnabled: true,
    nearbyRadiusMeters: 600,
    nearbyAnchor: 'gps',
    vehicleProfile: 'moto',
    applyVehicleProfileToMap: true,
    preferFreeOverMetered: false,
    avoidNightCrimeZones: true,
    weatherRainAlertEnabled: true,
    weatherRainMinMm: 10,
    weatherWindAlertEnabled: true,
    weatherWindMinKmh: 55,
    blinkayBudgetAlertEnabled: true,
    blinkayMaxBudgetArs: 4500,
    residentMibaEnabled: true,
    residentMibaLat: -34.5917,
    residentMibaLng: -58.4027,
    residentMibaLabel: 'Recoleta Casa',
    coordinateFormat: 'dms',
    mapOrientation: 'headingUp',
    saveSearchHistory: true,
    visibleLayerChips: ['veredas', 'garages'],
    layerChipOrder: ['garages', 'veredas'],
    layerChipsVersion: 4,
    uiScale: 'xlarge',
    highContrast: true,
    colorblindFriendly: true,
    highlightSelectedElement: false,
    reducedMotion: true,
    hapticAlerts: true,
    soundAlerts: true,
    offlineMode: true,
  };
}

test('GPS_Parking Web: local persistence round-trips 100% of StoredPreferences fields and clears optional fields', () => {
  withMockLocalStorage(() => {
    const full = buildAllNonDefaultParkingPrefs();
    const saved = replaceAllPreferences(full);
    const reloaded = loadPreferences();

    for (const [key, expected] of Object.entries(full)) {
      if (key === 'layerChipOrder') {
        assert.equal(reloaded.layerChipOrder?.[0], 'garages');
        assert.equal(reloaded.layerChipOrder?.[1], 'veredas');
        continue;
      }
      assert.deepEqual(
        reloaded[key],
        expected,
        `StoredPreferences.${key} did not survive local round-trip`
      );
      assert.deepEqual(saved[key], expected);
    }

    // Hiding v2/v3/v4 chips stays hidden because layerChipsVersion === 4 is preserved.
    assert.deepEqual(reloaded.visibleLayerChips, ['veredas', 'garages']);
    assert.equal(reloaded.layerChipsVersion, 4);

    // Clearing optional fields via patch works cleanly (including btCarDeviceName).
    savePreferencesPatch({
      clearBtCarDeviceName: true,
      clearAlarmToneUri: true,
      clearTtsVoiceName: true,
      clearResidentMiba: true,
    });
    const afterClear = loadPreferences();
    assert.equal(afterClear.btCarDeviceName, undefined);
    assert.equal(afterClear.alarmToneUri, undefined);
    assert.equal(afterClear.alarmToneLabel, undefined);
    assert.equal(afterClear.ttsVoiceName, undefined);
    assert.equal(afterClear.residentMibaLat, undefined);
    assert.equal(afterClear.residentMibaLng, undefined);
    assert.equal(afterClear.residentMibaLabel, undefined);
  });
});

test('GPS_Parking Web: unified backup export is compact (< 16 KB for cloud), strips web-audio URI, and preserves layerChipsVersion', () => {
  const full = {
    ...buildAllNonDefaultParkingPrefs(),
    alarmToneUri: 'web-audio://local-mp3-123',
    alarmToneLabel: 'Canción Local.mp3',
  };

  const prettyJson = exportPreferencesJson(full);
  const compactJson = exportPreferencesJson(full, { compact: true });
  const compactBytes = new TextEncoder().encode(compactJson).length;
  assert.ok(
    compactBytes < 16384,
    `Compact cloud JSON must fit well inside Firestore 16 KB rule, got ${compactBytes} bytes`
  );

  const parsedRaw = JSON.parse(prettyJson);
  assert.equal(parsedRaw.schema, BAQUIA_ECOSYSTEM_BACKUP_SCHEMA);
  assert.equal(parsedRaw.schemaVersion, BAQUIA_ECOSYSTEM_BACKUP_VERSION);
  assert.equal(parsedRaw.sourceApp, 'parking');
  assert.equal(typeof parsedRaw.shared, 'object');
  assert.equal(typeof parsedRaw.apps?.parking, 'object');
  assert.equal(parsedRaw.preferences.layerChipsVersion, 4);
  assert.equal(parsedRaw.preferences.alarmToneUri, undefined);
  assert.equal(parsedRaw.shared.alarmToneUri, undefined);

  const env = parseImportedPreferencesEnvelope(compactJson);
  assert.equal(env.sourceApp, 'parking');
  assert.equal(env.isFullParkingBackup, true);
  assert.equal(env.preferences.layerChipsVersion, 4);
  assert.deepEqual(env.preferences.visibleLayerChips, ['veredas', 'garages']);
  assert.equal(env.preferences.btCarDeviceName, 'Honda Fit BT');
  assert.equal(env.preferences.alarmToneUri, undefined);
});

test('GPS_Parking Web: imports unified GPS_Alarm and GPS_Radar backups taking only applicable settings', () => {
  // 1. Unified backup exported by Baquía Alarma
  const alarmUnifiedJson = JSON.stringify({
    schema: BAQUIA_ECOSYSTEM_BACKUP_SCHEMA,
    schemaVersion: 1,
    sourceApp: 'alarm',
    exportedAt: '2027-01-02T00:00:00Z',
    shared: {
      themeMode: 'dark',
      amoledBlack: true,
      language: 'en',
      unitSystem: 'imperial',
      coordinateFormat: 'dms',
      mapOrientation: 'headingUp',
      preferredNavApp: 'organic_maps',
      keepScreenOnMode: 'always',
      autoDimSeconds: 120,
      backExitBehavior: 'confirmDialog',
      wifiOnlyHeavyDownloads: true,
      cacheMaxMb: 500,
      alertProfile: 'intense',
      alarmVolume: 0.9,
      fadeInSeconds: 10,
      vibrationPattern: 'continuous',
      vibrationOnly: false,
      hapticAlerts: true,
      soundAlerts: true,
      ttsAlerts: true,
      ttsSpeechRate: 1.15,
      ttsVoiceName: 'en-US-standard',
      ttsAudioDucking: false,
      ttsAudioChannel: 'alarm',
      pauseMusicOnAlarm: false,
      duringCallBehavior: 'normal',
      alarmToneUri: 'content://settings/system/alarm_alert',
      alarmToneLabel: 'Morning Bell',
    },
    apps: {
      alarm: {
        schemaVersion: 1,
        settings: { dismissMethod: 'mathChallenge', advancedAlarmMode: true },
      },
    },
  });

  const fromAlarm = parseImportedPreferencesEnvelope(alarmUnifiedJson);
  assert.equal(fromAlarm.sourceApp, 'alarm');
  assert.equal(fromAlarm.isFullParkingBackup, false);
  assert.equal(fromAlarm.preferences.themeMode, 'dark');
  assert.equal(fromAlarm.preferences.darkMode, true);
  assert.equal(fromAlarm.preferences.amoledBlack, true);
  assert.equal(fromAlarm.preferences.language, 'en');
  assert.equal(fromAlarm.preferences.unitSystem, 'imperial');
  assert.equal(fromAlarm.preferences.coordinateFormat, 'dms');
  assert.equal(fromAlarm.preferences.mapOrientation, 'headingUp');
  assert.equal(fromAlarm.preferences.preferredNavApp, 'organic_maps');
  assert.equal(fromAlarm.preferences.keepScreenOnMode, 'always');
  assert.equal(fromAlarm.preferences.autoDimSeconds, 120);
  assert.equal(fromAlarm.preferences.backExitBehavior, 'confirmDialog');
  assert.equal(fromAlarm.preferences.wifiOnlyHeavyDownloads, true);
  assert.equal(fromAlarm.preferences.cacheMaxMb, 500);
  assert.equal(fromAlarm.preferences.alertProfile, 'intense');
  assert.equal(fromAlarm.preferences.alarmVolume, 0.9);
  assert.equal(fromAlarm.preferences.fadeInSeconds, 10);
  assert.equal(fromAlarm.preferences.vibrationPattern, 'continuous');
  assert.equal(fromAlarm.preferences.ttsAlerts, true);
  assert.equal(fromAlarm.preferences.ttsSpeechRate, 1.15);
  assert.equal(fromAlarm.preferences.ttsVoiceName, 'en-US-standard');
  assert.equal(fromAlarm.preferences.ttsAudioDucking, false);
  assert.equal(fromAlarm.preferences.ttsAudioChannel, 'alarm');
  assert.equal(fromAlarm.preferences.pauseMusicOnAlarm, false);
  assert.equal(fromAlarm.preferences.duringCallBehavior, 'normal');
  assert.equal(fromAlarm.preferences.alarmToneUri, 'content://settings/system/alarm_alert');
  assert.equal(fromAlarm.preferences.alarmToneLabel, 'Morning Bell');
  // Parking-only fields remain undefined (so merge keeps user's existing Parking settings)
  assert.equal(fromAlarm.preferences.stayHours, undefined);
  assert.equal(fromAlarm.preferences.residentMibaEnabled, undefined);

  // 2. Unified backup exported by Baquía Radar
  const radarUnifiedJson = JSON.stringify({
    schema: BAQUIA_ECOSYSTEM_BACKUP_SCHEMA,
    schemaVersion: 1,
    sourceApp: 'radar',
    exportedAt: '2027-01-02T00:00:00Z',
    shared: {
      themeMode: 'light',
      language: 'pt',
      unitSystem: 'metric',
      preferredNavApp: 'waze',
      keepScreenOnMode: 'charging',
      autoDimSeconds: 30,
      backExitBehavior: 'instant',
      wifiOnlyHeavyDownloads: true,
      cacheMaxMb: 250,
      alertProfile: 'soft',
      ttsAlerts: false,
      ttsSpeechRate: 0.9,
      ttsVoiceName: 'pt-BR-voice',
      ttsAudioDucking: true,
      ttsAudioChannel: 'navigation',
      hapticAlerts: false,
      soundAlerts: true,
      nightQuietModeEnabled: true,
      nightQuietStartHour: 22,
      nightQuietEndHour: 6,
      btCarDeviceName: 'VW Gol BT',
      vehicleProfile: 'moto',
      uiScale: 'large',
      highContrast: true,
      colorblindFriendly: true,
      reducedMotion: true,
      offlineMode: true,
    },
    apps: {
      radar: {
        settings: { speedToleranceKmh: 7, motoMode: true },
      },
    },
  });

  const fromRadar = parseImportedPreferencesEnvelope(radarUnifiedJson);
  assert.equal(fromRadar.sourceApp, 'radar');
  assert.equal(fromRadar.isFullParkingBackup, false);
  assert.equal(fromRadar.preferences.themeMode, 'light');
  assert.equal(fromRadar.preferences.darkMode, false);
  assert.equal(fromRadar.preferences.language, 'pt');
  assert.equal(fromRadar.preferences.preferredNavApp, 'waze');
  assert.equal(fromRadar.preferences.keepScreenOnMode, 'charging');
  assert.equal(fromRadar.preferences.autoDimSeconds, 30);
  assert.equal(fromRadar.preferences.backExitBehavior, 'instant');
  assert.equal(fromRadar.preferences.alertProfile, 'soft');
  assert.equal(fromRadar.preferences.vibrationPattern, 'off');
  assert.equal(fromRadar.preferences.nightQuietModeEnabled, true);
  assert.equal(fromRadar.preferences.nightQuietStartHour, 22);
  assert.equal(fromRadar.preferences.nightQuietEndHour, 6);
  assert.equal(fromRadar.preferences.btCarDeviceName, 'VW Gol BT');
  assert.equal(fromRadar.preferences.vehicleProfile, 'moto');
  assert.equal(fromRadar.preferences.uiScale, 'large');
  assert.equal(fromRadar.preferences.highContrast, true);
  assert.equal(fromRadar.preferences.colorblindFriendly, true);
  assert.equal(fromRadar.preferences.reducedMotion, true);
  assert.equal(fromRadar.preferences.offlineMode, true);

  // 3. Legacy backups from all 3 apps still import cleanly
  const legacyRadar = parseImportedPreferencesJson(
    JSON.stringify({
      schema: 'baquia-radar-config-v1',
      settings: {
        themeMode: 'dark',
        language: 'en',
        unitSystem: 'imperial',
        vehicleProfile: 'truck',
        voiceAlertsEnabled: true,
        beepAlertsEnabled: false,
        hapticAlerts: true,
      },
    })
  );
  assert.equal(legacyRadar.language, 'en');
  assert.equal(legacyRadar.unitSystem, 'imperial');
  assert.equal(legacyRadar.vehicleProfile, 'utility');
  assert.equal(legacyRadar.ttsAlerts, true);
  assert.equal(legacyRadar.soundAlerts, false);

  const legacyAlarm = parseImportedPreferencesJson(
    JSON.stringify({
      schemaVersion: 1,
      settings: {
        themePreference: 'dark',
        languagePreference: 'pt',
        alarmProfile: 'soft',
        ttsEnabled: true,
        preferredNavApp: 'googleMaps',
        mapOrientationMode: 'manualLocked',
      },
      presets: [],
    })
  );
  assert.equal(legacyAlarm.themeMode, 'dark');
  assert.equal(legacyAlarm.language, 'pt');
  assert.equal(legacyAlarm.alertProfile, 'soft');
  assert.equal(legacyAlarm.ttsAlerts, true);
  assert.equal(legacyAlarm.preferredNavApp, 'google_maps');
  assert.equal(legacyAlarm.mapOrientation, 'northUp');
});

test('GPS_Parking Web: sanitizePreferences normalizes invalid/foreign inputs safely', () => {
  const s = sanitizePreferences({
    layerChipsVersion: 99,
    cacheMaxMb: 123,
    autoDimSeconds: 45,
    keepScreenOnMode: 'invalid_mode',
  });
  assert.equal(s.layerChipsVersion, undefined);
  assert.equal(s.cacheMaxMb, 100); // snaps to nearest valid bucket (50|100|150|250|500)
  assert.equal(s.autoDimSeconds, 0); // invalid values fall back cleanly to 0
  assert.equal(s.keepScreenOnMode, undefined);
});
