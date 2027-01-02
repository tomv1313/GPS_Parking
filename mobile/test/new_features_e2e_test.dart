import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/data/offline_data_loader.dart';
import 'package:gps_parking/data/preferences_repository.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/main.dart';
import 'package:gps_parking/presentation/providers/parking_providers.dart';
import 'package:gps_parking/presentation/widgets/park_here_sheet.dart';
import 'package:gps_parking/presentation/widgets/parking_map_widget.dart';
import 'package:gps_parking/presentation/widgets/parking_settings_sheet.dart';
import 'package:gps_parking/services/local_pmtiles_provider.dart';
import 'package:gps_parking/services/location_service.dart';
import 'package:gps_parking/services/official_clock_service.dart';
import 'package:gps_parking/services/parking_alarm_service.dart';
import 'package:gps_parking/services/parking_routing_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePmtilesProvider extends LocalPmtilesProvider {
  _FakePmtilesProvider() : super(registerWithMapLibre: false);

  @override
  Future<String> ensureReady() async => LocalPmtilesProvider.vectorSourceUrl;

  @override
  Future<void> dispose() async {}
}

class _FakeOfflineDataLoader extends OfflineDataLoader {
  @override
  Future<Map<String, String>> loadHolidayMap() async => const {};

  @override
  Future<List<BarrioIndexItem>> loadBarrios() async => const [];
}

class _FakeLocationService extends LocationService {
  _FakeLocationService(this._fix)
      : super(clockService: OfficialClockService());

  final GpsFix _fix;

  @override
  Future<LocationResult> getCurrentLocation({
    bool requestPermissionIfNeeded = true,
    bool promptEnableIfDisabled = true,
  }) async {
    return LocationResult(
      status: LocationRequestStatus.success,
      fix: _fix,
    );
  }
}

