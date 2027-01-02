import assert from 'node:assert/strict';
import test from 'node:test';

import {
  artDateTimeToEpochMs,
  computeSessionAlarmTarget,
  evaluateVeredaWindow,
} from '../src/core/parkingRules.ts';
import {
  applyAlertProfile,
  defaultAlertProfileConfig,
  exportPreferencesJson,
  isAlertProfileCustomized,
  parseImportedPreferencesJson,
  resetAlertProfiles,
  resolveAlertProfiles,
  saveAlertProfileConfig,
} from '../src/core/preferences.ts';
import { formatRouteDistance } from '../src/core/routing.ts';

test('Alarm Matrix — All 3 profiles (soft, medium, intense) defaults, independent edits, switches & resets', () => {
  // 1. Verify factory defaults across all 3 profiles
  const defaults = resolveAlertProfiles(undefined);
  assert.deepEqual(defaults.soft, {
    alarmTone: 'chime',
    alarmVolume: 0.6,
    fadeInSeconds: 15,
    vibrationPattern: 'gentle',
    vibrationOnly: false,
    soundAlerts: true,
    hapticAlerts: true,
    ttsAlerts: false,
  });
  assert.deepEqual(defaults.medium, {
    alarmTone: 'default',
    alarmVolume: 0.85,
    fadeInSeconds: 5,
    vibrationPattern: 'rapidPulses',
    vibrationOnly: false,
    soundAlerts: true,
    hapticAlerts: true,
    ttsAlerts: false,
  });
  assert.deepEqual(defaults.intense, {
    alarmTone: 'urgent',
    alarmVolume: 1.0,
    fadeInSeconds: 0,
    vibrationPattern: 'intense',
    vibrationOnly: false,
    soundAlerts: true,
    hapticAlerts: true,
    ttsAlerts: true,
  });

  // 2. Customize all 3 profiles independently
  let state = {
    alertProfile: 'soft',
    alertProfiles: defaults,
    ...defaults.soft,
  };
  state = {
    ...state,
    ...saveAlertProfileConfig(state, {
      vibrationOnly: true,
      soundAlerts: false,
      alarmVolume: 0.45,
      fadeInSeconds: 25,
    }),
  };

  state = { ...state, ...applyAlertProfile(state, 'medium') };
  state = {
    ...state,
    ...saveAlertProfileConfig(state, {
      alarmTone: 'bell',
      vibrationPattern: 'continuous',
      ttsAlerts: true,
    }),
  };

  state = { ...state, ...applyAlertProfile(state, 'intense') };
  state = { ...state, ...saveAlertProfileConfig(state, { alarmTone: 'chime', vibrationPattern: 'off' }) };

  assert.equal(isAlertProfileCustomized(state.alertProfiles, 'soft'), true);
  assert.equal(isAlertProfileCustomized(state.alertProfiles, 'medium'), true);
  assert.equal(isAlertProfileCustomized(state.alertProfiles, 'intense'), true);

  // 3. Cycle through all 3 profiles -> each recalls its own customized config
  const backSoft = applyAlertProfile(state, 'soft');
  assert.equal(backSoft.vibrationOnly, true);
  assert.equal(backSoft.soundAlerts, false);
  assert.equal(backSoft.alarmVolume, 0.45);
  assert.equal(backSoft.fadeInSeconds, 25);

  const backMedium = applyAlertProfile(state, 'medium');
  assert.equal(backMedium.alarmTone, 'bell');
  assert.equal(backMedium.vibrationPattern, 'continuous');
  assert.equal(backMedium.ttsAlerts, true);

  const backIntense = applyAlertProfile(state, 'intense');
  assert.equal(backIntense.alarmTone, 'chime');
  assert.equal(backIntense.vibrationPattern, 'off');

  // 4. Reset ONLY medium -> soft & intense remain customized
  const resetMed = resetAlertProfiles({ alertProfile: 'medium', alertProfiles: state.alertProfiles }, false);
  assert.deepEqual(resetMed.alertProfiles.medium, defaultAlertProfileConfig('medium'));
  assert.equal(isAlertProfileCustomized(resetMed.alertProfiles, 'medium'), false);
  assert.equal(isAlertProfileCustomized(resetMed.alertProfiles, 'soft'), true);
  assert.equal(isAlertProfileCustomized(resetMed.alertProfiles, 'intense'), true);

  // 5. Reset ALL -> all 3 back to factory defaults
  const resetAll = resetAlertProfiles({ alertProfile: 'intense', alertProfiles: resetMed.alertProfiles }, true);
  assert.equal(isAlertProfileCustomized(resetAll.alertProfiles, 'soft'), false);
  assert.equal(isAlertProfileCustomized(resetAll.alertProfiles, 'medium'), false);
  assert.equal(isAlertProfileCustomized(resetAll.alertProfiles, 'intense'), false);
  assert.equal(resetAll.alarmTone, 'urgent');
  assert.equal(resetAll.alarmVolume, 1.0);
  assert.equal(resetAll.fadeInSeconds, 0);
  assert.equal(resetAll.ttsAlerts, true);
});

