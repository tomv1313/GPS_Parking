import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/data/preferences_repository.dart';
import 'package:gps_parking/domain/models/parking_models.dart';
import 'package:gps_parking/main.dart';
import 'package:gps_parking/presentation/providers/parking_providers.dart';
import 'package:gps_parking/services/local_pmtiles_provider.dart';
import 'package:gps_parking/services/official_clock_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('OfficialClockService', () {
    test(
      'syncFromGpsTimestamp preserves object identity when server clock is synced (prevents 1 Hz rebuilds)',
      () {
        var mono = 1000;
        const wall = 1798500000000;
        final clock = OfficialClockService(
          apiBaseUrl: '',
          monotonicNowMs: () => mono,
          wallClockNowMs: () => wall,
        );

        final s1 = clock.applyExternalSync(wall, ClockSource.server);
        mono += 500;
        final s2 = clock.syncFromGpsTimestamp(wall + 1000);
        expect(identical(s2, s1), isTrue);
        expect(identical(clock.status, s1), isTrue);
        expect(clock.getOfficialNowMs(), wall + 500);
      },
    );

    test('syncOfficialClock reads /api/time JSON with RTT/2 and detects >90s skew', () async {
      var mono = 1000;
      const wall = 1798500000000;
      // Server is 120 seconds ahead of device clock -> significant skew (>90s)
      const serverTime = wall + 120000;

      final mockClient = MockClient((request) async {
        expect(request.url.toString(), 'https://parking.example.com/api/time');
        expect(request.headers['Cache-Control'], 'no-store');
        mono += 200; // 200ms RTT -> +100ms half RTT
        return http.Response(
          jsonEncode({'serverTimeMs': serverTime}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final clock = OfficialClockService(
        apiBaseUrl: 'https://parking.example.com/',
        httpClient: mockClient,
        monotonicNowMs: () => mono,
        wallClockNowMs: () => wall,
      );

      final st = await clock.syncOfficialClock();
      expect(st.source, ClockSource.server);
      expect(st.syncedEpochMs, serverTime + 100);
      expect(st.hasSignificantSkew, isTrue);
      expect(st.skewMs, 120100);

      // Advances monotonically
      mono += 5000;
      expect(clock.getOfficialNowMs(), serverTime + 5100);
    });

    test('syncOfficialClock falls back to HTTP Date header when JSON lacks serverTimeMs', () async {
      var mono = 500;
      const wall = 1798500000000;

      final mockClient = MockClient((request) async {
        mono += 100; // 50ms half RTT
        return http.Response(
          '{}',
          200,
          headers: {'date': 'Tue, 29 Dec 2026 03:30:00 GMT'},
        );
      });

      final clock = OfficialClockService(
        apiBaseUrl: 'https://parking.example.com',
        httpClient: mockClient,
        monotonicNowMs: () => mono,
        wallClockNowMs: () => wall,
      );

      final st = await clock.syncOfficialClock();
      expect(st.source, ClockSource.server);
      final expectedEpoch =
          DateTime.utc(2026, 12, 29, 3, 30, 0).millisecondsSinceEpoch + 50;
      expect(st.syncedEpochMs, expectedEpoch);
    });

    test('syncOfficialClock degrades cleanly offline and syncFromGpsTimestamp works as fallback', () async {
      var mono = 1000;
      const wall = 1798500000000;

      final failingClient = MockClient((_) async => throw Exception('offline'));
      final clock = OfficialClockService(
        apiBaseUrl: 'https://parking.example.com',
        httpClient: failingClient,
        monotonicNowMs: () => mono,
        wallClockNowMs: () => wall,
      );

      final stOffline = await clock.syncOfficialClock();
      expect(stOffline.source, ClockSource.device);

      // Invalid GPS epoch (< 1.7e12) is ignored
      final stBad = clock.syncFromGpsTimestamp(1000000);
      expect(stBad.source, ClockSource.device);

      // Valid GPS epoch is adopted
      final stGps = clock.syncFromGpsTimestamp(wall + 2000);
      expect(stGps.source, ClockSource.gps);
      expect(stGps.hasSignificantSkew, isFalse);

      // Throttled within 5 min if skew delta < 15s
      mono += 60000;
      final stGps2 = clock.syncFromGpsTimestamp(wall + 3000);
      expect(identical(stGps2, stGps), isTrue);
    });

    test('syncOfficialClockIfStale skips network calls while fresh', () async {
      var mono = 0;
      var calls = 0;
      const wall = 1798500000000;

      final mockClient = MockClient((_) async {
        calls++;
        return http.Response(jsonEncode({'serverTimeMs': wall}), 200);
      });

      final clock = OfficialClockService(
        apiBaseUrl: 'https://parking.example.com',
        httpClient: mockClient,
        monotonicNowMs: () => mono,
        wallClockNowMs: () => wall,
      );

      await clock.syncOfficialClockIfStale(minIntervalMs: 60000);
      expect(calls, 1);

      mono += 30000;
      await clock.syncOfficialClockIfStale(minIntervalMs: 60000);
      expect(calls, 1);

      mono += 40000;
      await clock.syncOfficialClockIfStale(minIntervalMs: 60000);
      expect(calls, 2);
    });

    test('getOfficialNowMs recovers elapsed sleep time when monotonic Stopwatch pauses during screen lock', () async {
      var mono = 1000;
      var wall = 1798500000000;

      // Device mode: always tracks RTC wall clock directly during sleep
      final deviceClock = OfficialClockService(
        apiBaseUrl: '',
        monotonicNowMs: () => mono,
        wallClockNowMs: () => wall,
      );
      wall += 8 * 60000; // 8 minutes passed while screen locked, mono stayed frozen
      expect(deviceClock.getOfficialNowMs(), wall);

      // Server-synced mode with +30s skew: recovers sleep gap while preserving skew
      wall = 1798500000000;
      mono = 5000;
      final syncedClock = OfficialClockService(
        apiBaseUrl: '',
        monotonicNowMs: () => mono,
        wallClockNowMs: () => wall,
      );
      syncedClock.applyExternalSync(wall + 30000, ClockSource.server);
      expect(syncedClock.getOfficialNowMs(), wall + 30000);

      // Phone sleeps for 8 minutes: wall advances +8m, monotonic pauses (+500ms)
      wall += 8 * 60000;
      mono += 500;
      expect(syncedClock.getOfficialNowMs(), wall + 30000);
    });
  });

  group('PreferencesRepository & sanitizePreferences', () {
    test(
      'sanitizePreferences migrates v1/v2/v3 visibleLayerChips to include v4 chips',
      () {
        final migrated = sanitizePreferences({
          'visibleLayerChips': ['veredas', 'busZones', 'garages'],
        });
        expect(migrated.layerChipsVersion, 4);
        expect(migrated.visibleLayerChips, contains(LayerChipKey.entornos));
        expect(
          migrated.visibleLayerChips,
          contains(LayerChipKey.zonasRestringidas),
        );
        expect(
          migrated.visibleLayerChips,
          contains(LayerChipKey.extrasUrbanos),
        );
        expect(
          migrated.visibleLayerChips,
          contains(LayerChipKey.delitoAutomotor),
        );
        expect(
          migrated.visibleLayerChips,
          contains(LayerChipKey.cargadoresEv),
        );
        expect(
          migrated.visibleLayerChips,
          contains(LayerChipKey.estadiosAcarreo),
        );
        expect(migrated.visibleLayerChips, contains(LayerChipKey.ochavas));
        expect(migrated.visibleLayerChips, contains(LayerChipKey.driveways));
        expect(migrated.visibleLayerChips, contains(LayerChipKey.reservas5m));

        // Explicit v2 user hiding entornos stays hidden, while v3 & v4 chips are added
        final explicitV2 = sanitizePreferences({
          'layerChipsVersion': 2,
          'visibleLayerChips': ['veredas', 'busZones'],
        });
        expect(explicitV2.layerChipsVersion, 4);
        expect(
          explicitV2.visibleLayerChips,
          isNot(contains(LayerChipKey.entornos)),
        );
        expect(
          explicitV2.visibleLayerChips,
          contains(LayerChipKey.delitoAutomotor),
        );
        expect(explicitV2.visibleLayerChips, contains(LayerChipKey.ochavas));

        // Explicit v3 user hiding delitoAutomotor must be respected while v4 chips are added
        final explicitV3 = sanitizePreferences({
          'layerChipsVersion': 3,
          'visibleLayerChips': ['veredas', 'busZones'],
        });
        expect(explicitV3.layerChipsVersion, 4);
        expect(
          explicitV3.visibleLayerChips,
          isNot(contains(LayerChipKey.delitoAutomotor)),
        );
        expect(explicitV3.visibleLayerChips, contains(LayerChipKey.ochavas));

        // Explicit v4 user hiding ochavas must be respected
        final explicitV4 = sanitizePreferences({
          'layerChipsVersion': 4,
          'visibleLayerChips': ['veredas', 'busZones'],
        });
        expect(
          explicitV4.visibleLayerChips,
          isNot(contains(LayerChipKey.ochavas)),
        );
      },
    );

    test('sanitizePreferences clamps viewport, radius, stayHours, and lead minutes', () {
      final sanitized = sanitizePreferences({
        'darkMode': true,
        'stayHours': 3.6,
        'remLeadMin': 120,
        'nearbyRadiusMeters': 524,
        'nearbyAnchor': 'gps',
        'uiScale': 'large',
        'mapView': {'lng': -58.40271234, 'lat': -34.59171234, 'zoom': 22},
      });

      expect(sanitized.darkMode, isTrue);
      expect(sanitized.stayHours, 4);
      expect(sanitized.remLeadMin, 120);
      expect(sanitized.nearbyRadiusMeters, 500);
      expect(sanitized.nearbyAnchor, NearbyAnchorMode.gps);
      expect(sanitized.uiScale, UiScale.large);
      expect(
        sanitized.mapView,
        const MapViewport(lng: -58.40271, lat: -34.59171, zoom: 18.5),
      );

      // Out-of-CABA viewport is dropped
      final outOfBounds = sanitizePreferences({
        'stayHours': 99,
        'remLeadMin': 1,
        'mapView': {'lng': 0, 'lat': 0, 'zoom': 15},
      });
      expect(outOfBounds.stayHours, isNull);
      expect(outOfBounds.remLeadMin, isNull);
      expect(outOfBounds.mapView, isNull);
    });

    test('PreferencesRepository persists patches and supports JSON export/import', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = await PreferencesRepository.open();

      expect(repo.load().isEmpty, isTrue);

      await repo.savePatch(
        const StoredPreferences(
          darkMode: true,
          stayHours: 3,
          remEnabled: true,
          remLeadMin: 30,
          visibleLayerChips: [LayerChipKey.veredas, LayerChipKey.busZones],
        ),
      );

      final loaded = repo.load();
      expect(loaded.darkMode, isTrue);
      expect(loaded.stayHours, 3);
      expect(loaded.remEnabled, isTrue);
      expect(loaded.remLeadMin, 30);
      expect(loaded.layerChipsVersion, 4);
      expect(
        loaded.visibleLayerChips,
        [LayerChipKey.veredas, LayerChipKey.busZones],
      );

      final exported = exportPreferencesJson(loaded);
      final imported = parseImportedPreferencesJson(exported);
      expect(imported.darkMode, isTrue);
      expect(imported.stayHours, 3);
      expect(imported.remLeadMin, 30);

      expect(
        () => parseImportedPreferencesJson('{}'),
        throwsFormatException,
      );

      await repo.clear();
      expect(repo.load().isEmpty, isTrue);
    });
  });

  group('BaquiaParkingApp smoke test', () {
    testWidgets('renders home shell with required legal attribution', (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('es', 'AR');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
          ],
          child: BaquiaParkingApp(
            mapBuilder: (
              context, {
              required pmtilesSourceUrl,
              required darkMode,
              required initialView,
              required layers,
              required regimeSnapshot,
              required selectedFeature,
              required userLocation,
              required onSelectFeature,
              required onSelectFeatures,
              required onViewportChanged,
              required onMapReady,
              required onOfflineFallbackChanged,
            }) =>
                const SizedBox.expand(key: ValueKey('fake-map')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Baquía Estacionar'), findsOneWidget);
      expect(find.textContaining('Mapillary (CC BY-SA 4.0)'), findsOneWidget);
    });
  });
}

class _FakePmtilesProvider extends LocalPmtilesProvider {
  _FakePmtilesProvider() : super(registerWithMapLibre: false);

  @override
  Future<String> ensureReady() async => LocalPmtilesProvider.vectorSourceUrl;

  @override
  Future<void> dispose() async {}
}

