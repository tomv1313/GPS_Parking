import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GPS_Parking P2 Audit Remediation', () {
    test('parking_settings_sheet.dart uses BaquiaIcons SSOT with zero raw Icons.* references', () {
      final src = File('lib/presentation/widgets/parking_settings_sheet.dart')
          .readAsStringSync();
      final rawIcons = RegExp(r'\bIcons\.[A-Za-z0-9_]+').allMatches(src).toList();
      expect(
        rawIcons,
        isEmpty,
        reason:
            'Found raw Icons.* in parking_settings_sheet.dart: ${rawIcons.map((m) => m.group(0)).toSet()}',
      );
      expect(src, contains('BaquiaIcons.'));
      expect(src, contains('moveUpLabel:'));
      expect(src, contains('moveDownLabel:'));
    });

    test('pubspec.yaml pins all 7 baquia-kit packages to immutable v1.4.2 tag', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final matches = RegExp(r'ref:\s*v1\.4\.2').allMatches(pubspec).length;
      expect(matches, 7);
    });

    test('parking_home_screen.dart and selection_summary_card.dart avoid hardcoded Spanish snackbars and binary ternaries', () {
      final home = File('lib/presentation/parking_home_screen.dart').readAsStringSync();
      expect(home, isNot(contains("_showSnack('Sesión cerrada.")));
      expect(home, isNot(contains("_showSnack('Desactivá el Modo sin conexión")));
      expect(home, isNot(contains("_showSnack('No podés votar tu propio reporte.")));
      expect(home, isNot(contains("lang == AppLang.en ?")));

      final card = File('lib/presentation/widgets/selection_summary_card.dart').readAsStringSync();
      expect(card, isNot(contains(r"'$label copiada: $clean'")));
      expect(card, contains("tr.s('copiedToast'"));
    });
  });
}