test('Alarm Matrix — Mode 1 (Estimated Duration) vs Mode 2 (Fixed Departure & Exact Custom Time) + Editing transitions', () => {
  const holidays = new Map();
  // Monday 2027-01-04 06:00 ART on an Avenue (rule 1: Prohibited Mon-Fri 07:00-21:00)
  const start06 = artDateTimeToEpochMs('2027-01-04', '06:00');
  const evLong = evaluateVeredaWindow(1, start06, 4, holidays, start06, 0);
  assert.equal(evLong.nextChangeMs, artDateTimeToEpochMs('2027-01-04', '07:00'));

  // Mode 1A: Stay ends AFTER rule change -> fires before rule change (06:40)
  const t1a = computeSessionAlarmTarget(
    {
      active: true,
      reminderEnabled: true,
      parkedAtMs: start06,
      stayHours: 4,
      nextChangeMs: evLong.nextChangeMs || 0,
      reminderLeadMin: 20,
      alarmMode: 'auto',
    },
    start06,
  );
  assert.ok(t1a);
  assert.equal(t1a.isRuleChange, true);
  assert.equal(t1a.triggerAtMs, artDateTimeToEpochMs('2027-01-04', '06:40'));

  // Mode 1B: Stay ends BEFORE rule change (05:00 + 1h = 06:00 < 07:00) -> fires before stay end (05:45)
  const start05 = artDateTimeToEpochMs('2027-01-04', '05:00');
  const t1b = computeSessionAlarmTarget(
    {
      active: true,
      reminderEnabled: true,
      parkedAtMs: start05,
      stayHours: 1,
      nextChangeMs: artDateTimeToEpochMs('2027-01-04', '07:00'),
      reminderLeadMin: 15,
      alarmMode: 'auto',
    },
    start05,
  );
  assert.ok(t1b);
  assert.equal(t1b.isRuleChange, false);
  assert.equal(t1b.triggerAtMs, artDateTimeToEpochMs('2027-01-04', '05:45'));

  // Mode 2A: Fixed calendar departure ("Me quedo hasta 18:00") with 25 min lead -> fires 17:35
  const start09 = artDateTimeToEpochMs('2027-01-04', '09:00');
  const depart18 = artDateTimeToEpochMs('2027-01-04', '18:00');
  const t2a = computeSessionAlarmTarget(
    {
      active: true,
      reminderEnabled: true,
      parkedAtMs: start09,
      stayHours: 9,
      nextChangeMs: 0,
      reminderLeadMin: 25,
      plannedEndMs: depart18,
      alarmMode: 'auto',
    },
    start09,
  );
  assert.ok(t2a);
  assert.equal(t2a.isCustomTime, false);
  assert.equal(t2a.eventAtMs, depart18);
  assert.equal(t2a.triggerAtMs, artDateTimeToEpochMs('2027-01-04', '17:35'));

  // Mode 2B: Edit session to exact custom alarm time (17:15) -> fires at exact 17:15
  const exact1715 = artDateTimeToEpochMs('2027-01-04', '17:15');
  const t2b = computeSessionAlarmTarget(
    {
      active: true,
      reminderEnabled: true,
      parkedAtMs: start09,
      stayHours: 9,
      nextChangeMs: artDateTimeToEpochMs('2027-01-04', '10:00'),
      reminderLeadMin: 25,
      plannedEndMs: depart18,
      alarmMode: 'custom_time',
      customAlarmAtMs: exact1715,
    },
    start09,
  );
  assert.ok(t2b);
  assert.equal(t2b.isCustomTime, true);
  assert.equal(t2b.triggerAtMs, exact1715);

  // Edit session to disable alarm -> returns null (no alarm fires)
  const tOff = computeSessionAlarmTarget(
    {
      active: true,
      reminderEnabled: false,
      parkedAtMs: start09,
      stayHours: 9,
      nextChangeMs: 0,
      reminderLeadMin: 25,
      plannedEndMs: depart18,
      alarmMode: 'custom_time',
      customAlarmAtMs: exact1715,
    },
    start09,
  );
  assert.equal(tOff, null);
});

test('Alarm Tones, Quiet Hours, Call Behavior, Snooze & UnitSystem JSON round-trip + imperial distance formatting', () => {
  const exported = exportPreferencesJson({
    unitSystem: 'imperial',
    alarmToneUri: 'content://media/internal/audio/media/99',
    alarmToneLabel: 'Morning Breeze',
    alarmVolume: 0.75,
    fadeInSeconds: 20,
    vibrationPattern: 'continuous',
    pauseMusicOnAlarm: false,
    duringCallBehavior: 'softInEar',
    snoozeMinutes: 15,
    nightQuietModeEnabled: true,
    nightQuietStartHour: 22,
    nightQuietEndHour: 6,
    ttsVoiceName: 'es-ar-x-local',
  });
  const parsed = parseImportedPreferencesJson(exported);
  assert.equal(parsed.unitSystem, 'imperial');
  assert.equal(parsed.alarmToneUri, 'content://media/internal/audio/media/99');
  assert.equal(parsed.alarmToneLabel, 'Morning Breeze');
  assert.equal(parsed.alarmVolume, 0.75);
  assert.equal(parsed.fadeInSeconds, 20);
  assert.equal(parsed.vibrationPattern, 'continuous');
  assert.equal(parsed.pauseMusicOnAlarm, false);
  assert.equal(parsed.duringCallBehavior, 'softInEar');
  assert.equal(parsed.snoozeMinutes, 15);
  assert.equal(parsed.nightQuietModeEnabled, true);
  assert.equal(parsed.nightQuietStartHour, 22);
  assert.equal(parsed.nightQuietEndHour, 6);
  assert.equal(parsed.ttsVoiceName, 'es-ar-x-local');

  assert.equal(formatRouteDistance(420, 'metric'), '420 m');
  assert.equal(formatRouteDistance(1500, 'metric'), '1.5 km');
  assert.equal(formatRouteDistance(100, 'imperial'), '330 ft');
  assert.equal(formatRouteDistance(1609.344, 'imperial'), '1.0 mi');
});
