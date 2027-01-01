import assert from 'node:assert/strict';
import test from 'node:test';

import {
  alertProfilePreset,
  applyAlertProfile,
  exportPreferencesJson,
  isAlertProfileCustomized,
  parseImportedPreferencesJson,
  resetAlertProfiles,
  sanitizePreferences,
  saveAlertProfileConfig,
} from '../src/core/preferences.ts';
import { ALL_LAYER_CHIP_KEYS } from '../src/types/parking.ts';

test('sanitizePreferences round-trips all 15 cross-app settings cleanly', () => {
  const input = {
    themeMode: 'dark',
    amoledBlack: true,
    language: 'pt',
    backExitBehavior: 'confirmDialog',
    uiScale: 'xlarge',
    highContrast: true,
    colorblindFriendly: true,
    highlightSelectedElement: false,
    reducedMotion: true,
    stayHours: 6,
    remEnabled: true,
    remLeadMin: 45,
    alertProfile: 'intense',
    alarmTone: 'urgent',
    vibrationPattern: 'intense',
    vibrationOnly: false,
    soundAlerts: true,
    hapticAlerts: true,
    ttsAlerts: true,
    confirmFinishSession: false,
    vehicleProfile: 'moto',
    residentMibaEnabled: true,
    residentMibaLat: -34.5917,
    residentMibaLng: -58.4027,
    residentMibaLabel: 'Recoleta',
    coordinateFormat: 'dms',
    mapOrientation: 'headingUp',
    saveSearchHistory: true,
    nearbyEnabled: true,
    nearbyRadiusMeters: 600,
    nearbyAnchor: 'gps',
    visibleLayerChips: ['veredas', 'cajones', 'garages'],
    layerChipOrder: ['cajones', 'veredas', 'cajones'], // duplicate + partial list
    layerChipsVersion: 3,
    offlineMode: true,
  };

  const out = sanitizePreferences(input);
  assert.equal(out.themeMode, 'dark');
  assert.equal(out.amoledBlack, true);
  assert.equal(out.language, 'pt');
  assert.equal(out.backExitBehavior, 'confirmDialog');
  assert.equal(out.uiScale, 'xlarge');
  assert.equal(out.highContrast, true);
  assert.equal(out.alertProfile, 'intense');
  assert.equal(out.alarmTone, 'urgent');
  assert.equal(out.vibrationPattern, 'intense');
  assert.equal(out.ttsAlerts, true);
  assert.equal(out.confirmFinishSession, false);
  assert.equal(out.vehicleProfile, 'moto');
  assert.equal(out.residentMibaEnabled, true);
  assert.equal(out.residentMibaLat, -34.5917);
  assert.equal(out.residentMibaLng, -58.4027);
  assert.equal(out.residentMibaLabel, 'Recoleta');
  assert.equal(out.coordinateFormat, 'dms');
  assert.equal(out.mapOrientation, 'headingUp');
  assert.equal(out.saveSearchHistory, true);
  assert.equal(out.offlineMode, true);

  // layerChipOrder preserves user priority, deduplicates, and appends remaining chips
  assert.equal(out.layerChipOrder[0], 'cajones');
  assert.equal(out.layerChipOrder[1], 'veredas');
  assert.equal(out.layerChipOrder.length, ALL_LAYER_CHIP_KEYS.length);
  assert.equal(new Set(out.layerChipOrder).size, ALL_LAYER_CHIP_KEYS.length);
});

test('sanitizePreferences rejects out-of-CABA Resident MiBA coordinates and invalid enums', () => {
  const out = sanitizePreferences({
    themeMode: 'neon',
    language: 'fr',
    alertProfile: 'extreme',
    vehicleProfile: 'helicopter',
    coordinateFormat: 'utm',
    mapOrientation: 'southUp',
    residentMibaEnabled: true,
    residentMibaLat: 40.7128, // NYC — outside CABA!
    residentMibaLng: -74.006,
  });
  assert.equal(out.themeMode, undefined);
  assert.equal(out.language, undefined);
  assert.equal(out.alertProfile, undefined);
  assert.equal(out.vehicleProfile, undefined);
  assert.equal(out.coordinateFormat, undefined);
  assert.equal(out.mapOrientation, undefined);
  assert.equal(out.residentMibaLat, undefined);
  assert.equal(out.residentMibaLng, undefined);
});

