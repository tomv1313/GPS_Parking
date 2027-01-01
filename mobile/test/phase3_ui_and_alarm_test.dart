import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/data/offline_data_loader.dart';
import 'package:gps_parking/data/parking_session_repository.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/main.dart';
import 'package:gps_parking/presentation/map/parking_map_style.dart';
import 'package:gps_parking/presentation/providers/parking_providers.dart';
import 'package:gps_parking/presentation/widgets/park_here_sheet.dart';
import 'package:gps_parking/presentation/widgets/parking_map_widget.dart';
import 'package:gps_parking/presentation/widgets/time_control_sheet.dart';
import 'package:gps_parking/services/geocode_service.dart';
import 'package:gps_parking/services/local_pmtiles_provider.dart';
import 'package:gps_parking/services/location_service.dart';
import 'package:gps_parking/services/parking_alarm_service.dart';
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
  Future<Map<String, String>> loadHolidayMap() async => const {
        '2026-12-25': 'Navidad',
      };

  @override
  Future<List<BarrioIndexItem>> loadBarrios() async => const [
        BarrioIndexItem(
          name: 'Recoleta',
          comuna: 2,
          center: LngLat(-58.396, -34.588),
          veredas: 1420,
          medido: 510,
        ),
        BarrioIndexItem(
          name: 'Palermo',
          comuna: 14,
          center: LngLat(-58.429, -34.585),
          veredas: 3100,
          medido: 180,
        ),
        BarrioIndexItem(
          name: 'Nuñez',
          comuna: 13,
          center: LngLat(-58.462, -34.544),
          veredas: 1200,
          medido: 0,
        ),
      ];
}

class _FakeLocationService extends LocationService {
  _FakeLocationService({super.clockService});

  @override
  Future<bool> hasPermission() async => false;

  @override
  Future<bool> isLocationEnabled() async => false;

  @override
  Stream<GpsFix> watchLocation() => const Stream<GpsFix>.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GeocodeService (barrios autocomplete + bounded Nominatim + 14d/50 cache)', () {
    const sampleBarrios = [
      BarrioIndexItem(
        name: 'Palermo',
        comuna: 14,
        center: LngLat(-58.429, -34.585),
        veredas: 3100,
        medido: 180,
      ),
      BarrioIndexItem(
        name: 'Nuñez',
        comuna: 13,
        center: LngLat(-58.462, -34.544),
        veredas: 1200,
        medido: 0,
      ),
      BarrioIndexItem(
        name: 'Villa Pueyrredón',
        comuna: 12,
        center: LngLat(-58.503, -34.582),
        veredas: 950,
        medido: 0,
      ),
    ];

    test('filterBarrios matches accent-insensitively and ranks prefixes first', () {
      expect(filterBarrios(sampleBarrios, 'nunez').first.name, 'Nuñez');
      expect(filterBarrios(sampleBarrios, 'pueyrredon').first.name, 'Villa Pueyrredón');
      expect(filterBarrios(sampleBarrios, 'pal').first.name, 'Palermo');
    });

    test('resolves local barrio instantly without HTTP and caches Nominatim street queries', () async {
      SharedPreferences.setMockInitialValues({});
      var httpCalls = 0;
      Uri? capturedUri;

      final client = MockClient((req) async {
        httpCalls += 1;
        capturedUri = req.url;
        return http.Response(
          jsonEncode([
            {
              'lon': '-58.4027',
              'lat': '-34.5917',
              'display_name': 'Agüero 1650, Recoleta, CABA',
            }
          ]),
          200,
        );
      });

      var fakeNow = 1798500000000;
      final svc = GeocodeService(
        httpClient: client,
        nowMsProvider: () => fakeNow,
        enableRateLimitDelay: false,
      );

      // Barrio search -> 0 HTTP calls
      final barrioRes = await svc.search(
        query: 'Palermo',
        barrios: sampleBarrios,
        offlineMode: false,
      );
      expect(barrioRes.status, GeocodeStatus.barrioMatch);
      expect(barrioRes.anchor?.label, 'Palermo');
      expect(httpCalls, 0);

      // Address search -> 1 bounded Nominatim call
      final onlineRes = await svc.search(
        query: 'Agüero 1650',
        barrios: sampleBarrios,
        offlineMode: false,
      );
      expect(onlineRes.status, GeocodeStatus.onlineAddress);
      expect(onlineRes.anchor?.lat, closeTo(-34.5917, 0.0001));
      expect(httpCalls, 1);
      expect(capturedUri?.queryParameters['bounded'], '1');
      expect(
        capturedUri?.queryParameters['viewbox'],
        '-58.532,-34.526,-58.334,-34.706',
      );

      // Second lookup (even offline & without accent) hits 14-day local cache
      fakeNow += 3 * 24 * 3600 * 1000;
      final cachedRes = await svc.search(
        query: 'Aguero 1650',
        barrios: sampleBarrios,
        offlineMode: true,
      );
      expect(cachedRes.status, GeocodeStatus.cachedAddress);
      expect(httpCalls, 1);

      // Unknown address in offlineMode degrades cleanly
      final offlineMiss = await svc.search(
        query: 'Corrientes 2500',
        barrios: sampleBarrios,
        offlineMode: true,
      );
      expect(offlineMiss.status, GeocodeStatus.offlineUnavailable);
      expect(offlineMiss.anchor, isNull);
    });

