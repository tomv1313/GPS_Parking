import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/domain/models/parking_models.dart';

List<String> _extractPlaceholders(String value) {
  final matches = RegExp(r'\{[a-zA-Z0-9_]+\}').allMatches(value);
  return matches.map((m) => m.group(0)!).toSet().toList()..sort();
}

void main() {
  group('ParkingStrings ES / EN / PT parity', () {
    test('all three languages share exact keys, non-empty values, and matching placeholders', () {
      final esMap = ParkingStrings.catalog[AppLang.es]!;
      final esKeys = esMap.keys.toList()..sort();
      expect(esKeys.length, greaterThanOrEqualTo(250));

      for (final lang in AppLang.values) {
        final langMap = ParkingStrings.catalog[lang]!;
        final langKeys = langMap.keys.toList()..sort();
        expect(langKeys, equals(esKeys), reason: 'Key mismatch in ${lang.code}');

        for (final key in esKeys) {
          final val = langMap[key]!;
          expect(val.trim().isNotEmpty, isTrue, reason: 'Empty ${lang.code}.$key');
          expect(
            _extractPlaceholders(val),
            equals(_extractPlaceholders(esMap[key]!)),
            reason: 'Placeholder mismatch for ${lang.code}.$key',
          );
        }
      }
    });

    test('resolveAppLang handles explicit and system locales cleanly', () {
      expect(resolveAppLang(AppLanguagePreference.es, 'en_US'), AppLang.es);
      expect(resolveAppLang(AppLanguagePreference.en, 'es_AR'), AppLang.en);
      expect(resolveAppLang(AppLanguagePreference.pt, 'es_AR'), AppLang.pt);
      expect(resolveAppLang(AppLanguagePreference.system, 'pt_BR'), AppLang.pt);
      expect(resolveAppLang(AppLanguagePreference.system, 'en_GB'), AppLang.en);
      expect(resolveAppLang(AppLanguagePreference.system, 'es_AR'), AppLang.es);
      expect(resolveAppLang(AppLanguagePreference.system, 'de_DE'), AppLang.es);
    });

    test('formatCoordinates formats Decimal and DMS accurately', () {
      expect(
        formatCoordinates(-34.60372, -58.38159, format: CoordinateFormat.decimal),
        '-34.60372, -58.38159',
      );
      expect(
        formatCoordinates(-34.60372, -58.38159, format: CoordinateFormat.dms),
        '34°36\'13.4"S 58°22\'53.7"W',
      );
    });

    test('all chips, rules, report enums, and CABA useful contacts localize in ES/EN/PT', () {
      for (final lang in AppLang.values) {
        final s = ParkingStrings(lang);
        for (final chip in LayerChipKey.values) {
          expect(localizeLayerChipLabel(chip, lang).trim(), isNotEmpty);
        }
        for (final rule in RuleCode.values) {
          expect(localizeRuleLabel(rule, lang).trim(), isNotEmpty);
        }
        for (final cat in SignReportCategory.values) {
          expect(localizeReportCategory(cat, lang).trim(), isNotEmpty);
        }
        for (final sched in SignReportSchedule.values) {
          expect(localizeReportSchedule(sched, lang).trim(), isNotEmpty);
        }
        for (final c in cabaUsefulContacts) {
          expect(s.t(c.titleKey).trim(), isNotEmpty);
          expect(s.t(c.subtitleKey).trim(), isNotEmpty);
        }
      }
      expect(
        localizeParkingText('Permitido estacionar 24 h', AppLang.en),
        contains('Parking allowed'),
      );
      expect(
        localizeParkingText('Permitido estacionar 24 h', AppLang.pt),
        contains('Estacionamento permitido'),
      );
    });

    test('no binary language ternaries (lang == AppLang.en ?) in lib/', () {
      final libDir = Directory('lib');
      final dartFiles = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      final forbidden = RegExp(r'\blang\s*==\s*AppLang\.en\s*\?');
      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        expect(
          forbidden.hasMatch(content),
          isFalse,
          reason: 'Forbidden binary language ternary in ${file.path}',
        );
      }
    });
  });
}
