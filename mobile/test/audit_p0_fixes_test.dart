import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/domain/parking_rules.dart';
import 'package:gps_parking/services/parking_alarm_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0 Audit Remediation Regressions (GPS_Parking Mobile)', () {
    test('[P0-PARKING] Night-before and escalated reminders schedule BOTH primary and secondary native slots independently', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel(ParkingAlarmService.methodChannelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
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
            .setMockMethodCallHandler(channel, null);
      });

      final service = ParkingAlarmService(methodChannel: channel);

      // Parked today at 18:00 ART; rule changes tomorrow 08:00 ART.
      final nowMs = artDateTimeToEpochMs('2026-09-09', '18:00');
      final tomorrow8am = artDateTimeToEpochMs('2026-09-10', '08:00');
      final session = ParkingSession(
        id: 'sess_night_before',
        ownerId: 'u_test',
        lat: -34.6037,
        lng: -58.3816,
        street: 'Av. Santa Fe',
        altura: '1500',
        lado: 'D',
        barrio: 'Recoleta',
        rule: RuleCode.meteredSimple,
        tarifa: TarifaType.simple,
        blinkayAddress: 'Av. Santa Fe 1500',
        parkedAtMs: nowMs,
        stayHours: 2.0,
        nextChangeMs: tomorrow8am,
        reminderLeadMin: 30,
        reminderEnabled: true,
        note: '',
        active: true,
        alarmMode: ParkingAlarmMode.ruleChangeOnly,
      );

      final outcome = await service.scheduleForSession(
        session,
        soundEnabled: true,
        hapticEnabled: true,
        nowMs: nowMs,
        lang: AppLang.es,
        nightBeforeAlertEnabled: true,
        nightBeforeAlertHour: 21,
      );

      expect(outcome.scheduled, isTrue);
      expect(outcome.triggerAtMs, equals(artDateTimeToEpochMs('2026-09-09', '21:00')));
      expect(outcome.secondaryTriggerAtMs, equals(artDateTimeToEpochMs('2026-09-10', '07:30')));
      expect(calls.length, equals(1));
      final args = calls.first.arguments as Map<Object?, Object?>;
      expect(args['triggerAtMs'], equals(artDateTimeToEpochMs('2026-09-09', '21:00')));
      expect(args['secondaryTriggerAtMs'], equals(artDateTimeToEpochMs('2026-09-10', '07:30')));
      expect(args['title'].toString(), contains('Recordatorio nocturno'));
      expect(args['secondaryTitle'].toString(), contains('Blinkay'));
      expect(args['secondaryBody'].toString(), isNotEmpty);

      // Escalated reminders on same-day session schedule both 30-min primary and 10-min secondary slots
      calls.clear();
      final sameDayStart = artDateTimeToEpochMs('2026-09-09', '09:00');
      final sameDayEnd = artDateTimeToEpochMs('2026-09-09', '11:00');
      final escalatedSession = ParkingSession(
        id: 'sess_escalated',
        ownerId: 'u_test',
        lat: -34.6037,
        lng: -58.3816,
        street: 'Av. Callao',
        altura: '400',
        lado: 'I',
        barrio: 'San Nicolás',
        rule: RuleCode.permitted24h,
        tarifa: TarifaType.none,
        blinkayAddress: '',
        parkedAtMs: sameDayStart,
        stayHours: 2.0,
        nextChangeMs: sameDayEnd,
        reminderLeadMin: 30,
        reminderEnabled: true,
        note: '',
        active: true,
      );
      final escOutcome = await service.scheduleForSession(
        escalatedSession,
        soundEnabled: true,
        hapticEnabled: true,
        nowMs: sameDayStart,
        lang: AppLang.pt,
        escalatedReminders: true,
        secondaryLeadMin: 10,
      );
      expect(escOutcome.triggerAtMs, equals(artDateTimeToEpochMs('2026-09-09', '10:30')));
      expect(escOutcome.secondaryTriggerAtMs, equals(artDateTimeToEpochMs('2026-09-09', '10:50')));
      final escArgs = calls.first.arguments as Map<Object?, Object?>;
      expect(escArgs['secondaryTriggerAtMs'], equals(artDateTimeToEpochMs('2026-09-09', '10:50')));
      expect(escArgs['secondaryTitle'].toString(), isNotEmpty);
    });

    test('[P0-PARKING] All Dart presentation files supply required i18n {placeholder} arguments across ES/EN/PT', () {
      final esCatalog = ParkingStrings(AppLang.es);
      final catalogSrc = File('lib/core/i18n/parking_strings.dart').readAsStringSync();
      final keyPlaceholders = <String, Set<String>>{};
      final entryRe = RegExp(r"'([a-zA-Z0-9_]+)'\s*:\s*'([^']*\{[a-zA-Z0-9_]+\}[^']*)'");
      for (final m in entryRe.allMatches(catalogSrc)) {
        final key = m.group(1)!;
        final val = m.group(2)!;
        final vars = RegExp(r'\{([a-zA-Z0-9_]+)\}')
            .allMatches(val)
            .map((x) => x.group(1)!)
            .toSet();
        keyPlaceholders.putIfAbsent(key, () => vars);
      }

      for (final lang in AppLang.values) {
        final tr = ParkingStrings(lang);
        expect(
          tr.s('parkedSince', {'time': '10:00', 'elapsed': '15 min'}),
          isNot(contains('{')),
        );
        expect(
          tr.s('alarmToneSystemDefault', {'preset': 'Default'}),
          isNot(contains('{')),
        );
        expect(
          tr.s('yourReportBadge', {'confirm': '3', 'gone': '1'}),
          isNot(contains('{')),
        );
        expect(
          tr.s('voteConfirmBtn', {'count': '3'}),
          isNot(contains('{')),
        );
        expect(
          tr.s('voteGoneBtn', {'count': '1'}),
          isNot(contains('{')),
        );
      }

      // Static scan over lib/presentation/ ensuring no 1-arg tr.s('key') calls exist for keys requiring placeholders.
      final dir = Directory('lib/presentation');
      final oneArgCallRe = RegExp(r"tr\.s\(\s*'([a-zA-Z0-9_]+)'\s*\)");
      final violations = <String>[];
      for (final entity in dir.listSync(recursive: true).whereType<File>()) {
        if (!entity.path.endsWith('.dart')) continue;
        final src = entity.readAsStringSync();
        for (final m in oneArgCallRe.allMatches(src)) {
          final key = m.group(1)!;
          if (keyPlaceholders.containsKey(key)) {
            violations.add('${entity.path}: tr.s(\'$key\') missing ${keyPlaceholders[key]}');
          }
        }
      }
      expect(violations, isEmpty, reason: 'Found uninterpolated tr.s() calls:\n${violations.join('\n')}');
      expect(esCatalog.s('parkedSince', {'time': '09:00', 'elapsed': '5m'}), isNotEmpty);
    });

    test('[P0-PARKING] AndroidManifest, ICS export, and native 2-slot + BT disconnect wiring invariants', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android.permission.BLUETOOTH_CONNECT'));
      expect(manifest, contains('ParkingBluetoothDisconnectReceiver'));
      expect(manifest, contains('ACL_DISCONNECTED'));

      final homeSrc = File('lib/presentation/parking_home_screen.dart').readAsStringSync();
      expect(homeSrc, contains("mimeType: 'text/calendar'"));
      expect(homeSrc, contains('outcome.eventAtMs'));

      final schedulerSrc = File(
        'android/app/src/main/kotlin/ar/com/hqsolutions/estacionar/ParkingAlarmScheduler.kt',
      ).readAsStringSync();
      expect(schedulerSrc, contains('REQ_CODE_ALARM_SECONDARY'));
      expect(schedulerSrc, contains('ACTION_PARKING_ALARM_SECONDARY'));
      expect(schedulerSrc, contains('TimeZone.getTimeZone("GMT-03:00")'));
    });
  });
}