void main() {
  const nativeChannel = MethodChannel('ar.com.hqsolutions.estacionar/native');

  group('1. All 3 Alarm Modes UI E2E (Change -> Save -> Park -> Validate)', () {
    late List<MethodCall> nativeCalls;

    setUp(() {
      nativeCalls = <MethodCall>[];
      SharedPreferences.setMockInitialValues({
        'baquia_legal_disclaimer_accepted_v1': true,
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (call) async {
        nativeCalls.add(call);
        switch (call.method) {
          case 'hasNotificationPermission':
          case 'requestNotificationPermission':
          case 'canScheduleExactAlarms':
          case 'testParkingAlarm':
          case 'cancelParkingAlarm':
          case 'setKeepScreenOn':
            return true;
          case 'consumeDismissedSessionId':
          case 'consumePendingAuthCode':
            return null;
          case 'scheduleParkingAlarm':
            final args = call.arguments as Map<Object?, Object?>;
            final trigger = (args['triggerAtMs'] as num?)?.toInt() ?? 0;
            return <String, Object?>{
              'scheduled': trigger > 0,
              'exact': trigger > 0,
              'notificationPermissionGranted': true,
            };
          default:
            return null;
        }
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, null);
    });

    testWidgets(
        'Configures, saves, tests all 3 modes (Suave/Medio/Intenso), parks car, and validates live rescheduling payloads',
        (tester) async {
      tester.view.physicalSize = const Size(540, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.localeTestValue = const Locale('es', 'AR');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
            offlineDataLoaderProvider
                .overrideWithValue(_FakeOfflineDataLoader()),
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
            }) {
              onMapReady(ParkingMapHandle((_, _, {zoom = 16}) async {}));
              return const ColoredBox(color: Colors.blueGrey);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Settings -> Recordatorios y Alarmas
      await tester.tap(find.byTooltip('Abrir ajustes'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-hub-alerts')));
      await tester.pumpAndSettle();

      // --- MODE 1: SUAVE -> enable Solo vibración -> Save -> Test ---
      await tester.tap(find.text('Suave').first);
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('settings-vibration-only-tile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-alert-profile-btn')));
      await tester.pumpAndSettle();
      nativeCalls.clear();
      await tester.tap(find.byKey(const ValueKey('settings-test-alarm-btn')));
      await tester.pumpAndSettle();

      final softTest =
          nativeCalls.lastWhere((c) => c.method == 'testParkingAlarm').arguments
              as Map<Object?, Object?>;
      expect(softTest['vibrationOnly'], isTrue);
      expect(softTest['hapticEnabled'], isTrue);
      expect(softTest['vibrationPattern'], 'gentle');
      expect(softTest['ttsEnabled'], isFalse);

      // --- MODE 2: MEDIO -> tone=Timbre clásico, vib=Intensa, TTS=ON, channel=Alarma -> Save -> Test ---
      await tester.tap(find.text('Medio').first);
      await tester.pumpAndSettle();

      await tester
          .tap(find.byKey(const ValueKey('settings-alarm-tone-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Timbre clásico').last);
      await tester.pumpAndSettle();

      await tester.tap(
          find.byKey(const ValueKey('settings-vibration-pattern-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Intensa').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('settings-tts-tile')));
      await tester.pumpAndSettle();

      final ttsChannelDropdown =
          find.byKey(const ValueKey('settings-tts-channel-dropdown'));
      await tester.ensureVisible(ttsChannelDropdown);
      await tester.pumpAndSettle();
      await tester.tap(ttsChannelDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alarma').last);
      await tester.pumpAndSettle();

      final testAlarmBtn = find.byKey(const ValueKey('settings-test-alarm-btn'));
      await tester.scrollUntilVisible(
        testAlarmBtn,
        -300,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .last,
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, 1600));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-alert-profile-btn')));
      await tester.pumpAndSettle();
      nativeCalls.clear();
      await tester.tap(testAlarmBtn);
      await tester.pumpAndSettle();

      final mediumTest =
          nativeCalls.lastWhere((c) => c.method == 'testParkingAlarm').arguments
              as Map<Object?, Object?>;
      expect(mediumTest['alarmTone'], 'bell');
      expect(mediumTest['vibrationPattern'], 'intense');
      expect(mediumTest['vibrationOnly'], isFalse);
      expect(mediumTest['soundEnabled'], isTrue);
      expect(mediumTest['hapticEnabled'], isTrue);
      expect(mediumTest['ttsEnabled'], isTrue);
      expect(mediumTest['ttsAudioChannel'], 'alarm');

      // --- MODE 3: INTENSO -> verify defaults -> Save -> Test ---
      await tester.tap(find.text('Intenso').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-alert-profile-btn')));
      await tester.pumpAndSettle();
      nativeCalls.clear();
      await tester.tap(find.byKey(const ValueKey('settings-test-alarm-btn')));
      await tester.pumpAndSettle();

      final intenseTest =
          nativeCalls.lastWhere((c) => c.method == 'testParkingAlarm').arguments
              as Map<Object?, Object?>;
      expect(intenseTest['alarmTone'], 'urgent');
      expect(intenseTest['vibrationPattern'], 'intense');
      expect(intenseTest['vibrationOnly'], isFalse);
      expect(intenseTest['soundEnabled'], isTrue);
      expect(intenseTest['hapticEnabled'], isTrue);
      expect(intenseTest['ttsEnabled'], isTrue);

      // Switch back to MEDIO -> confirm custom bell+intense+TTS persisted!
      await tester.tap(find.text('Medio').first);
      await tester.pumpAndSettle();

      // Return to map home
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Tap "Estacioné acá" button and confirm -> must schedule with customized MEDIO payload!
      nativeCalls.clear();
      await tester.tap(find.byTooltip('Estacioné acá'));
      await tester.pumpAndSettle();
      final confirmParkBtn = find.byKey(const ValueKey('confirm-park-here-btn'));
      await tester.ensureVisible(confirmParkBtn);
      await tester.pumpAndSettle();
      await tester.tap(confirmParkBtn);
      await tester.pumpAndSettle();

      final parkedSchedule = nativeCalls
          .lastWhere((c) => c.method == 'scheduleParkingAlarm')
          .arguments as Map<Object?, Object?>;
      expect(parkedSchedule['alarmTone'], 'bell');
      expect(parkedSchedule['vibrationPattern'], 'intense');
      expect(parkedSchedule['vibrationOnly'], isFalse);
      expect(parkedSchedule['soundEnabled'], isTrue);
      expect(parkedSchedule['hapticEnabled'], isTrue);
      expect(parkedSchedule['ttsEnabled'], isTrue);
      expect(parkedSchedule['ttsAudioChannel'], 'alarm');

      // While parked, switch profile to SUAVE (vibrationOnly=true) -> verify live rescheduling!
      await tester.tap(find.byTooltip('Abrir ajustes'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-hub-alerts')));
      await tester.pumpAndSettle();

      nativeCalls.clear();
      await tester.tap(find.text('Suave').first);
      await tester.pumpAndSettle();
      final liveSoftSched = nativeCalls
          .lastWhere((c) => c.method == 'scheduleParkingAlarm')
          .arguments as Map<Object?, Object?>;
      expect(liveSoftSched['vibrationOnly'], isTrue);
      expect(liveSoftSched['hapticEnabled'], isTrue);
      expect(liveSoftSched['vibrationPattern'], 'gentle');

      // Switch to INTENSO while parked -> verify live rescheduling with urgent + TTS!
      nativeCalls.clear();
      await tester.tap(find.text('Intenso').first);
      await tester.pumpAndSettle();
      final liveIntenseSched = nativeCalls
          .lastWhere((c) => c.method == 'scheduleParkingAlarm')
          .arguments as Map<Object?, Object?>;
      expect(liveIntenseSched['alarmTone'], 'urgent');
      expect(liveIntenseSched['vibrationPattern'], 'intense');
      expect(liveIntenseSched['ttsEnabled'], isTrue);
    });
  });

  group('2. In-App Routing (Selected Element & Walking to Parked Car)', () {
    test('ParkingRoutingService parses OSRM, falls back to Valhalla, and falls back offline to straight-line', () async {
      final origin = const LngLat(-58.4050, -34.5920);
      final dest = const LngLat(-58.3990, -34.5880);

      // 1. OSRM success
      final osrmClient = MockClient((req) async {
        expect(req.url.host, 'router.project-osrm.org');
        return http.Response(
          jsonEncode({
            'code': 'Ok',
            'routes': [
              {
                'distance': 840.5,
                'duration': 210.0,
                'geometry': {
                  'type': 'LineString',
                  'coordinates': [
                    [-58.4050, -34.5920],
                    [-58.4020, -34.5900],
                    [-58.3990, -34.5880],
                  ],
                },
              }
            ],
          }),
          200,
        );
      });
      final svcOsrm = ParkingRoutingService(httpClient: osrmClient);
      final r1 = await svcOsrm.calculateRoute(
        origin: origin,
        destination: dest,
        destinationLabel: 'Dental Assistance',
        mode: ParkingRouteMode.driving,
      );
      expect(r1.provider, 'osrm');
      expect(r1.isStraightLineFallback, isFalse);
      expect(r1.points.length, 3);
      expect(r1.distanceMeters, closeTo(840.5, 0.1));

      // 2. OSRM fails -> Valhalla succeeds
      final valhallaClient = MockClient((req) async {
        if (req.url.host == 'router.project-osrm.org') {
          return http.Response('error', 503);
        }
        expect(req.url.host, 'valhalla1.openstreetmap.de');
        // Minimal valid polyline6 encoding for two coordinates
        return http.Response(
          jsonEncode({
            'trip': {
              'summary': {'length': 0.92, 'time': 660.0},
              'legs': [
                {'shape': '_p~iF~ps|U_ulLnnqC'}
              ],
            }
          }),
          200,
        );
      });
      final svcValhalla = ParkingRoutingService(httpClient: valhallaClient);
      final r2 = await svcValhalla.calculateRoute(
        origin: origin,
        destination: dest,
        destinationLabel: 'Mi auto',
        mode: ParkingRouteMode.walking,
        isToParkedCar: true,
      );
      expect(r2.provider, 'valhalla');
      expect(r2.isToParkedCar, isTrue);
      expect(r2.distanceMeters, closeTo(920.0, 1.0));
      expect(r2.points.length, greaterThanOrEqualTo(2));

      // 3. Offline mode -> immediate straight-line fallback
      final r3 = await svcOsrm.calculateRoute(
        origin: origin,
        destination: dest,
        destinationLabel: 'Offline target',
        mode: ParkingRouteMode.walking,
        offlineMode: true,
      );
      expect(r3.isStraightLineFallback, isTrue);
      expect(r3.points.length, 2);
      expect(r3.distanceMeters, greaterThan(400));
    });

    testWidgets(
        'Calculates in-app route to selected Entorno (Dental Assistance) and walking route to parked car',
        (tester) async {
      tester.view.physicalSize = const Size(540, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.localeTestValue = const Locale('es', 'AR');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);

      SharedPreferences.setMockInitialValues({
        'baquia_legal_disclaimer_accepted_v1': true,
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (call) async {
        if (call.method == 'consumePendingAuthCode' ||
            call.method == 'consumeDismissedSessionId') {
          return null;
        }
        if (call.method == 'scheduleParkingAlarm') {
          return <String, Object?>{
            'scheduled': true,
            'exact': true,
            'notificationPermissionGranted': true,
          };
        }
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(nativeChannel, null);
      });

      final fakeRouting = ParkingRoutingService(
        httpClient: MockClient((req) async {
          final isWalk = req.url.path.contains('/foot/');
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {
                  'distance': isWalk ? 420.0 : 650.0,
                  'duration': isWalk ? 310.0 : 180.0,
                  'geometry': {
                    'type': 'LineString',
                    'coordinates': [
                      [-58.4150, -34.5950],
                      [-58.4100, -34.5910],
                    ],
                  },
                }
              ],
            }),
            200,
          );
        }),
      );

      late ValueChanged<List<SelectedFeature>> selectFeaturesCb;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
            offlineDataLoaderProvider
                .overrideWithValue(_FakeOfflineDataLoader()),
            parkingRoutingServiceProvider.overrideWithValue(fakeRouting),
            locationServiceProvider.overrideWithValue(
              _FakeLocationService(
                const GpsFix(
                  lat: -34.5950,
                  lng: -58.4150,
                  accuracyMeters: 8,
                  timestampMs: 1799000000000,
                ),
              ),
            ),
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
            }) {
              selectFeaturesCb = onSelectFeatures;
              onMapReady(ParkingMapHandle((_, _, {zoom = 16}) async {}));
              return const ColoredBox(color: Colors.blueGrey);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Simulate selecting "Dental Assistance" (Img 1 scenario!)
      selectFeaturesCb([
        const SelectedEntorno(
          LngLat(-58.4100, -34.5910),
          EntornoProps(
            kind: EntornoKind.salud,
            nombre: 'Dental Assistance',
            dir: 'Sánchez de Bustamante 2033',
            barrio: 'Recoleta',
            sub: 'Centro de salud (±10 m)',
            sched: '24h',
            rad: 10,
            src: 'gcba',
          ),
        ),
      ]);
      await tester.pumpAndSettle();

      // Tap "Ruta en mapa"
      final routeBtn = find.byKey(const ValueKey('street-inspect-route-in-app'));
      expect(routeBtn, findsOneWidget);
      await tester.tap(routeBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('active-route-banner')), findsOneWidget);
      expect(find.textContaining('Dental Assistance'), findsWidgets);
      expect(find.textContaining('650 m'), findsOneWidget);

      // Switch route mode to Walking ("A pie")
      await tester.tap(find.byKey(const ValueKey('active-route-mode-walk')));
      await tester.pumpAndSettle();
      expect(find.textContaining('420 m'), findsOneWidget);

      // Close selection + route, then park car and tap "Caminar" -> walking route to parked car!
      await tester.tap(find.byKey(const ValueKey('active-route-close-btn')));
      await tester.pumpAndSettle();
      selectFeaturesCb(const []);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Estacioné acá'));
      await tester.pumpAndSettle();
      final confirmBtn = find.byKey(const ValueKey('confirm-park-here-btn'));
      await tester.ensureVisible(confirmBtn);
      await tester.pumpAndSettle();
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Wait for park confirmation SnackBar to clear the bottom banner
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      final walkBtn = find.byKey(const ValueKey('walk-to-car-btn'));
      expect(walkBtn, findsOneWidget);
      await tester.ensureVisible(walkBtn);
      await tester.pumpAndSettle();
      await tester.tap(walkBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('active-route-banner')), findsOneWidget);
      expect(find.text('Ruta a pie hasta tu auto'), findsOneWidget);
    });
  });

  group('3. ParkHereSheet Restriction Header Warning (Img 2)', () {
    testWidgets(
        'Shows no restriction banner on free 24h spot, red warning on prohibited spot, and dynamic warning when stay crosses 07:00 on an avenue',
        (tester) async {
      tester.view.physicalSize = const Size(480, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Case A: Free 24h spot with no alerts -> NO restriction header banner
      final startMs = artDateTimeToEpochMs('2027-01-04', '10:00');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ParkHereSheet(
              draft: const ParkHereDraft(
                lat: -34.59,
                lng: -58.40,
                street: 'ARENALES',
                altura: '1800',
                lado: 'D',
                barrio: 'RECOLETA',
                rule: RuleCode.permitted24h,
                tarifa: TarifaType.none,
              ),
              startMs: startMs,
              liveNowMs: startMs,
              initialStayHours: 2,
              initialReminderEnabled: true,
              initialReminderLeadMin: 15,
              holidays: const {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('park-restriction-header-warning')),
        findsNothing,
      );

      // Case B: Prohibited 24h curb + bus stop + school alert -> red header warning!
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ParkHereSheet(
              draft: const ParkHereDraft(
                lat: -34.59,
                lng: -58.40,
                street: 'CORRIENTES AV.',
                altura: '1500',
                lado: 'I',
                barrio: 'SAN NICOLAS',
                rule: RuleCode.prohibited24h,
                tarifa: TarifaType.none,
                hasBusStop: true,
                contextAlerts: ['Escuela cercana (±10 m en horario escolar)'],
              ),
              startMs: startMs,
              liveNowMs: startMs,
              initialStayHours: 2,
              initialReminderEnabled: true,
              initialReminderLeadMin: 15,
              holidays: const {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('park-restriction-header-warning')),
        findsOneWidget,
      );
      expect(
        find.text('Atención: figuran restricciones en este lugar'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Información orientativa'),
        findsOneWidget,
      );

      // Case C: Avenue at 05:30 AM Monday: 1h stay is free, switching to 3h crosses 07:00 -> header warning appears dynamically!
      final earlyMon = artDateTimeToEpochMs('2027-01-04', '05:30');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ParkHereSheet(
              key: const ValueKey('park-sheet-case-c'),
              draft: const ParkHereDraft(
                lat: -34.59,
                lng: -58.40,
                street: 'CABILDO AV.',
                altura: '2000',
                lado: 'D',
                barrio: 'BELGRANO',
                rule: RuleCode.avenueProhibited7to21,
                tarifa: TarifaType.none,
              ),
              startMs: earlyMon,
              liveNowMs: earlyMon,
              initialStayHours: 1,
              initialReminderEnabled: true,
              initialReminderLeadMin: 15,
              holidays: const {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('park-restriction-header-warning')),
        findsNothing,
      );

      await tester.tap(find.text('3 h'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('park-restriction-header-warning')),
        findsOneWidget,
      );
    });
  });

  group('4. Spotify-Style Drag Reorder Layers in Settings (Img 3)', () {
    testWidgets(
        'Appearance sub-page renders Spotify-style drag handles (no legacy arrows) and reorders chips via drag',
        (tester) async {
      tester.view.physicalSize = const Size(540, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const stubClock = ClockStatus(
        source: ClockSource.device,
        syncedAtMonotonicMs: 0,
        syncedEpochMs: 0,
        skewMs: 0,
        hasSignificantSkew: false,
      );

      final patches = <StoredPreferences>[];
      await tester.pumpWidget(
        MaterialApp(
          home: ParkingSettingsScreen(
            darkMode: true,
            lang: AppLang.es,
            prefs: const StoredPreferences(language: AppLanguagePreference.es),
            hasGps: true,
            hasSearchAnchor: false,
            clockStatus: stubClock,
            alarmService: ParkingAlarmService(),
            onApplyPatch: patches.add,
            onImportAll: (_) {},
            onResetDefaults: () async {},
            onSyncClock: () async => stubClock,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('settings-hub-appearance')));
      await tester.pumpAndSettle();

      // Spotify-style drag handles present, legacy up/down arrows gone
      expect(find.byIcon(Icons.drag_handle_rounded), findsWidgets);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
      expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);

      final firstHandle =
          find.byKey(ValueKey('layer-chip-drag-${LayerChipKey.values.first.name}'));
      await tester.scrollUntilVisible(
        firstHandle,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(firstHandle, const Offset(0, 140));
      await tester.pumpAndSettle();

      final orderPatches =
          patches.where((p) => p.layerChipOrder != null).toList();
      expect(orderPatches, isNotEmpty);
      expect(
        orderPatches.last.layerChipOrder!.first,
        isNot(LayerChipKey.values.first),
      );
    });
  });

  group('5. Alarm-Style Tones, Audio/Call/Quiet/Snooze & UnitSystem E2E', () {
    testWidgets(
        'Picks system ringtone, local audio file, resets default, selects TTS voice, snooze, night quiet hours, and imperial units',
        (tester) async {
      tester.view.physicalSize = const Size(540, 2800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final nativeCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (call) async {
        nativeCalls.add(call);
        switch (call.method) {
          case 'hasNotificationPermission':
          case 'canScheduleExactAlarms':
          case 'testParkingAlarm':
          case 'stopTestParkingAlarm':
            return true;
          case 'pickSystemRingtone':
            return <String, Object?>{
              'uri': 'content://settings/system/alarm_alert',
              'title': 'Radar Beep',
            };
          case 'pickLocalAudioFile':
            return <String, Object?>{
              'uri': 'content://com.android.providers.downloads/song.mp3',
              'title': 'mi_cancion.mp3',
            };
          case 'listTtsVoices':
            return <String>['es-ar-x-local', 'en-us-x-sfg'];
          default:
            return null;
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(nativeChannel, null);
      });

      const stubClock = ClockStatus(
        source: ClockSource.device,
        syncedAtMonotonicMs: 0,
        syncedEpochMs: 0,
        skewMs: 0,
        hasSignificantSkew: false,
      );

      final patches = <StoredPreferences>[];
      await tester.pumpWidget(
        MaterialApp(
          home: ParkingSettingsScreen(
            darkMode: true,
            lang: AppLang.es,
            prefs: const StoredPreferences(
              language: AppLanguagePreference.es,
              ttsAlerts: true,
            ),
            hasGps: true,
            hasSearchAnchor: false,
            clockStatus: stubClock,
            alarmService: ParkingAlarmService(),
            onApplyPatch: patches.add,
            onImportAll: (_) {},
            onResetDefaults: () async {},
            onSyncClock: () async => stubClock,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Alerts sub-page
      await tester.tap(find.byKey(const ValueKey('settings-hub-alerts')));
      await tester.pumpAndSettle();

      // 1. Pick system ringtone
      await tester.tap(find.byKey(const ValueKey('settings-phone-tones-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Radar Beep'), findsOneWidget);
      expect(
        patches.lastWhere((p) => p.alarmToneUri != null).alarmToneUri,
        'content://settings/system/alarm_alert',
      );

      // 2. Pick local audio file
      await tester.tap(find.byKey(const ValueKey('settings-audio-file-btn')));
      await tester.pumpAndSettle();
      expect(find.text('mi_cancion.mp3'), findsOneWidget);

      // 3. Test alarm -> forwards custom tone URI, volume, fade-in, pauseMusic, duringCall
      nativeCalls.clear();
      await tester.tap(find.byKey(const ValueKey('settings-test-alarm-btn')));
      await tester.pumpAndSettle();
      final testArgs = nativeCalls
          .lastWhere((c) => c.method == 'testParkingAlarm')
          .arguments as Map<Object?, Object?>;
      expect(
        testArgs['alarmToneUri'],
        'content://com.android.providers.downloads/song.mp3',
      );
      expect(testArgs['alarmVolume'], 0.85);
      expect(testArgs['fadeInSeconds'], 5);
      expect(testArgs['pauseMusicOnAlarm'], isTrue);
      expect(testArgs['duringCallBehavior'], 'vibrateOnly');

      // Stop test audio button appears and invokes stopTestParkingAlarm
      await tester
          .tap(find.byKey(const ValueKey('settings-stop-test-alarm-btn')));
      await tester.pumpAndSettle();
      expect(
        nativeCalls.any((c) => c.method == 'stopTestParkingAlarm'),
        isTrue,
      );

      // 4. Reset to default tone -> clears URI
      await tester.tap(find.byKey(const ValueKey('settings-tone-default-btn')));
      await tester.pumpAndSettle();
      expect(patches.last.alarmToneUri, '');

      // 5. Pick TTS voice
      final ttsVoiceTile = find.byKey(const ValueKey('settings-tts-voice-tile'));
      await tester.ensureVisible(ttsVoiceTile);
      await tester.pumpAndSettle();
      await tester.tap(ttsVoiceTile);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tts-voice-option-0')));
      await tester.pumpAndSettle();
      expect(patches.last.ttsVoiceName, 'es-ar-x-local');

      // 6. Snooze 15 min + Night quiet mode
      final snooze15 = find.byKey(const ValueKey('settings-snooze-15'));
      await tester.ensureVisible(snooze15);
      await tester.pumpAndSettle();
      await tester.tap(snooze15);
      await tester.pumpAndSettle();
      expect(patches.last.snoozeMinutes, 15);

      final nightQuiet = find.byKey(const ValueKey('settings-night-quiet-tile'));
      await tester.ensureVisible(nightQuiet);
      await tester.pumpAndSettle();
      await tester.tap(nightQuiet);
      await tester.pumpAndSettle();
      expect(patches.last.nightQuietModeEnabled, isTrue);
      expect(
        find.byKey(const ValueKey('settings-night-quiet-start-dropdown')),
        findsOneWidget,
      );

      // 7. Return to hub -> Appearance -> switch UnitSystem to Imperial
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-hub-appearance')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('settings-unit-system-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Imperial').last);
      await tester.pumpAndSettle();
      expect(patches.last.unitSystem, UnitSystem.imperial);

      // Verify Dart formatRouteDistance metric & imperial parity
      expect(
        formatRouteDistance(420, unitSystem: UnitSystem.metric),
        '420 m',
      );
      expect(
        formatRouteDistance(100, unitSystem: UnitSystem.imperial),
        '330 ft',
      );
      expect(
        formatRouteDistance(1609.344, unitSystem: UnitSystem.imperial),
        '1.0 mi',
      );
    });
  });
}