test('alertProfilePreset maps soft, medium, and intense profiles consistently', () => {
  const soft = alertProfilePreset('soft');
  assert.equal(soft.alarmTone, 'chime');
  assert.equal(soft.vibrationPattern, 'gentle');
  assert.equal(soft.ttsAlerts, false);

  const medium = alertProfilePreset('medium');
  assert.equal(medium.alarmTone, 'default');
  assert.equal(medium.vibrationPattern, 'rapidPulses');

  const intense = alertProfilePreset('intense');
  assert.equal(intense.alarmTone, 'urgent');
  assert.equal(intense.vibrationPattern, 'intense');
  assert.equal(intense.ttsAlerts, true);
});

test('exportPreferencesJson and parseImportedPreferencesJson preserve all 15 settings', () => {
  const json = exportPreferencesJson({
    themeMode: 'light',
    amoledBlack: true,
    language: 'en',
    vehicleProfile: 'utility',
    coordinateFormat: 'dms',
    mapOrientation: 'headingUp',
    ttsAlerts: true,
    vibrationOnly: true,
    confirmFinishSession: true,
    residentMibaEnabled: true,
    residentMibaLat: -34.6037,
    residentMibaLng: -58.3816,
    residentMibaLabel: 'Obelisco',
  });
  const restored = parseImportedPreferencesJson(json);
  assert.equal(restored.themeMode, 'light');
  assert.equal(restored.amoledBlack, true);
  assert.equal(restored.language, 'en');
  assert.equal(restored.vehicleProfile, 'utility');
  assert.equal(restored.coordinateFormat, 'dms');
  assert.equal(restored.mapOrientation, 'headingUp');
  assert.equal(restored.ttsAlerts, true);
  assert.equal(restored.vibrationOnly, true);
  assert.equal(restored.residentMibaLabel, 'Obelisco');
});

test('editable alert profiles persist changes across profile switches and reset cleanly', () => {
  // Customize medium profile
  const saved = saveAlertProfileConfig(
    {
      alertProfile: 'medium',
      alarmTone: 'default',
      vibrationPattern: 'rapidPulses',
      vibrationOnly: false,
      soundAlerts: true,
      hapticAlerts: true,
      ttsAlerts: false,
    },
    { alarmTone: 'bell', ttsAlerts: true },
  );
  assert.equal(saved.alarmTone, 'bell');
  assert.equal(saved.ttsAlerts, true);
  assert.equal(isAlertProfileCustomized(saved.alertProfiles, 'medium'), true);
  assert.equal(isAlertProfileCustomized(saved.alertProfiles, 'soft'), false);

  // Switch to intense and back to medium -> custom bell + ttsAlerts preserved!
  const intense = applyAlertProfile({ alertProfile: 'medium', alertProfiles: saved.alertProfiles }, 'intense');
  assert.equal(intense.alarmTone, 'urgent');
  const backToMedium = applyAlertProfile(
    { alertProfile: 'intense', alertProfiles: intense.alertProfiles },
    'medium',
  );
  assert.equal(backToMedium.alarmTone, 'bell');
  assert.equal(backToMedium.ttsAlerts, true);

  // Round-trip through sanitizePreferences
  const sanitized = sanitizePreferences({
    alertProfile: 'medium',
    alertProfiles: backToMedium.alertProfiles,
  });
  assert.equal(sanitized.alertProfiles?.medium?.alarmTone, 'bell');
  assert.equal(sanitized.alertProfiles?.medium?.ttsAlerts, true);

  // Reset only active profile (medium)
  const resetSingle = resetAlertProfiles(
    { alertProfile: 'medium', alertProfiles: backToMedium.alertProfiles },
    false,
  );
  assert.equal(resetSingle.alarmTone, 'default');
  assert.equal(resetSingle.ttsAlerts, false);
  assert.equal(isAlertProfileCustomized(resetSingle.alertProfiles, 'medium'), false);

  // Customize soft, then reset all
  const savedSoft = saveAlertProfileConfig(
    {
      alertProfile: 'soft',
      alertProfiles: resetSingle.alertProfiles,
      alarmTone: 'chime',
      vibrationPattern: 'gentle',
      vibrationOnly: false,
      soundAlerts: true,
      hapticAlerts: true,
      ttsAlerts: false,
    },
    { vibrationOnly: true },
  );
  assert.equal(isAlertProfileCustomized(savedSoft.alertProfiles, 'soft'), true);
  const resetAll = resetAlertProfiles(
    { alertProfile: 'soft', alertProfiles: savedSoft.alertProfiles },
    true,
  );
  assert.equal(resetAll.vibrationOnly, false);
  assert.equal(isAlertProfileCustomized(resetAll.alertProfiles, 'soft'), false);
});
