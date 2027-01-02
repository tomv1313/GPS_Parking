import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/domain/parking_rules.dart';

void main() {
  group('ST-06 GPS_Parking Mobile kit migration & rules regressions', () {
    test('[PARK-01] evalFeriaWindow detects sub-10-min fair overlaps with Web parity', () {
      // 2026-07-04 is Saturday (dow = 6). Fair runs 08:00..14:00 ART.
      final startMs = artDateTimeToEpochMs('2026-07-04', '07:58');
      final res = evalFeriaWindow(6, 8 * 60, 14 * 60, startMs, 5 / 60);
      expect(res.nowActive, isFalse);
      expect(res.crossesIntoActive, isTrue);
      expect(res.firstOnMs, artDateTimeToEpochMs('2026-07-04', '08:00'));

      final insideMs = artDateTimeToEpochMs('2026-07-04', '13:55');
      final resInside = evalFeriaWindow(6, 8 * 60, 14 * 60, insideMs, 15 / 60);
      expect(resInside.nowActive, isTrue);
      expect(resInside.firstOffMs, artDateTimeToEpochMs('2026-07-04', '14:00'));
    });

    test('[PARK-02] artDateTimeToEpochMs rejects malformed and rollover dates', () {
      expect(artDateTimeToEpochMs('invalid', 'bad'), 0);
      expect(artDateTimeToEpochMs('2026-02-31', '10:00'), 0);
      expect(artDateTimeToEpochMs('2026-07-04', '25:00'), 0);
      expect(artDateTimeToEpochMs('2026-07-04', '08:00'), greaterThan(0));
    });

    test('formatCoordinates delegates to baquia_core without 60.0" carry-over bug', () {
      final dms = formatCoordinates(
        -34.999999,
        -58.999999,
        format: CoordinateFormat.dms,
      );
      expect(dms, isNot(contains('60.0"')));
      expect(dms, contains('35°0\'0.0"S'));
    });

    test('ParkingStrings integrates BaquiaSharedStrings across ES/EN/PT', () {
      expect(ParkingStrings(AppLang.es).shared.settingsTitle, 'Ajustes');
      expect(ParkingStrings(AppLang.en).shared.settingsTitle, 'Settings');
      expect(ParkingStrings(AppLang.pt).shared.settingsTitle, 'Configurações');
    });
  });
}
