import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/data/preferences_repository.dart';
import 'package:gps_parking/domain/models/parking_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

StoredPreferences _buildAllNonDefaultParkingPrefs() {
  return const StoredPreferences(
    darkMode: true,
    themeMode: ThemeModePref.dark,
    amoledBlack: true,
    language: AppLanguagePreference.pt,
    unitSystem: UnitSystem.imperial,
    backExitBehavior: BackExitBehavior.confirmDialog,
    keepScreenOnMode: KeepScreenOnMode.charging,
    autoDimSeconds: 60,
    preferredNavApp: PreferredNavApp.waze,
    ttsSpeechRate: 1.25,
    ttsVoiceName: 'Google Português',
    ttsAudioDucking: false,
    ttsAudioChannel: TtsAudioChannel.alarm,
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
    duringCallBehavior: DuringCallBehavior.softInEar,
    btCarDisconnectReminder: true,
    btCarDeviceName: 'Honda Fit BT',
    promptParkingNotePhoto: true,
    autoOfferCalendarIcs: true,
    alertProfile: AlertProfile.intense,
    alertProfiles: <AlertProfile, AlertProfileConfig>{
      AlertProfile.soft: AlertProfileConfig(
        alarmTone: AlarmTone.chime,
        alarmVolume: 0.4,
        fadeInSeconds: 20,
        vibrationPattern: VibrationPattern.gentle,
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: false,
      ),
      AlertProfile.medium: AlertProfileConfig(
        alarmTone: AlarmTone.bell,
        alarmVolume: 0.7,
        fadeInSeconds: 10,
        vibrationPattern: VibrationPattern.rapidPulses,
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: true,
      ),
      AlertProfile.intense: AlertProfileConfig(
        alarmTone: AlarmTone.urgent,
        alarmVolume: 0.95,
        fadeInSeconds: 5,
        vibrationPattern: VibrationPattern.intense,
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: true,
      ),
    },
    alarmTone: AlarmTone.urgent,
    alarmToneUri: 'content://media/internal/audio/media/42',
    alarmToneLabel: 'Sirena Urbana',
    alarmVolume: 0.95,
    fadeInSeconds: 5,
    vibrationPattern: VibrationPattern.intense,
    vibrationOnly: false,
    ttsAlerts: true,
    confirmFinishSession: false,
    mapView: MapViewport(lng: -58.42, lat: -34.59, zoom: 16),
    nearbyEnabled: true,
    nearbyRadiusMeters: 600,
    nearbyAnchor: NearbyAnchorMode.gps,
    vehicleProfile: VehicleProfile.moto,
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
    coordinateFormat: CoordinateFormat.dms,
    mapOrientation: MapOrientation.headingUp,
    saveSearchHistory: true,
    visibleLayerChips: <LayerChipKey>[
      LayerChipKey.veredas,
      LayerChipKey.garages,
    ],
    layerChipOrder: <LayerChipKey>[
      LayerChipKey.garages,
      LayerChipKey.veredas,
    ],
    layerChipsVersion: 4,
    uiScale: UiScale.xlarge,
    highContrast: true,
    colorblindFriendly: true,
    highlightSelectedElement: false,
    reducedMotion: true,
    hapticAlerts: true,
    soundAlerts: true,
    offlineMode: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GPS_Parking Mobile: local SharedPreferences round-trips 100% of fields and clears optional fields', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final repo = await PreferencesRepository.open();
    final full = _buildAllNonDefaultParkingPrefs();

    await repo.replaceAll(full);
    final loaded = repo.load();

    expect(loaded.darkMode, isTrue);
    expect(loaded.themeMode, ThemeModePref.dark);
    expect(loaded.amoledBlack, isTrue);
    expect(loaded.language, AppLanguagePreference.pt);
    expect(loaded.unitSystem, UnitSystem.imperial);
    expect(loaded.backExitBehavior, BackExitBehavior.confirmDialog);
    expect(loaded.keepScreenOnMode, KeepScreenOnMode.charging);
    expect(loaded.autoDimSeconds, 60);
    expect(loaded.preferredNavApp, PreferredNavApp.waze);
    expect(loaded.ttsSpeechRate, 1.25);
    expect(loaded.ttsVoiceName, 'Google Português');
    expect(loaded.ttsAudioDucking, isFalse);
    expect(loaded.ttsAudioChannel, TtsAudioChannel.alarm);
    expect(loaded.wifiOnlyHeavyDownloads, isTrue);
    expect(loaded.cacheMaxMb, 250);
    expect(loaded.stayHours, 5);
    expect(loaded.remEnabled, isFalse);
    expect(loaded.remLeadMin, 45);
    expect(loaded.escalatedReminders, isFalse);
    expect(loaded.secondaryLeadMin, 10);
    expect(loaded.nightBeforeAlertEnabled, isTrue);
    expect(loaded.nightBeforeAlertHour, 22);
    expect(loaded.nightQuietModeEnabled, isTrue);
    expect(loaded.nightQuietStartHour, 22);
    expect(loaded.nightQuietEndHour, 7);
    expect(loaded.snoozeMinutes, 15);
    expect(loaded.pauseMusicOnAlarm, isFalse);
    expect(loaded.duringCallBehavior, DuringCallBehavior.softInEar);
    expect(loaded.btCarDisconnectReminder, isTrue);
    expect(loaded.btCarDeviceName, 'Honda Fit BT');
    expect(loaded.promptParkingNotePhoto, isTrue);
    expect(loaded.autoOfferCalendarIcs, isTrue);
    expect(loaded.alertProfile, AlertProfile.intense);
    expect(loaded.alertProfiles?[AlertProfile.soft]?.alarmVolume, 0.4);
    expect(loaded.alertProfiles?[AlertProfile.medium]?.alarmTone, AlarmTone.bell);
    expect(loaded.alertProfiles?[AlertProfile.intense]?.fadeInSeconds, 5);
    expect(loaded.alarmTone, AlarmTone.urgent);
    expect(loaded.alarmToneUri, 'content://media/internal/audio/media/42');
    expect(loaded.alarmToneLabel, 'Sirena Urbana');
    expect(loaded.alarmVolume, 0.95);
    expect(loaded.fadeInSeconds, 5);
    expect(loaded.vibrationPattern, VibrationPattern.intense);
    expect(loaded.vibrationOnly, isFalse);
    expect(loaded.ttsAlerts, isTrue);
    expect(loaded.confirmFinishSession, isFalse);
    expect(loaded.mapView, const MapViewport(lng: -58.42, lat: -34.59, zoom: 16));
    expect(loaded.nearbyEnabled, isTrue);
    expect(loaded.nearbyRadiusMeters, 600);
    expect(loaded.nearbyAnchor, NearbyAnchorMode.gps);
    expect(loaded.vehicleProfile, VehicleProfile.moto);
    expect(loaded.applyVehicleProfileToMap, isTrue);
    expect(loaded.preferFreeOverMetered, isFalse);
    expect(loaded.avoidNightCrimeZones, isTrue);
    expect(loaded.weatherRainAlertEnabled, isTrue);
    expect(loaded.weatherRainMinMm, 10);
    expect(loaded.weatherWindAlertEnabled, isTrue);
    expect(loaded.weatherWindMinKmh, 55);
    expect(loaded.blinkayBudgetAlertEnabled, isTrue);
    expect(loaded.blinkayMaxBudgetArs, 4500);
    expect(loaded.residentMibaEnabled, isTrue);
    expect(loaded.residentMibaLat, -34.5917);
    expect(loaded.residentMibaLng, -58.4027);
    expect(loaded.residentMibaLabel, 'Recoleta Casa');
    expect(loaded.coordinateFormat, CoordinateFormat.dms);
    expect(loaded.mapOrientation, MapOrientation.headingUp);
    expect(loaded.saveSearchHistory, isTrue);
    expect(loaded.visibleLayerChips, <LayerChipKey>[
      LayerChipKey.veredas,
      LayerChipKey.garages,
    ]);
    expect(loaded.layerChipOrder?.take(2).toList(), <LayerChipKey>[
      LayerChipKey.garages,
      LayerChipKey.veredas,
    ]);
    expect(loaded.layerChipsVersion, 4);
    expect(loaded.uiScale, UiScale.xlarge);
    expect(loaded.highContrast, isTrue);
    expect(loaded.colorblindFriendly, isTrue);
    expect(loaded.highlightSelectedElement, isFalse);
    expect(loaded.reducedMotion, isTrue);
    expect(loaded.hapticAlerts, isTrue);
    expect(loaded.soundAlerts, isTrue);
    expect(loaded.offlineMode, isTrue);

    // Clearing optional fields persists cleanly
    await repo.savePatch(
      const StoredPreferences(),
      clearBtCarDeviceName: true,
      clearAlarmToneUri: true,
      clearTtsVoiceName: true,
      clearResidentMiba: true,
    );
    final cleared = repo.load();
    expect(cleared.btCarDeviceName, isNull);
    expect(cleared.alarmToneUri, isNull);
    expect(cleared.alarmToneLabel, isNull);
    expect(cleared.ttsVoiceName, isNull);
    expect(cleared.residentMibaLat, isNull);
    expect(cleared.residentMibaLng, isNull);
    expect(cleared.residentMibaLabel, isNull);
  });

  test('GPS_Parking Mobile: compact cloud export fits < 16 KB, strips web-audio URI, and preserves layerChipsVersion', () {
    final withWebUri = _buildAllNonDefaultParkingPrefs().merge(
      const StoredPreferences(
        alarmToneUri: 'web-audio://blob-999',
        alarmToneLabel: 'Local.mp3',
      ),
    );
    final compactJson = exportPreferencesJson(withWebUri, compact: true);
    final bytes = utf8.encode(compactJson).length;
    expect(bytes, lessThan(16384));

    final decoded = jsonDecode(compactJson) as Map<String, dynamic>;
    expect(decoded['schema'], baquiaEcosystemBackupSchema);
    expect(decoded['schemaVersion'], baquiaEcosystemBackupVersion);
    expect(decoded['sourceApp'], 'parking');
    expect((decoded['preferences'] as Map)['layerChipsVersion'], 4);
    expect((decoded['preferences'] as Map)['alarmToneUri'], isNull);

    final envelope = parseImportedPreferencesEnvelope(compactJson);
    expect(envelope.sourceApp, BaquiaBackupSourceApp.parking);
    expect(envelope.isFullParkingBackup, isTrue);
    expect(envelope.preferences.layerChipsVersion, 4);
    expect(envelope.preferences.btCarDeviceName, 'Honda Fit BT');
    expect(envelope.preferences.alarmToneUri, isNull);
  });

  test('GPS_Parking Mobile: imports unified Alarm and Radar backups and legacy formats cleanly', () {
    final alarmBackup = jsonEncode(<String, dynamic>{
      'schema': baquiaEcosystemBackupSchema,
      'schemaVersion': 1,
      'sourceApp': 'alarm',
      'shared': <String, dynamic>{
        'themeMode': 'dark',
        'amoledBlack': true,
        'language': 'en',
        'unitSystem': 'imperial',
        'coordinateFormat': 'dms',
        'mapOrientation': 'headingUp',
        'preferredNavApp': 'organic_maps',
        'keepScreenOnMode': 'always',
        'autoDimSeconds': 120,
        'backExitBehavior': 'confirmDialog',
        'wifiOnlyHeavyDownloads': true,
        'cacheMaxMb': 500,
        'alertProfile': 'intense',
        'alarmVolume': 0.9,
        'fadeInSeconds': 10,
        'vibrationPattern': 'continuous',
        'vibrationOnly': false,
        'hapticAlerts': true,
        'soundAlerts': true,
        'ttsAlerts': true,
        'ttsSpeechRate': 1.15,
        'ttsVoiceName': 'en-US-voice',
        'ttsAudioDucking': false,
        'ttsAudioChannel': 'alarm',
        'pauseMusicOnAlarm': false,
        'duringCallBehavior': 'normal',
        'alarmToneUri': 'content://settings/system/alarm_alert',
        'alarmToneLabel': 'Morning Bell',
      },
      'apps': <String, dynamic>{
        'alarm': <String, dynamic>{
          'settings': <String, dynamic>{'dismissMethod': 'mathChallenge'},
        },
      },
    });

    final fromAlarm = parseImportedPreferencesEnvelope(alarmBackup);
    expect(fromAlarm.sourceApp, BaquiaBackupSourceApp.alarm);
    expect(fromAlarm.isFullParkingBackup, isFalse);
    expect(fromAlarm.preferences.themeMode, ThemeModePref.dark);
    expect(fromAlarm.preferences.amoledBlack, isTrue);
    expect(fromAlarm.preferences.language, AppLanguagePreference.en);
    expect(fromAlarm.preferences.unitSystem, UnitSystem.imperial);
    expect(fromAlarm.preferences.coordinateFormat, CoordinateFormat.dms);
    expect(fromAlarm.preferences.mapOrientation, MapOrientation.headingUp);
    expect(fromAlarm.preferences.preferredNavApp, PreferredNavApp.organicMaps);
    expect(fromAlarm.preferences.keepScreenOnMode, KeepScreenOnMode.always);
    expect(fromAlarm.preferences.autoDimSeconds, 120);
    expect(fromAlarm.preferences.backExitBehavior, BackExitBehavior.confirmDialog);
    expect(fromAlarm.preferences.wifiOnlyHeavyDownloads, isTrue);
    expect(fromAlarm.preferences.cacheMaxMb, 500);
    expect(fromAlarm.preferences.alertProfile, AlertProfile.intense);
    expect(fromAlarm.preferences.alarmVolume, 0.9);
    expect(fromAlarm.preferences.fadeInSeconds, 10);
    expect(fromAlarm.preferences.vibrationPattern, VibrationPattern.continuous);
    expect(fromAlarm.preferences.ttsAlerts, isTrue);
    expect(fromAlarm.preferences.ttsSpeechRate, 1.15);
    expect(fromAlarm.preferences.ttsVoiceName, 'en-US-voice');
    expect(fromAlarm.preferences.ttsAudioDucking, isFalse);
    expect(fromAlarm.preferences.ttsAudioChannel, TtsAudioChannel.alarm);
    expect(fromAlarm.preferences.pauseMusicOnAlarm, isFalse);
    expect(fromAlarm.preferences.duringCallBehavior, DuringCallBehavior.normal);
    expect(
      fromAlarm.preferences.alarmToneUri,
      'content://settings/system/alarm_alert',
    );
    expect(fromAlarm.preferences.alarmToneLabel, 'Morning Bell');
    expect(fromAlarm.preferences.stayHours, isNull);

    final radarBackup = jsonEncode(<String, dynamic>{
      'schema': baquiaEcosystemBackupSchema,
      'schemaVersion': 1,
      'sourceApp': 'radar',
      'shared': <String, dynamic>{
        'themeMode': 'light',
        'language': 'pt',
        'unitSystem': 'metric',
        'preferredNavApp': 'waze',
        'keepScreenOnMode': 'charging',
        'autoDimSeconds': 30,
        'backExitBehavior': 'instant',
        'alertProfile': 'soft',
        'hapticAlerts': false,
        'soundAlerts': true,
        'ttsAlerts': false,
        'nightQuietModeEnabled': true,
        'nightQuietStartHour': 22,
        'nightQuietEndHour': 6,
        'btCarDeviceName': 'VW Gol BT',
        'vehicleProfile': 'moto',
        'offlineMode': true,
      },
      'apps': <String, dynamic>{
        'radar': <String, dynamic>{
          'settings': <String, dynamic>{'speedToleranceKmh': 7},
        },
      },
    });

    final fromRadar = parseImportedPreferencesEnvelope(radarBackup);
    expect(fromRadar.sourceApp, BaquiaBackupSourceApp.radar);
    expect(fromRadar.isFullParkingBackup, isFalse);
    expect(fromRadar.preferences.themeMode, ThemeModePref.light);
    expect(fromRadar.preferences.darkMode, isFalse);
    expect(fromRadar.preferences.language, AppLanguagePreference.pt);
    expect(fromRadar.preferences.preferredNavApp, PreferredNavApp.waze);
    expect(fromRadar.preferences.alertProfile, AlertProfile.soft);
    expect(fromRadar.preferences.vibrationPattern, VibrationPattern.off);
    expect(fromRadar.preferences.nightQuietModeEnabled, isTrue);
    expect(fromRadar.preferences.btCarDeviceName, 'VW Gol BT');
    expect(fromRadar.preferences.vehicleProfile, VehicleProfile.moto);
    expect(fromRadar.preferences.offlineMode, isTrue);
  });
}
