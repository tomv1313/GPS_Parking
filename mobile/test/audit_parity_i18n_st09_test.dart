import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/core/street_links.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/services/parking_alarm_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ST-09 GPS_Parking Mobile parity & ES/EN/PT i18n', () {
    test('fmtArtDayTag and fmtArtShort localize across ES / EN / PT', () {
      final monMs = DateTime.utc(2026, 8, 17, 12, 0).millisecondsSinceEpoch;
      final tueMs = DateTime.utc(2026, 8, 18, 12, 0).millisecondsSinceEpoch;

      expect(fmtArtDayTag(monMs, lang: 'es'), 'Lun 17/08');
      expect(fmtArtDayTag(monMs, lang: 'en'), 'Mon 17/08');
      expect(fmtArtDayTag(monMs, lang: 'pt'), 'Seg 17/08');

      expect(
        fmtArtShort(monMs, referenceMs: monMs, lang: 'es'),
        'Hoy Lun 17 09:00',
      );
      expect(
        fmtArtShort(monMs, referenceMs: monMs, lang: 'en'),
        'Today Mon 17 09:00',
      );
      expect(
        fmtArtShort(monMs, referenceMs: monMs, lang: 'pt'),
        'Hoje Seg 17 09:00',
      );

      expect(
        fmtArtShort(tueMs, referenceMs: monMs, lang: 'es'),
        'Mañana Mar 18 09:00',
      );
      expect(
        fmtArtShort(tueMs, referenceMs: monMs, lang: 'en'),
        'Tomorrow Tue 18 09:00',
      );
      expect(
        fmtArtShort(tueMs, referenceMs: monMs, lang: 'pt'),
        'Amanhã Ter 18 09:00',
      );
    });

    test('formatFeriaWeeklySchedule and buildParkingReminderIcs localize ES / EN / PT', () {
      expect(
        formatFeriaWeeklySchedule(dow: 3, h0: 480, h1: 840, lang: 'en'),
        'Every Wednesday · 08:00–14:00 h',
      );
      expect(
        formatFeriaWeeklySchedule(dow: 3, h0: 480, h1: 840, lang: 'pt'),
        'Todas as quartas · 08:00–14:00 h',
      );

      final targetMs = DateTime.utc(2026, 9, 10, 11, 0).millisecondsSinceEpoch;
      final enIcs = buildParkingReminderIcs(
        street: 'Av. Santa Fe',
        altura: '2400',
        barrio: 'Recoleta',
        targetMs: targetMs,
        leadMin: 30,
        isMetered: true,
        lang: 'en',
      );
      final ptIcs = buildParkingReminderIcs(
        street: 'Av. Santa Fe',
        altura: '2400',
        barrio: 'Recoleta',
        targetMs: targetMs,
        leadMin: 30,
        isMetered: true,
        lang: 'pt',
      );
      expect(enIcs, contains('BEGIN:VCALENDAR'));
      expect(enIcs, contains('Activate Blinkay'));
      expect(ptIcs, contains('Ativar Blinkay'));
    });

    test('Portuguese strings avoid Spanish leftovers (Configurações, Foto mais recente)', () {
      final pt = ParkingStrings(AppLang.pt);
      expect(pt.s('settingsScreenTitle'), contains('Configurações'));
      expect(pt.s('verdictManualReviewPost'), contains('Foto mais recente'));
      expect(pt.s('cloudRestoreSuccess'), contains('Configurações'));
      expect(pt.s('disableOfflineToSignIn'), isNot(contains('Ajustes')));
    });

    test('buildStreetInspectLinks propagates language code to labels', () {
      final enLinks =
          buildStreetInspectLinks(-34.6037, -58.3816, langCode: 'en');
      final ptLinks =
          buildStreetInspectLinks(-34.6037, -58.3816, langCode: 'pt');
      expect(enLinks.any((l) => l.label.contains('Satellite')), isTrue);
      expect(ptLinks.any((l) => l.label.contains('Satélite')), isTrue);
    });

    test('computeSessionAlarmTarget supports nightBeforeAlertEnabled & escalatedReminders', () {
      // Parked 2026-08-17 18:00 ART until 2026-08-18 07:00 ART
      final nowMs = DateTime.utc(2026, 8, 17, 21, 0).millisecondsSinceEpoch;
      final tomorrow7amMs = DateTime.utc(2026, 8, 18, 10, 0).millisecondsSinceEpoch;
      final session = ParkingSession(
        id: 'sess_night',
        ownerId: 'u1',
        lat: -34.6037,
        lng: -58.3816,
        street: 'Av. Callao',
        altura: '500',
        lado: 'D',
        barrio: 'San Nicolás',
        rule: RuleCode.avenueProhibited7to21,
        tarifa: TarifaType.none,
        blinkayAddress: '',
        parkedAtMs: nowMs,
        stayHours: 14,
        reminderEnabled: true,
        reminderLeadMin: 30,
        nextChangeMs: tomorrow7amMs,
        note: '',
        active: true,
      );

      final nightTarget = computeSessionAlarmTarget(
        session,
        nowMs: nowMs,
        nightBeforeAlertEnabled: true,
        nightBeforeAlertHour: 21,
      );
      expect(nightTarget, isNotNull);
      expect(nightTarget!.isNightBefore, isTrue);
      expect(fmtArtHM(nightTarget.triggerAtMs), '21:00');

      // Inside primary lead window (06:40 ART), secondary lead (10 min -> 06:50 ART) arms cleanly.
      final insidePrimaryMs = DateTime.utc(2026, 8, 18, 9, 40).millisecondsSinceEpoch;
      final escalatedTarget = computeSessionAlarmTarget(
        session,
        nowMs: insidePrimaryMs,
        escalatedReminders: true,
        secondaryLeadMin: 10,
      );
      expect(escalatedTarget, isNotNull);
      expect(escalatedTarget!.isEscalatedSecondary, isTrue);
      expect(fmtArtHM(escalatedTarget.triggerAtMs), '06:50');
    });

    test('ParkingAlarmService.isDeviceCharging returns false gracefully when plugin absent', () async {
      const ch = MethodChannel('ar.com.hqsolutions.estacionar/test_st09');
      final svc = ParkingAlarmService(methodChannel: ch);
      expect(await svc.isDeviceCharging(), isFalse);
    });
  });
}