    test('evicts oldest entries beyond 50 cached geocodes', () async {
      SharedPreferences.setMockInitialValues({});
      var fakeNow = 1798500000000;
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode([
            {'lon': '-58.40', 'lat': '-34.60', 'display_name': 'Test'}
          ]),
          200,
        );
      });
      final svc = GeocodeService(
        httpClient: client,
        nowMsProvider: () => fakeNow,
        enableRateLimitDelay: false,
      );

      for (var i = 0; i < 55; i++) {
        fakeNow += 1000;
        await svc.search(
          query: 'Calle $i 100',
          barrios: const [],
          offlineMode: false,
        );
      }

      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(prefs.getString(geocodeCacheKey)!) as Map;
      expect(raw.length, geocodeCacheMaxEntries);
      expect(raw.containsKey('calle 0 100'), isFalse);
      expect(raw.containsKey('calle 54 100'), isTrue);
    });
  });

  group('ParkingAlarmService, ParkingSessionRepository & Time Scenarios', () {
    const channel = MethodChannel(ParkingAlarmService.methodChannelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('computeSessionAlarmTarget handles auto earliest, ruleChangeOnly, fixed departure, and customExactTime', () {
      const now = 1798500000000;
      final base = ParkingSession(
        id: 's1',
        ownerId: 'local',
        lat: -34.59,
        lng: -58.40,
        street: 'AGUERO',
        altura: '1650',
        lado: 'D',
        barrio: 'Recoleta',
        rule: RuleCode.meteredSimple,
        tarifa: TarifaType.simple,
        blinkayAddress: 'Agüero 1650',
        parkedAtMs: now,
        stayHours: 3,
        reminderEnabled: true,
        reminderLeadMin: 30,
        nextChangeMs: now + 90 * 60000,
        note: '',
        active: true,
      );

      // 1. Auto: rule changes BEFORE stay ends (90m < 180m) -> alerts before rule change
      final targetRuleFirst = computeSessionAlarmTarget(base, nowMs: now);
      expect(targetRuleFirst, isNotNull);
      expect(targetRuleFirst!.isRuleChange, isTrue);
      expect(targetRuleFirst.isCustomTime, isFalse);
      expect(targetRuleFirst.eventAtMs, now + 90 * 60000);
      expect(targetRuleFirst.triggerAtMs, now + 60 * 60000);
      expect(targetRuleFirst.ruleChangeEarlierMs, isNull);

      // 2. Auto: stay ends BEFORE rule changes (1h stay vs rule change in 18h) -> alerts before stay end!
      final stayBeforeRule = base.copyWith(
        stayHours: 1,
        nextChangeMs: now + 18 * 3600000,
      );
      final targetStayFirst =
          computeSessionAlarmTarget(stayBeforeRule, nowMs: now);
      expect(targetStayFirst, isNotNull);
      expect(targetStayFirst!.isRuleChange, isFalse);
      expect(targetStayFirst.eventAtMs, now + 60 * 60000);
      expect(targetStayFirst.triggerAtMs, now + 30 * 60000);
      expect(targetStayFirst.ruleChangeEarlierMs, isNull);

      // 3. ruleChangeOnly: explicitly prioritizes tomorrow's rule change even for a 1h stay
      final ruleOnly = stayBeforeRule.copyWith(
        alarmMode: ParkingAlarmMode.ruleChangeOnly,
      );
      final targetRuleOnly = computeSessionAlarmTarget(ruleOnly, nowMs: now);
      expect(targetRuleOnly, isNotNull);
      expect(targetRuleOnly!.isRuleChange, isTrue);
      expect(targetRuleOnly.eventAtMs, now + 18 * 3600000);

      // 4. Fixed calendar departure (plannedEndMs) without rule change
      final fixedEnd = base.copyWith(
        rule: RuleCode.permitted24h,
        nextChangeMs: 0,
        plannedEndMs: now + 140 * 60000,
      );
      final targetFixed = computeSessionAlarmTarget(fixedEnd, nowMs: now);
      expect(targetFixed, isNotNull);
      expect(targetFixed!.isRuleChange, isFalse);
      expect(targetFixed.eventAtMs, now + 140 * 60000);
      expect(targetFixed.triggerAtMs, now + 110 * 60000);

      // 5. customExactTime: fires at exact chosen time and warns if rule changes earlier
      final customLate = base.copyWith(
        alarmMode: ParkingAlarmMode.customExactTime,
        customAlarmAtMs: now + 120 * 60000, // after rule change at +90m
        plannedEndMs: now + 150 * 60000,
      );
      final targetCustom = computeSessionAlarmTarget(customLate, nowMs: now);
      expect(targetCustom, isNotNull);
      expect(targetCustom!.isCustomTime, isTrue);
      expect(targetCustom.triggerAtMs, now + 120 * 60000);
      expect(targetCustom.eventAtMs, now + 150 * 60000);
      expect(targetCustom.ruleChangeEarlierMs, now + 90 * 60000);
    });

    test('ParkingAlarmService bridges AlarmManager, Blinkay intent, and external URLs', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'scheduleParkingAlarm':
            return <String, Object?>{
              'scheduled': true,
              'exact': true,
              'notificationPermissionGranted': true,
            };
          case 'cancelParkingAlarm':
          case 'openExternalUrl':
            return true;
          case 'openBlinkay':
            return 'app';
          case 'consumeDismissedSessionId':
            return 's_done';
          default:
            return null;
        }
      });

      const now = 1798500000000;
      final svc = ParkingAlarmService();
      final session = ParkingSession(
        id: 's1',
        ownerId: 'local',
        lat: -34.59,
        lng: -58.40,
        street: 'AGUERO',
        altura: '1650',
        lado: 'D',
        barrio: 'Recoleta',
        rule: RuleCode.meteredSimple,
        tarifa: TarifaType.simple,
        blinkayAddress: 'Agüero 1650',
        parkedAtMs: now,
        stayHours: 2,
        reminderEnabled: true,
        reminderLeadMin: 15,
        nextChangeMs: now + 60 * 60000,
        note: 'Frente al kiosco',
        active: true,
      );

      final outcome = await svc.scheduleForSession(
        session,
        soundEnabled: true,
        hapticEnabled: false,
        nowMs: now,
      );
      expect(outcome.scheduled, isTrue);
      expect(outcome.exact, isTrue);
      expect(outcome.notificationPermissionGranted, isTrue);

      final blinkayRes = await svc.openBlinkay(normalizedAddress: 'Agüero 1650');
      expect(blinkayRes, BlinkayLaunchResult.app);

      final opened = await svc.openExternalUrl('https://maps.google.com');
      expect(opened, isTrue);

      expect(await svc.consumeDismissedSessionId(), 's_done');
      await svc.cancelAlarm();
      expect(calls.map((c) => c.method), containsAll([
        'scheduleParkingAlarm',
        'openBlinkay',
        'openExternalUrl',
        'consumeDismissedSessionId',
        'cancelParkingAlarm',
      ]));
    });

    test('ParkingSessionRepository persists and clears active session locally', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = await ParkingSessionRepository.open();
      expect(repo.loadActiveSession(), isNull);

      final sess = ParkingSession(
        id: 'local_1',
        ownerId: 'local',
        lat: -34.5917,
        lng: -58.4027,
        street: 'AGUERO',
        altura: '1602 - 1700',
        lado: 'D',
        barrio: 'Recoleta',
        rule: RuleCode.meteredSimple,
        tarifa: TarifaType.simple,
        blinkayAddress: 'Agüero 1652',
        parkedAtMs: 1798500000000,
        stayHours: 3,
        reminderEnabled: true,
        reminderLeadMin: 30,
        nextChangeMs: 1798505000000,
        note: 'Portón azul',
        active: true,
      );

      await repo.saveActiveSession(sess);
      final restored = repo.loadActiveSession();
      expect(restored, isNotNull);
      expect(restored!.id, 'local_1');
      expect(restored.note, 'Portón azul');

      await repo.clearActiveSession();
      expect(repo.loadActiveSession(), isNull);
    });

    test('buildNearbyRadiusFeatureCollection and computeQuickScenario work cleanly', () {
      final geo = buildNearbyRadiusFeatureCollection(
        const LngLat(-58.4027, -34.5917),
        500,
      );
      expect(geo, isNotNull);

      // Friday 2026-12-25 (Christmas holiday) -> eve1930 skips Fri/Sat/Sun to Mon 2026-12-28 19:30
      final christmas = artDateTimeToEpochMs('2026-12-25', '12:00');
      final eve = computeQuickScenario(
        scenario: QuickTimeScenario.eve1930,
        liveNowMs: christmas,
        holidays: const {'2026-12-25': 'Navidad'},
      );
      expect(eve.isCustom, isTrue);
      expect(toArtParts(eve.customStartMs).isoDate, '2026-12-28');
      expect(toArtParts(eve.customStartMs).hour, 19);
      expect(toArtParts(eve.customStartMs).minute, 30);

      final sat = computeQuickScenario(
        scenario: QuickTimeScenario.sat10,
        liveNowMs: christmas,
        holidays: const {'2026-12-25': 'Navidad'},
      );
      expect(toArtParts(sat.customStartMs).dow, 6);
      expect(toArtParts(sat.customStartMs).hour, 10);
      expect(sat.stayHours, 4);
    });
  });

  group('ParkingHomeScreen Phase 3 end-to-end UI flows', () {
    const channel = MethodChannel(ParkingAlarmService.methodChannelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    testWidgets(
      'search barrio, switch planned time, park here with native alarm, open Blinkay, and open Settings',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'baquia_legal_disclaimer_accepted_v1': true,
        });
        final nativeCalls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          nativeCalls.add(call.method);
          switch (call.method) {
            case 'hasNotificationPermission':
            case 'requestNotificationPermission':
            case 'canScheduleExactAlarms':
            case 'cancelParkingAlarm':
            case 'openExternalUrl':
              return true;
            case 'scheduleParkingAlarm':
              return <String, Object?>{
                'scheduled': true,
                'exact': true,
                'notificationPermissionGranted': true,
              };
            case 'openBlinkay':
              return 'web';
            case 'consumeDismissedSessionId':
              return null;
            default:
              return null;
          }
        });

        tester.platformDispatcher.localeTestValue = const Locale('es', 'AR');
        addTearDown(tester.platformDispatcher.clearLocaleTestValue);

        LngLat? flewTo;
        ValueChanged<List<SelectedFeature>>? triggerSelectAll;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
              offlineDataLoaderProvider.overrideWithValue(
                _FakeOfflineDataLoader(),
              ),
              locationServiceProvider.overrideWith(
                (ref) => _FakeLocationService(
                  clockService: ref.watch(officialClockServiceProvider),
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
                triggerSelectAll = onSelectFeatures;
                onMapReady(
                  ParkingMapHandle((lng, lat, {double zoom = 16.0}) async {
                    flewTo = LngLat(lng, lat);
                  }),
                );
                return const SizedBox.expand(key: ValueKey('mock-map'));
              },
            ),
          ),
        );

        await tester.pumpAndSettle();

        // 1. Search barrio autocomplete -> select Recoleta
        await tester.tap(find.byKey(const ValueKey('parking-search-input')));
        await tester.enterText(
          find.byKey(const ValueKey('parking-search-input')),
          'Reco',
        );
        await tester.pumpAndSettle();
        expect(find.text('Recoleta'), findsOneWidget);
        await tester.tap(find.text('Recoleta'));
        await tester.pumpAndSettle();
        expect(flewTo, const LngLat(-58.396, -34.588));

        // 2. Open Time Control Sheet -> select Sáb 10:00 (4 h)
        await tester.tap(find.byKey(const ValueKey('time-control-pill')));
        await tester.pumpAndSettle();
        expect(find.text('Horario y duración (ART · UTC-3)'), findsOneWidget);
        await tester.tap(find.text('Sáb 10:00 (4 h)'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Cerrar'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Horario simulado:'), findsOneWidget);

        // Return to Live mode via inline link
        await tester.tap(find.text('En vivo'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Horario simulado:'), findsNothing);

        // 3. Tap metered vereda -> open Blinkay & Park Here
        triggerSelectAll?.call([
          SelectedVereda(
            const LngLat(-58.4027, -34.5917),
            VeredaProps.fromMap({
              'id': 'v99',
              'calle': 'AGUERO',
              'alt': '1602 - 1700',
              'lado': 'D',
              'barrio': 'Recoleta',
              'rule': 5,
              'tar': 'simple',
            }),
          ),
        ]);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('card-open-blinkay-btn')), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('card-open-blinkay-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('card-open-blinkay-btn')));
        await tester.pumpAndSettle();
        expect(nativeCalls, contains('openBlinkay'));

        await tester.ensureVisible(
          find.byKey(const ValueKey('card-park-here-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('card-park-here-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('confirm-park-here-btn')), findsOneWidget);

        // Confirm Park Here -> schedules native alarm & shows ActiveSessionBanner
        await tester.ensureVisible(
          find.byKey(const ValueKey('confirm-park-here-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('confirm-park-here-btn')));
        await tester.pumpAndSettle();
        expect(nativeCalls, contains('scheduleParkingAlarm'));
        expect(find.byKey(const ValueKey('active-session-banner')), findsOneWidget);

        // Finish session -> confirms dialog, cancels native alarm & hides banner
        await tester.tap(find.byKey(const ValueKey('finish-session-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('confirm-finish-session-btn')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('confirm-finish-session-btn')));
        await tester.pumpAndSettle();
        expect(nativeCalls, contains('cancelParkingAlarm'));
        expect(find.byKey(const ValueKey('active-session-banner')), findsNothing);

        // 4. Open full Settings Hub and verify searchable categorized sub-pages
        await tester.tap(find.byTooltip('Abrir ajustes'));
        await tester.pumpAndSettle();
        expect(find.text('Ajustes · Baquía Estacionar'), findsOneWidget);
        expect(find.byKey(const ValueKey('settings-search-input')), findsOneWidget);
        expect(find.byKey(const ValueKey('settings-hub-appearance')), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('settings-search-input')),
          'daltonismo',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        final colorblindTitle = find.text('Paleta apta daltonismo (Okabe-Ito)');
        await tester.scrollUntilVisible(
          colorblindTitle,
          300,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(colorblindTitle, findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('settings-search-input')),
          'fuentes',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        final legalHeading = find.text('Fuentes y atribución legal');
        await tester.scrollUntilVisible(
          legalHeading,
          300,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(legalHeading, findsOneWidget);
      },
    );

    testWidgets(
      'ParkHereSheet shows overwrite warning, source chip, and advanced calendar schedule controls',
      (tester) async {
        // Holiday (2026-12-25 12:17 ART): 1h stay ends 13:17 today while Blinkay starts tomorrow 08:00
        final startMs = artDateTimeToEpochMs('2026-12-25', '12:17');
        final existing = ParkingSession(
          id: 'prev_1',
          ownerId: 'local',
          lat: -34.59,
          lng: -58.40,
          street: 'FRENCH',
          altura: '2801 - 2899',
          lado: 'D',
          barrio: 'Recoleta',
          rule: RuleCode.permitted24h,
          tarifa: TarifaType.none,
          blinkayAddress: '',
          parkedAtMs: startMs - 600000,
          stayHours: 1,
          reminderEnabled: true,
          reminderLeadMin: 30,
          nextChangeMs: 0,
          note: '',
          active: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ParkHereSheet(
                draft: const ParkHereDraft(
                  lat: -34.59,
                  lng: -58.40,
                  street: 'JUNCAL',
                  altura: '2602 - 2700',
                  lado: 'D',
                  barrio: 'Recoleta',
                  rule: RuleCode.meteredSimple,
                  tarifa: TarifaType.simple,
                  source: ParkHereSource.selectedCurb,
                ),
                startMs: startMs,
                liveNowMs: startMs,
                initialStayHours: 1,
                initialReminderEnabled: true,
                initialReminderLeadMin: 30,
                holidays: const {'2026-12-25': 'Navidad'},
                existingSession: existing,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Source badge & overwrite warning visible
        expect(find.text('Vereda seleccionada'), findsOneWidget);
        expect(find.byKey(const ValueKey('park-overwrite-warning')), findsOneWidget);
        // Auto mode picks 1h stay end (13:17 -> alert 12:47), NOT tomorrow 07:30!
        expect(find.textContaining('12:47'), findsOneWidget);
        expect(find.textContaining('fin de estadía · 13:17'), findsOneWidget);

        // Expand advanced calendar schedule section
        await tester.ensureVisible(
          find.byKey(const ValueKey('park-advanced-schedule-toggle')),
        );
        await tester.tap(
          find.byKey(const ValueKey('park-advanced-schedule-toggle')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('fixed-stay-end-switch')), findsOneWidget);
        expect(find.byKey(const ValueKey('alarm-mode-auto-chip')), findsOneWidget);
        expect(find.byKey(const ValueKey('alarm-mode-rule-chip')), findsOneWidget);
        expect(find.byKey(const ValueKey('alarm-mode-custom-chip')), findsOneWidget);

        // Switch to "Antes de la regla" -> switches preview to tomorrow 07:30 (08:00 change)
        await tester.ensureVisible(
          find.byKey(const ValueKey('alarm-mode-rule-chip')),
        );
        await tester.tap(find.byKey(const ValueKey('alarm-mode-rule-chip')));
        await tester.pumpAndSettle();
        expect(find.textContaining('07:30'), findsOneWidget);
        expect(find.textContaining('cambio de regla · 08:00'), findsOneWidget);

        // Switch to "Hora exacta" -> shows date & time pickers for custom alarm
        await tester.ensureVisible(
          find.byKey(const ValueKey('alarm-mode-custom-chip')),
        );
        await tester.tap(find.byKey(const ValueKey('alarm-mode-custom-chip')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('custom-alarm-date-btn')), findsOneWidget);
        expect(find.byKey(const ValueKey('custom-alarm-time-btn')), findsOneWidget);
      },
    );

    testWidgets(
      'ParkingHomeScreen bounds map above Android bottom nav bar and enforces mandatory clickwrap legal modal (v1)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(412, 820);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
              offlineDataLoaderProvider
                  .overrideWithValue(_FakeOfflineDataLoader()),
              locationServiceProvider.overrideWith(
                (ref) => _FakeLocationService(
                  clockService: ref.watch(officialClockServiceProvider),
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
                return const SizedBox.expand(key: ValueKey('mock-map'));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Map viewport stops cleanly ABOVE the 48dp Android bottom navigation bar
        final mapRect = tester.getRect(
          find.byKey(const ValueKey('map-viewport-container')),
        );
        expect(mapRect.bottom, lessThanOrEqualTo(820.0 - 48.0));

        // First-launch mandatory scrollwrap + checkbox legal modal appears automatically
        expect(find.byKey(const ValueKey('legal-clickwrap-dialog')), findsOneWidget);

        // Tapping outside barrier or tapping Continue before scrolling/checking cannot dismiss modal
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('legal-dialog-accept-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('legal-clickwrap-dialog')), findsOneWidget);

        // Scroll terms to the bottom to enable the acceptance checkbox
        await tester.drag(
          find.byKey(const ValueKey('legal-scroll-view')),
          const Offset(0, -1200),
        );
        await tester.pumpAndSettle();

        // Continue still stays disabled until the checkbox is checked
        await tester.tap(find.byKey(const ValueKey('legal-dialog-accept-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('legal-clickwrap-dialog')), findsOneWidget);

        // Check acceptance box and tap Continue -> unlocks app & persists v1 + timestamp
        await tester.tap(find.byKey(const ValueKey('legal-accept-checkbox')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('legal-dialog-accept-btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('legal-clickwrap-dialog')), findsNothing);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('baquia_legal_disclaimer_accepted_v1'), isTrue);
        expect(prefs.getString('baquia_legal_disclaimer_version'), 'v1');
        expect(
          prefs.getInt('baquia_legal_disclaimer_accepted_at_ms'),
          greaterThan(0),
        );

        // Tapping attribution pill later re-opens full legal dialog voluntarily (no checkbox required)
        await tester.tap(
          find.byKey(const ValueKey('map-attribution-legal-btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('legal-accept-checkbox')), findsNothing);
        expect(find.byKey(const ValueKey('legal-dialog-accept-btn')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('legal-dialog-accept-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('legal-clickwrap-dialog')), findsNothing);
      },
    );
  });
}
