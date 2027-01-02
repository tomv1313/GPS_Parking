import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/data/offline_data_loader.dart';
import 'package:gps_parking/data/parking_session_repository.dart';
import 'package:gps_parking/data/preferences_repository.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/presentation/parking_home_screen.dart';
import 'package:gps_parking/presentation/providers/parking_providers.dart';
import 'package:gps_parking/presentation/widgets/park_here_sheet.dart';
import 'package:gps_parking/services/local_pmtiles_provider.dart';
import 'package:gps_parking/services/parking_alarm_service.dart';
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

void main() {
  const nativeChannel = MethodChannel('ar.com.hqsolutions.estacionar/native');

  group('Alarm Matrix E2E — All 3 Profiles, Schedule Modes & Edit Configured Alarm', () {
    late List<MethodCall> nativeCalls;

    setUp(() {
      nativeCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (call) async {
        nativeCalls.add(call);
        switch (call.method) {
          case 'hasNotificationPermission':
            return true;
          case 'requestNotificationPermission':
            return true;
          case 'canScheduleExactAlarms':
            return true;
          case 'consumeDismissedSessionId':
            return null;
          case 'scheduleParkingAlarm':
            final args = call.arguments as Map<Object?, Object?>;
            final trigger = (args['triggerAtMs'] as num?)?.toInt() ?? 0;
            return <String, Object?>{
              'scheduled': trigger > 0,
              'exact': trigger > 0,
              'notificationPermissionGranted': true,
            };
          case 'testParkingAlarm':
            return true;
          case 'cancelParkingAlarm':
            return true;
          case 'setKeepScreenOn':
            return true;
          default:
            return null;
        }
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, null);
    });

    test('All 3 alert profiles (Soft, Medium, Intense) dispatch exact native payloads, persist custom edits, and restore defaults', () async {
      final svc = ParkingAlarmService();
      // Weekday morning 09:00 ART on permitted 24h street, stay 3h -> ends 12:00, lead 30m -> alarm 11:30
      final startMs = artDateTimeToEpochMs('2027-01-04', '09:00');
      final session = ParkingSession(
        id: 'sess-prof-1',
        ownerId: 'local',
        lat: -34.5917,
        lng: -58.4027,
        street: 'SANTA FE AV.',
        altura: '2400',
        lado: 'D',
        barrio: 'RECOLETA',
        rule: RuleCode.permitted24h,
        tarifa: TarifaType.none,
        blinkayAddress: '',
        parkedAtMs: startMs,
        stayHours: 3,
        reminderEnabled: true,
        reminderLeadMin: 30,
        nextChangeMs: 0,
        note: 'Frente a farmacia',
        active: true,
      );

      // 1. Default payloads for all 3 profiles
      final defaults = resolveAlertProfiles(null);
      for (final profile in AlertProfile.values) {
        final cfg = defaults[profile]!;
        nativeCalls.clear();
        final outcome = await svc.scheduleForSession(
          session,
          soundEnabled: cfg.soundAlerts,
          hapticEnabled: cfg.hapticAlerts,
          nowMs: startMs,
          showOngoing: true,
          lang: AppLang.es,
          alarmTone: cfg.alarmTone,
          vibrationPattern: cfg.vibrationPattern,
          vibrationOnly: cfg.vibrationOnly,
          ttsEnabled: cfg.ttsAlerts,
        );
        expect(outcome.scheduled, isTrue);
        expect(outcome.exact, isTrue);
        expect(outcome.triggerAtMs, artDateTimeToEpochMs('2027-01-04', '11:30'));

        final sched = nativeCalls.lastWhere((c) => c.method == 'scheduleParkingAlarm');
        final args = sched.arguments as Map<Object?, Object?>;
        expect(args['alarmTone'], cfg.alarmTone.value);
        expect(args['vibrationPattern'], cfg.vibrationPattern.value);
        expect(args['vibrationOnly'], cfg.vibrationOnly);
        expect(args['soundEnabled'], cfg.soundAlerts);
        expect(args['hapticEnabled'], cfg.hapticAlerts);
        expect(args['ttsEnabled'], cfg.ttsAlerts);

        // Also test testAlarm for each profile
        await svc.testAlarm(
          lang: AppLang.es,
          soundEnabled: cfg.soundAlerts,
          hapticEnabled: cfg.hapticAlerts,
          alarmTone: cfg.alarmTone,
          vibrationPattern: cfg.vibrationPattern,
          vibrationOnly: cfg.vibrationOnly,
          ttsEnabled: cfg.ttsAlerts,
        );
        final testCall = nativeCalls.lastWhere((c) => c.method == 'testParkingAlarm');
        final testArgs = testCall.arguments as Map<Object?, Object?>;
        expect(testArgs['alarmTone'], cfg.alarmTone.value);
        expect(testArgs['ttsEnabled'], cfg.ttsAlerts);
      }

      // 2. Customize all 3 profiles independently, verify persistence & switching
      SharedPreferences.setMockInitialValues({});
      final repo = await PreferencesRepository.open();
      final customized = <AlertProfile, AlertProfileConfig>{
        AlertProfile.soft: defaultAlertProfileConfig(AlertProfile.soft)
            .copyWith(vibrationOnly: true, soundAlerts: false),
        AlertProfile.medium: defaultAlertProfileConfig(AlertProfile.medium)
            .copyWith(alarmTone: AlarmTone.bell, ttsAlerts: true),
        AlertProfile.intense: defaultAlertProfileConfig(AlertProfile.intense)
            .copyWith(alarmTone: AlarmTone.chime, vibrationPattern: VibrationPattern.off),
      };
      await repo.savePatch(
        StoredPreferences(
          alertProfile: AlertProfile.medium,
          alertProfiles: customized,
          alarmTone: AlarmTone.bell,
          ttsAlerts: true,
        ),
      );
      final loaded = repo.load();
      expect(isAlertProfileCustomized(loaded.alertProfiles, AlertProfile.soft), isTrue);
      expect(isAlertProfileCustomized(loaded.alertProfiles, AlertProfile.medium), isTrue);
      expect(isAlertProfileCustomized(loaded.alertProfiles, AlertProfile.intense), isTrue);

      // Verify customized soft sends vibrationOnly=true, customized medium sends bell+tts, customized intense sends chime+off
      for (final entry in resolveAlertProfiles(loaded.alertProfiles).entries) {
        nativeCalls.clear();
        final cfg = entry.value;
        await svc.scheduleForSession(
          session,
          soundEnabled: cfg.soundAlerts,
          hapticEnabled: cfg.hapticAlerts,
          nowMs: startMs,
          alarmTone: cfg.alarmTone,
          vibrationPattern: cfg.vibrationPattern,
          vibrationOnly: cfg.vibrationOnly,
          ttsEnabled: cfg.ttsAlerts,
        );
        final args =
            nativeCalls.lastWhere((c) => c.method == 'scheduleParkingAlarm').arguments
                as Map<Object?, Object?>;
        expect(args['alarmTone'], cfg.alarmTone.value);
        expect(args['vibrationPattern'], cfg.vibrationPattern.value);
        expect(args['vibrationOnly'], cfg.vibrationOnly);
        expect(args['ttsEnabled'], cfg.ttsAlerts);
      }
    });

    test('Both schedule modes (Estimated Duration vs Fixed Calendar Departure & Exact Custom Time) compute exact triggers', () async {
      final svc = ParkingAlarmService();
      // Monday 2027-01-04 06:00 ART on an Avenue (Prohibited Mon-Fri 07:00-21:00)
      final startMs = artDateTimeToEpochMs('2027-01-04', '06:00');
      final ruleChangeAt7 = artDateTimeToEpochMs('2027-01-04', '07:00');

      // Mode 1A: Estimated stay ends AFTER rule change (stay 4h -> 10:00, rule changes at 07:00, lead 20m -> fires 06:40 before rule!)
      final mode1RuleFirst = ParkingSession(
        id: 'm1a',
        ownerId: 'local',
        lat: -34.59,
        lng: -58.40,
        street: 'CABILDO AV.',
        altura: '1500',
        lado: 'I',
        barrio: 'BELGRANO',
        rule: RuleCode.avenueProhibited7to21,
        tarifa: TarifaType.none,
        blinkayAddress: '',
        parkedAtMs: startMs,
        stayHours: 4,
        reminderEnabled: true,
        reminderLeadMin: 20,
        nextChangeMs: ruleChangeAt7,
        note: '',
        active: true,
      );
      final res1a = await svc.scheduleForSession(
        mode1RuleFirst,
        soundEnabled: true,
        hapticEnabled: true,
        nowMs: startMs,
      );
      expect(res1a.scheduled, isTrue);
      expect(res1a.triggerAtMs, artDateTimeToEpochMs('2027-01-04', '06:40'));

      // Mode 1B: Estimated stay ends BEFORE rule change (parked 05:00, stay 1h -> 06:00, rule changes 07:00, lead 15m -> fires 05:45 before stay end!)
      final earlyStart = artDateTimeToEpochMs('2027-01-04', '05:00');
      final mode1StayFirst = ParkingSession(
        id: 'm1b',
        ownerId: 'local',
        lat: -34.59,
        lng: -58.40,
        street: 'CABILDO AV.',
        altura: '1500',
        lado: 'I',
        barrio: 'BELGRANO',
        rule: RuleCode.avenueProhibited7to21,
        tarifa: TarifaType.none,
        blinkayAddress: '',
        parkedAtMs: earlyStart,
        stayHours: 1,
        reminderEnabled: true,
        reminderLeadMin: 15,
        nextChangeMs: ruleChangeAt7,
        note: '',
        active: true,
      );
      final res1b = await svc.scheduleForSession(
        mode1StayFirst,
        soundEnabled: true,
        hapticEnabled: true,
        nowMs: earlyStart,
      );
      expect(res1b.scheduled, isTrue);
      expect(res1b.triggerAtMs, artDateTimeToEpochMs('2027-01-04', '05:45'));

      // Mode 2A: Fixed calendar departure ("Me quedo hasta 18:00") on 24h free street, lead 25m -> fires 17:35
      final morningStart = artDateTimeToEpochMs('2027-01-04', '09:00');
      final depart18 = artDateTimeToEpochMs('2027-01-04', '18:00');
      final mode2FixedDep = ParkingSession(
        id: 'm2a',
        ownerId: 'local',
        lat: -34.59,
        lng: -58.40,
        street: 'ARENALES',
        altura: '1800',
        lado: 'D',
        barrio: 'RECOLETA',
        rule: RuleCode.permitted24h,
        tarifa: TarifaType.none,
        blinkayAddress: '',
        parkedAtMs: morningStart,
        stayHours: 9,
        reminderEnabled: true,
        reminderLeadMin: 25,
        nextChangeMs: 0,
        note: 'Horario oficina',
        active: true,
        plannedEndMs: depart18,
        alarmMode: ParkingAlarmMode.auto,
      );
      final res2a = await svc.scheduleForSession(
        mode2FixedDep,
        soundEnabled: true,
        hapticEnabled: true,
        nowMs: morningStart,
      );
      expect(res2a.scheduled, isTrue);
      expect(res2a.triggerAtMs, artDateTimeToEpochMs('2027-01-04', '17:35'));

      // Mode 2B: Exact custom alarm time ("Quiero que suene a las 17:15") overrides rule change & lead minutes
      final exact1715 = artDateTimeToEpochMs('2027-01-04', '17:15');
      final mode2Exact = ParkingSession(
        id: 'm2b',
        ownerId: 'local',
        lat: -34.59,
        lng: -58.40,
        street: 'ARENALES',
        altura: '1800',
        lado: 'D',
        barrio: 'RECOLETA',
        rule: RuleCode.meteredSimple,
        tarifa: TarifaType.simple,
        blinkayAddress: 'ARENALES 1800',
        parkedAtMs: morningStart,
        stayHours: 9,
        reminderEnabled: true,
        reminderLeadMin: 30,
        nextChangeMs: artDateTimeToEpochMs('2027-01-04', '10:00'),
        note: 'Reunión',
        active: true,
        plannedEndMs: depart18,
        alarmMode: ParkingAlarmMode.customExactTime,
        customAlarmAtMs: exact1715,
      );
      final res2b = await svc.scheduleForSession(
        mode2Exact,
        soundEnabled: true,
        hapticEnabled: true,
        nowMs: morningStart,
      );
      expect(res2b.scheduled, isTrue);
      expect(res2b.triggerAtMs, exact1715);
    });

    testWidgets('ParkHereSheet edit mode pre-populates all saved values (note, stay, lead, fixed departure & exact alarm) and preserves session ID', (tester) async {
      tester.view.physicalSize = const Size(480, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final startMs = artDateTimeToEpochMs('2027-01-04', '09:00');
      final depart18 = artDateTimeToEpochMs('2027-01-04', '18:00');
      final exact1715 = artDateTimeToEpochMs('2027-01-04', '17:15');

      final existing = ParkingSession(
        id: 'sess-edit-42',
        ownerId: 'uid-99',
        lat: -34.5917,
        lng: -58.4027,
        street: 'ARENALES',
        altura: '1850',
        lado: 'D',
        barrio: 'RECOLETA',
        rule: RuleCode.meteredSimple,
        tarifa: TarifaType.simple,
        blinkayAddress: 'ARENALES 1850',
        parkedAtMs: startMs,
        stayHours: 9,
        reminderEnabled: true,
        reminderLeadMin: 45,
        nextChangeMs: 0,
        note: 'Frente al kiosco verde',
        active: true,
        plannedEndMs: depart18,
        alarmMode: ParkingAlarmMode.customExactTime,
        customAlarmAtMs: exact1715,
      );

      ParkHereSubmission? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showModalBottomSheet<ParkHereSubmission>(
                      context: ctx,
                      isScrollControlled: true,
                      builder: (_) => ParkHereSheet(
                        draft: ParkHereDraft(
                          lat: existing.lat,
                          lng: existing.lng,
                          street: existing.street,
                          altura: existing.altura,
                          lado: existing.lado,
                          barrio: existing.barrio,
                          rule: existing.rule,
                          tarifa: existing.tarifa,
                          source: ParkHereSource.activeSession,
                        ),
                        startMs: existing.parkedAtMs,
                        liveNowMs: startMs + 10 * 60000,
                        initialStayHours: 3,
                        initialReminderEnabled: false,
                        initialReminderLeadMin: 10,
                        holidays: const {},
                        existingSession: existing,
                        editingSession: existing,
                        initialShowOngoing: false,
                        lang: AppLang.es,
                      ),
                    );
                  },
                  child: const Text('Open Edit'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Edit'));
      await tester.pumpAndSettle();

      // Edit title, active session source chip, NO overwrite warning, Save changes CTA
      expect(find.text('Editar alarma y estacionamiento'), findsOneWidget);
      expect(find.text('Estacionamiento activo'), findsOneWidget);
      expect(find.byKey(const ValueKey('park-overwrite-warning')), findsNothing);
      expect(find.text('Guardar cambios'), findsOneWidget);

      // Saved note, fixed departure (18:00), and exact alarm (17:15) are pre-populated & advanced panel is auto-expanded!
      expect(find.text('Frente al kiosco verde'), findsOneWidget);
      expect(find.text('18:00 ART'), findsOneWidget);
      expect(find.text('17:15 ART'), findsOneWidget);

      // Edit note and switch alarm mode back to Auto (uses 45 min before 18:00 -> 17:15)
      await tester.enterText(
        find.widgetWithText(TextField, 'Frente al kiosco verde'),
        'Cerca de la esquina',
      );
      await tester.tap(find.byKey(const ValueKey('alarm-mode-auto-chip')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('confirm-park-here-btn')));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.session.id, 'sess-edit-42');
      expect(result!.session.ownerId, 'uid-99');
      expect(result!.session.parkedAtMs, startMs);
      expect(result!.session.note, 'Cerca de la esquina');
      expect(result!.session.plannedEndMs, depart18);
      expect(result!.session.alarmMode, ParkingAlarmMode.auto);
      expect(result!.session.customAlarmAtMs, isNull);
      expect(result!.session.reminderLeadMin, 45);
      expect(result!.showOngoingNotification, isFalse);
    });

    testWidgets('ParkingHomeScreen E2E: edit active alarm from banner, re-schedule native AlarmManager, and turn off alarm', (tester) async {
      tester.view.physicalSize = const Size(480, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.localeTestValue = const Locale('es', 'AR');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final savedSession = ParkingSession(
        id: 'sess-home-1',
        ownerId: 'local',
        lat: -34.5917,
        lng: -58.4027,
        street: 'SANTA FE AV.',
        altura: '2400',
        lado: 'D',
        barrio: 'RECOLETA',
        rule: RuleCode.permitted24h,
        tarifa: TarifaType.none,
        blinkayAddress: '',
        parkedAtMs: nowMs - 15 * 60000,
        stayHours: 3,
        reminderEnabled: true,
        reminderLeadMin: 20,
        nextChangeMs: 0,
        note: 'Nota original',
        active: true,
      );

      SharedPreferences.setMockInitialValues({
        'baquia_legal_disclaimer_accepted_v1': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final sessRepo = ParkingSessionRepository(prefs);
      await sessRepo.saveActiveSession(savedSession);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localPmtilesProvider.overrideWithValue(_FakePmtilesProvider()),
            offlineDataLoaderProvider
                .overrideWithValue(_FakeOfflineDataLoader()),
          ],
          child: MaterialApp(
            home: ParkingHomeScreen(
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
                  const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // ActiveSessionBanner renders with Edit alarm button
      final editBtn = find.byKey(const ValueKey('edit-session-btn'));
      expect(editBtn, findsOneWidget);

      await tester.ensureVisible(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      // Existing note & Edit title pre-populated
      expect(find.text('Editar alarma y estacionamiento'), findsOneWidget);
      expect(find.text('Nota original'), findsOneWidget);

      // Switch to 6h stay and 45m lead, then save
      await tester.tap(find.text('6 h'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('45 min'));
      await tester.pumpAndSettle();

      nativeCalls.clear();
      await tester.tap(find.byKey(const ValueKey('confirm-park-here-btn')));
      await tester.pumpAndSettle();

      final schedCalls = nativeCalls.where((c) => c.method == 'scheduleParkingAlarm').toList();
      expect(schedCalls, isNotEmpty);
      final schedArgs = schedCalls.last.arguments as Map<Object?, Object?>;
      expect(schedArgs['sessionId'], 'sess-home-1');
      expect((schedArgs['triggerAtMs'] as num).toInt(), greaterThan(0));

      // Verify updated session persisted in repo
      final reloaded = sessRepo.loadActiveSession();
      expect(reloaded?.id, 'sess-home-1');
      expect(reloaded?.stayHours, 6);
      expect(reloaded?.reminderLeadMin, 45);
      expect(reloaded?.note, 'Nota original');

      // Now edit again after SnackBar dismisses and disable reminder -> verify native alarm is cleared (triggerAtMs == 0)
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Programar alarma nativa'));
      await tester.pumpAndSettle();

      nativeCalls.clear();
      await tester.tap(find.byKey(const ValueKey('confirm-park-here-btn')));
      await tester.pumpAndSettle();

      final offCalls = nativeCalls.where((c) => c.method == 'scheduleParkingAlarm').toList();
      expect(offCalls, isNotEmpty);
      final offArgs = offCalls.last.arguments as Map<Object?, Object?>;
      expect((offArgs['triggerAtMs'] as num).toInt(), 0);
      expect(sessRepo.loadActiveSession()?.reminderEnabled, isFalse);
    });
  });
}
