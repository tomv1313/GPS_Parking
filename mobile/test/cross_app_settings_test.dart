import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/data/preferences_repository.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/presentation/widgets/parking_settings_sheet.dart';
import 'package:gps_parking/services/official_clock_service.dart';
import 'package:gps_parking/services/parking_alarm_service.dart';
import 'package:gps_parking/services/parking_cloud_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Cross-App 15 Settings — Preferences & Search History', () {
    test('PreferencesRepository round-trips all 15 settings and deduplicates layerChipOrder', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = await PreferencesRepository.open();

      final saved = await repo.savePatch(
        const StoredPreferences(
          themeMode: ThemeModePref.dark,
          amoledBlack: true,
          language: AppLanguagePreference.pt,
          backExitBehavior: BackExitBehavior.confirmDialog,
          uiScale: UiScale.xlarge,
          highContrast: true,
          alertProfile: AlertProfile.intense,
          alarmTone: AlarmTone.urgent,
          vibrationPattern: VibrationPattern.intense,
          vibrationOnly: false,
          ttsAlerts: true,
          confirmFinishSession: false,
          vehicleProfile: VehicleProfile.moto,
          residentMibaEnabled: true,
          residentMibaLat: -34.5917,
          residentMibaLng: -58.4027,
          residentMibaLabel: 'Recoleta',
          coordinateFormat: CoordinateFormat.dms,
          mapOrientation: MapOrientation.headingUp,
          saveSearchHistory: true,
          layerChipOrder: [LayerChipKey.cajones, LayerChipKey.veredas],
        ),
      );

      final loaded = repo.load();
      expect(loaded.themeMode, ThemeModePref.dark);
      expect(loaded.amoledBlack, isTrue);
      expect(loaded.language, AppLanguagePreference.pt);
      expect(loaded.backExitBehavior, BackExitBehavior.confirmDialog);
      expect(loaded.uiScale, UiScale.xlarge);
      expect(loaded.highContrast, isTrue);
      expect(loaded.alertProfile, AlertProfile.intense);
      expect(loaded.alarmTone, AlarmTone.urgent);
      expect(loaded.vibrationPattern, VibrationPattern.intense);
      expect(loaded.ttsAlerts, isTrue);
      expect(loaded.confirmFinishSession, isFalse);
      expect(loaded.vehicleProfile, VehicleProfile.moto);
      expect(loaded.residentMibaEnabled, isTrue);
      expect(loaded.residentMibaLabel, 'Recoleta');
      expect(loaded.coordinateFormat, CoordinateFormat.dms);
      expect(loaded.mapOrientation, MapOrientation.headingUp);
      expect(loaded.layerChipOrder?.first, LayerChipKey.cajones);
      expect(loaded.layerChipOrder?.length, LayerChipKey.values.length);
      expect(saved.layerChipOrder?.length, isNotNull);

      // JSON export / import preserves all settings
      final jsonText = exportPreferencesJson(loaded);
      final parsed = parseImportedPreferencesJson(jsonText);
      expect(parsed.language, AppLanguagePreference.pt);
      expect(parsed.amoledBlack, isTrue);
      expect(parsed.vehicleProfile, VehicleProfile.moto);
      expect(parsed.coordinateFormat, CoordinateFormat.dms);
      expect(parsed.mapOrientation, MapOrientation.headingUp);
    });

    test('PreferencesRepository search history caps at 12 deduplicated CABA entries and clears cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = await PreferencesRepository.open();

      for (var i = 0; i < 15; i++) {
        await repo.addSearchHistoryEntry(
          label: 'Calle $i',
          lat: -34.59 - (i * 0.001),
          lng: -58.40,
        );
      }
      final list = repo.loadSearchHistory();
      expect(list.length, 12);
      expect(list.first.label, 'Calle 14');

      // Re-adding an existing item promotes it to top without duplicating
      await repo.addSearchHistoryEntry(
        label: 'Calle 5',
        lat: -34.595,
        lng: -58.40,
      );
      final promoted = repo.loadSearchHistory();
      expect(promoted.length, 12);
      expect(promoted.first.label, 'Calle 5');

      await repo.clearSearchHistory();
      expect(repo.loadSearchHistory(), isEmpty);
    });

    test('ParkingCloudService saves and restores userPreferences/{uid} backup over Firestore REST', () async {
      String? savedBody;
      final client = MockClient((req) async {
        if (req.method == 'POST' && req.url.path.endsWith(':commit')) {
          savedBody = req.body;
          return http.Response(jsonEncode({'writeResults': []}), 200);
        }
        if (req.method == 'GET' && req.url.path.contains('/userPreferences/u-123')) {
          return http.Response(
            jsonEncode({
              'fields': {
                'ownerId': {'stringValue': 'u-123'},
                'preferencesJson': {'stringValue': '{"language":"en","amoledBlack":true}'},
                'version': {'integerValue': '1'},
              },
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final futureExp = DateTime.now().millisecondsSinceEpoch + 3600000;
      SharedPreferences.setMockInitialValues({
        ParkingCloudService.authSessionStorageKey: jsonEncode({
          'uid': 'u-123',
          'email': 'driver@example.com',
          'displayName': 'Driver',
          'idToken': 'valid-token',
          'refreshToken': 'refresh-tok',
          'expiresAtMs': futureExp,
        }),
      });
      final svc = ParkingCloudService(
        baseUrl: 'https://gps-parking.example.com',
        httpClient: client,
      );
      await svc.loadSession();

      await svc.savePreferencesBackupToCloud('{"language":"en","amoledBlack":true}');
      expect(savedBody, contains('preferencesJson'));
      expect(savedBody, contains('u-123'));

      final restored = await svc.loadPreferencesBackupFromCloud();
      expect(restored?.preferencesJson, '{"language":"en","amoledBlack":true}');
      expect(restored?.version, 1);
    });
  });

  group('Cross-App 15 Settings — ParkingSettingsScreen UI & i18n', () {
    const stubClock = ClockStatus(
      source: ClockSource.device,
      syncedAtMonotonicMs: 0,
      syncedEpochMs: 0,
      skewMs: 0,
      hasSignificantSkew: false,
    );
    const channel = MethodChannel('ar.com.hqsolutions.estacionar/native');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    testWidgets('supports live accent-insensitive search, PT-BR UI, Test Alarm, and offline CABA contacts', (tester) async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return true;
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ParkingSettingsScreen(
            darkMode: true,
            lang: AppLang.pt,
            prefs: const StoredPreferences(
              language: AppLanguagePreference.pt,
              amoledBlack: true,
            ),
            hasGps: true,
            hasSearchAnchor: false,
            clockStatus: stubClock,
            alarmService: ParkingAlarmService(),
            onApplyPatch: (_) {},
            onImportAll: (_) {},
            onResetDefaults: () async {},
            onSyncClock: () async => stubClock,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Portuguese UI rendered cleanly with all 6 Baquía Hub tiles
      expect(find.text('Configurações · Baquía Estacionar'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-hub-cloud')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-hub-alerts')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-hub-vehicle')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-hub-appearance')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-hub-contacts')), findsOneWidget);
      final aboutTile = find.byKey(const ValueKey('settings-hub-about'));
      await tester.scrollUntilVisible(
        aboutTile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(aboutTile, findsOneWidget);

      // Scroll back up to the search bar and search for "alarme"
      final searchField = find.byKey(const ValueKey('settings-search-input'));
      await tester.scrollUntilVisible(
        searchField,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(searchField, 'alarme');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();

      final testBtn = find.byKey(const ValueKey('settings-test-alarm-btn'));
      await tester.scrollUntilVisible(
        testBtn,
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(testBtn, findsOneWidget);
      await tester.tap(testBtn);
      await tester.pumpAndSettle();
      expect(calls, contains('testParkingAlarm'));

      // Return to Hub and search for "147" -> finds offline CABA contacts result
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('settings-search-input')),
        '147',
      );
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsWidgets);
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('147'), findsWidgets);
    });

    test('AlertProfileConfig round-trips in PreferencesRepository and tracks customization', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = await PreferencesRepository.open();

      final customProfiles = Map<AlertProfile, AlertProfileConfig>.from(
        resolveAlertProfiles(null),
      )..[AlertProfile.medium] = defaultAlertProfileConfig(AlertProfile.medium)
          .copyWith(alarmTone: AlarmTone.bell, ttsAlerts: true);

      await repo.savePatch(
        StoredPreferences(
          alertProfile: AlertProfile.medium,
          alertProfiles: customProfiles,
          alarmTone: AlarmTone.bell,
          ttsAlerts: true,
        ),
      );

      final loaded = repo.load();
      expect(
        isAlertProfileCustomized(loaded.alertProfiles, AlertProfile.medium),
        isTrue,
      );
      expect(
        isAlertProfileCustomized(loaded.alertProfiles, AlertProfile.soft),
        isFalse,
      );
      expect(loaded.alertProfiles?[AlertProfile.medium]?.alarmTone, AlarmTone.bell);
      expect(loaded.alertProfiles?[AlertProfile.medium]?.ttsAlerts, isTrue);

      final exported = exportPreferencesJson(loaded);
      final reimported = parseImportedPreferencesJson(exported);
      expect(
        reimported.alertProfiles?[AlertProfile.medium]?.alarmTone,
        AlarmTone.bell,
      );
      expect(reimported.alertProfiles?[AlertProfile.medium]?.ttsAlerts, isTrue);
    });

    testWidgets('Settings sheet preserves custom edits across alert profile switches and supports Save/Reset buttons', (tester) async {
      tester.view.physicalSize = const Size(480, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final patches = <StoredPreferences>[];
      await tester.pumpWidget(
        MaterialApp(
          home: ParkingSettingsScreen(
            darkMode: true,
            lang: AppLang.es,
            prefs: const StoredPreferences(
              language: AppLanguagePreference.es,
              alertProfile: AlertProfile.medium,
              alarmTone: AlarmTone.defaultTone,
              vibrationPattern: VibrationPattern.rapidPulses,
              soundAlerts: true,
              hapticAlerts: true,
              ttsAlerts: false,
            ),
            hasGps: true,
            hasSearchAnchor: false,
            clockStatus: stubClock,
            alarmService: ParkingAlarmService(),
            onApplyPatch: (patch) => patches.add(patch),
            onImportAll: (_) {},
            onResetDefaults: () async {},
            onSyncClock: () async => stubClock,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Alerts category
      await tester.tap(find.byKey(const ValueKey('settings-hub-alerts')));
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const ValueKey('save-alert-profile-btn'));
      final resetBtn = find.byKey(const ValueKey('reset-alert-profile-btn'));
      final resetAllBtn =
          find.byKey(const ValueKey('reset-all-alert-profiles-btn'));
      expect(saveBtn, findsOneWidget);
      expect(resetBtn, findsOneWidget);
      expect(resetAllBtn, findsOneWidget);

      // Change tone to "Timbre clásico" (bell) while on Medium via Alarm-parity DropdownButton
      final toneDropdown = find.byKey(const ValueKey('settings-alarm-tone-dropdown'));
      await tester.tap(toneDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Timbre clásico').last);
      await tester.pumpAndSettle();

      // Explicitly tap Save to profile
      final countBeforeSave = patches.length;
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(patches.length, greaterThan(countBeforeSave));
      expect(
        patches.last.alertProfiles?[AlertProfile.medium]?.alarmTone,
        AlarmTone.bell,
      );

      // Switch to Intense then back to Medium -> custom bell is preserved!
      await tester.tap(find.text('Intenso').first);
      await tester.pumpAndSettle();
      expect(patches.last.alertProfile, AlertProfile.intense);
      expect(patches.last.alarmTone, AlarmTone.urgent);

      await tester.tap(find.text('Medio').first);
      await tester.pumpAndSettle();
      expect(patches.last.alertProfile, AlertProfile.medium);
      expect(patches.last.alarmTone, AlarmTone.bell);

      // Tap Reset profile -> restores Medium back to defaultTone!
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      expect(patches.last.alarmTone, AlarmTone.defaultTone);
    });
  });
}
