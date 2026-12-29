import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/street_links.dart';
import 'package:gps_parking/data/offline_data_loader.dart';
import 'package:gps_parking/domain/parking_rules.dart';

void main() {
  final holidays = buildHolidayMap(const [
    HolidayItem(fecha: '2026-12-25', nombre: 'Navidad', tipo: 'inamovible'),
    HolidayItem(
      fecha: '2026-07-09',
      nombre: 'Día de la Independencia',
      tipo: 'inamovible',
    ),
  ]);

  group('Blinkay pricing (calcBlinkayCost)', () {
    test('Blinkay Progresiva matches official GCBA 1h-6h schedule', () {
      expect(calcBlinkayCost(60).progresiva, 1000);
      expect(calcBlinkayCost(120).progresiva, 2300);
      expect(calcBlinkayCost(180).progresiva, 3990);
      expect(calcBlinkayCost(240).progresiva, 6187);
      expect(calcBlinkayCost(300).progresiva, 8384);
      expect(calcBlinkayCost(360).progresiva, 10581);

      expect(
        calcBlinkayCost(240).progresivaSteps,
        '+\$1.000 · +\$1.300 · +\$1.690 · +\$2.197',
      );
      expect(
        calcBlinkayCost(300).progresivaSteps,
        '+\$1.000 · +\$1.300 · +\$1.690 · +\$2.197 · …',
      );
    });

    test(
      'Blinkay partial crossing (19:30 -> 20:00 = 30 min) bills \$500 and enforces 15-min minimum',
      () {
        final half = calcBlinkayCost(30);
        expect(half.billMins, 30);
        expect(half.simple, 500);
        expect(half.progresiva, 500);

        final min5 = calcBlinkayCost(5);
        expect(min5.billMins, 15);
        expect(min5.simple, 250);
        expect(min5.progresiva, 250);

        expect(calcBlinkayCost(0).simple, 0);
        expect(calcBlinkayCost(0).progresiva, 0);
        expect(calcBlinkayCost(0).progresivaSteps, 'Sin cobro (\$0)');
      },
    );
  });

  group('ART timezone conversion & formatting', () {
    test('ART timezone conversion is deterministic regardless of host TZ', () {
      final ms =
          artDateTimeToEpochMs('2026-12-28', '19:30'); // Mon 2026-12-28 19:30 ART
      final p = toArtParts(ms);
      expect(p.isoDate, '2026-12-28');
      expect(p.dow, 1);
      expect(p.hour, 19);
      expect(p.minute, 30);
      expect(fmtArtHM(ms), '19:30');
      expect(fmtArtDayTag(ms), 'Lun 28/12');
    });

    test(
      'fmtArtShort includes explicit weekday and day number to avoid midnight ambiguity',
      () {
        final sun0356 =
            artDateTimeToEpochMs('2026-12-27', '03:56'); // Sun 27 Dec 03:56 ART
        final mon0700 =
            artDateTimeToEpochMs('2026-12-28', '07:00'); // Mon 28 Dec 07:00 ART
        final tue0700 =
            artDateTimeToEpochMs('2026-12-29', '07:00'); // Tue 29 Dec 07:00 ART

        expect(fmtArtShort(sun0356, referenceMs: sun0356), 'Hoy Dom 27 03:56');
        expect(
          fmtArtShort(mon0700, referenceMs: sun0356),
          'Mañana Lun 28 07:00',
        );
        expect(fmtArtShort(tue0700, referenceMs: sun0356), 'Mar 29/12 07:00');

        final ev = evaluateVeredaWindow(
          RuleCode.exceptionProhibited7to21,
          sun0356,
          3,
          holidays,
        );
        expect(ev.headline, contains('Mañana Lun 28 07:00'));
        expect(ev.detail, contains('Mañana Lun 28 07:00'));
      },
    );

    test('fmtDuration formats minutes and hours cleanly', () {
      expect(fmtDuration(0), '0 min');
      expect(fmtDuration(45), '45 min');
      expect(fmtDuration(60), '1 h');
      expect(fmtDuration(150), '2 h 30 min');
    });
  });

  group('Regime windows & vereda evaluation', () {
    test(
      'Overnight stay on weekday avenue crosses into 07:00 prohibition with warning',
      () {
        final start =
            artDateTimeToEpochMs('2026-12-28', '22:00'); // Mon 22:00 ART
        final ev = evaluateVeredaWindow(
          RuleCode.avenueProhibited7to21,
          start,
          11,
          holidays,
        ); // until Tue 09:00
        expect(ev.regimeKind, RegimeKind.aveCross);
        expect(ev.crossesChange, isTrue);
        expect(ev.dashed, isTrue);
        expect(ev.nextChangeMs, isNotNull);
        expect(toArtParts(ev.nextChangeMs!).isoDate, '2026-12-29');
        expect(toArtParts(ev.nextChangeMs!).hour, 7);
      },
    );

    test(
      'Friday night -> Saturday morning on avenue is free (no 7-21 prohibition), but Blinkay starts Sat 08:00',
      () {
        final friNight = artDateTimeToEpochMs(
          '2026-12-18',
          '22:00',
        ); // Fri 22:00 (not holiday)
        final ave = evalRegimeWindow(RegimeType.ave, friNight, 12, holidays);
        expect(ave.nowActive, isFalse);
        expect(ave.crossesIntoActive, isFalse);
        expect(ave.nextOnMs, isNotNull);
        expect(toArtParts(ave.nextOnMs!).dow, 1); // Monday 07:00

        final med = evalRegimeWindow(RegimeType.med, friNight, 12, holidays);
        expect(med.nowActive, isFalse);
        expect(med.crossesIntoActive, isTrue);
        expect(med.activeMins, 120); // Sat 08:00-10:00
        expect(med.firstOnMs, isNotNull);
        expect(toArtParts(med.firstOnMs!).dow, 6);
        expect(toArtParts(med.firstOnMs!).hour, 8);
      },
    );

    test(
      'National holidays (e.g. Dec 25 / Jul 9) exempt avenues, Blinkay, Centro REBAC, schools, banks, and embassies',
      () {
        final xmasNoon =
            artDateTimeToEpochMs('2026-12-25', '12:00'); // Fri holiday
        expect(getDayKindAt(xmasNoon, holidays), DayKind.holiday);

        for (final reg in const [
          RegimeType.ave,
          RegimeType.med,
          RegimeType.centro,
          RegimeType.school,
          RegimeType.banco,
          RegimeType.embajada,
        ]) {
          final w = evalRegimeWindow(reg, xmasNoon, 4, holidays);
          expect(w.nowActive, isFalse, reason: '${reg.name} must be exempt');
          expect(w.activeMins, 0, reason: '${reg.name} activeMins must be 0');
        }
      },
    );

    test(
      'Ley 5.786 Centro REBAC (11-16h), Escuelas (7-19h), Bancos (10-15h), Embajadas (9-17h) evaluate weekday windows accurately',
      () {
        final mon1000 = artDateTimeToEpochMs('2026-12-28', '10:00');
        final centro =
            evalRegimeWindow(RegimeType.centro, mon1000, 3, holidays);
        expect(centro.nowActive, isFalse);
        expect(centro.crossesIntoActive, isTrue);
        expect(toArtParts(centro.firstOnMs!).hour, 11);

        final school =
            evalRegimeWindow(RegimeType.school, mon1000, 2, holidays);
        expect(school.nowActive, isTrue);

        final banco = evalRegimeWindow(RegimeType.banco, mon1000, 2, holidays);
        expect(banco.nowActive, isTrue);

        final mon1530 = artDateTimeToEpochMs('2026-12-28', '15:30');
        expect(
          evalRegimeWindow(RegimeType.banco, mon1530, 2, holidays).nowActive,
          isFalse,
        );
        expect(
          evalRegimeWindow(RegimeType.embajada, mon1530, 2, holidays).nowActive,
          isTrue,
        );
      },
    );

    test(
      'FIAB street fair evaluator warns when parking overnight before fair morning',
      () {
        // Monday 22:00 for 11h (until Tuesday 09:00), Tuesday fair 08:00-14:00 (dow=2)
        final mon2200 = artDateTimeToEpochMs('2026-12-28', '22:00');
        final tueFair = evalFeriaWindow(2, 8 * 60, 14 * 60, mon2200, 11);
        expect(tueFair.nowActive, isFalse);
        expect(tueFair.crossesIntoActive, isTrue);
        expect(tueFair.firstOnMs, isNotNull);
        expect(toArtParts(tueFair.firstOnMs!).dow, 2);
        expect(toArtParts(tueFair.firstOnMs!).hour, 8);

        final dowStates = computeFeriaDowStates(mon2200, 11);
        expect(dowStates.activeNowDows, isEmpty);
        expect(dowStates.crossingDows, [2]);
      },
    );

    test(
      'evaluateVeredaWindow distinguishes convivencia (solo dársenas), peatonal, and metered convivencia bays',
      () {
        final monNoon = artDateTimeToEpochMs('2026-12-28', '12:00');

        final conv1 = evaluateVeredaWindow(
          RuleCode.prohibited24h,
          monNoon,
          2,
          holidays,
          referenceMs: monNoon,
          conv: 1,
        );
        expect(conv1.severity, EvaluationSeverity.danger);
        expect(conv1.headline, matches(RegExp('CALLE DE CONVIVENCIA', caseSensitive: false)));
        expect(conv1.detail, matches(RegExp('dársenas', caseSensitive: false)));

        final conv2 = evaluateVeredaWindow(
          RuleCode.prohibited24h,
          monNoon,
          2,
          holidays,
          referenceMs: monNoon,
          conv: 2,
        );
        expect(conv2.severity, EvaluationSeverity.danger);
        expect(conv2.headline, matches(RegExp('PEATONAL', caseSensitive: false)));
        expect(conv2.detail, matches(RegExp('circular y estacionar', caseSensitive: false)));

        final conv3Prohib = evaluateVeredaWindow(
          RuleCode.prohibited24h,
          monNoon,
          2,
          holidays,
          referenceMs: monNoon,
          conv: 3,
        );
        expect(conv3Prohib.severity, EvaluationSeverity.danger);
        expect(conv3Prohib.headline, matches(RegExp('SOLO DÁRSENAS', caseSensitive: false)));

        final conv3Med = evaluateVeredaWindow(
          RuleCode.meteredSimple,
          monNoon,
          2,
          holidays,
          referenceMs: monNoon,
          conv: 3,
        );
        expect(conv3Med.severity, EvaluationSeverity.paid);
        expect(
          conv3Med.detail,
          matches(RegExp(r'dársenas/sector demarcado', caseSensitive: false)),
        );
        expect(conv3Med.estCost, 2000);
        expect(conv3Med.paidMins, 120);
      },
    );

    test('evaluateVeredaWindow handles permitted 24h, progressive metered, and metered crossing', () {
      final monNoon = artDateTimeToEpochMs('2026-12-28', '12:00');
      final free = evaluateVeredaWindow(
        RuleCode.permitted24h,
        monNoon,
        2,
        holidays,
      );
      expect(free.severity, EvaluationSeverity.ok);
      expect(free.regimeKind, RegimeKind.free24);

      final angle = evaluateVeredaWindow(
        RuleCode.permitted24hAngle,
        monNoon,
        2,
        holidays,
      );
      expect(angle.color, '#14b8a6');
      expect(angle.headline, contains('45°/90°/paralelo'));

      final prog = evaluateVeredaWindow(
        RuleCode.meteredProgressive,
        monNoon,
        2,
        holidays,
      );
      expect(prog.severity, EvaluationSeverity.paid);
      expect(prog.regimeKind, RegimeKind.medNow);
      expect(prog.estCost, 2300);
      expect(prog.detail, contains('\$2.300'));

      final mon0700 = artDateTimeToEpochMs('2026-12-28', '07:00');
      final cross = evaluateVeredaWindow(
        RuleCode.meteredSimple,
        mon0700,
        3,
        holidays,
      );
      expect(cross.severity, EvaluationSeverity.warn);
      expect(cross.regimeKind, RegimeKind.medCross);
      expect(cross.crossesChange, isTrue);
      expect(cross.paidMins, 120);
      expect(cross.estCost, 2000);
    });
  });

  group('Blinkay normalization & street links', () {
    test(
      'normalizeStreetForBlinkay formats GCBA names, Spanish accents, and preserves parity',
      () {
        expect(normalizeStreetForBlinkay('AGUERO', '1602 - 1700'), 'Agüero 1652');
        expect(
          normalizeStreetForBlinkay('JUSTO, JUAN B. AV.', '1301 - 1399'),
          'Av. Juan B. Justo 1351',
        );
        expect(
          normalizeStreetForBlinkay('ENTRE RIOS AV.', '202 - 298'),
          'Av. Entre Ríos 250',
        );
        expect(normalizeStreetForBlinkay('BOLIVAR', '401 - 499'), 'Bolívar 451');
        expect(
          normalizeStreetForBlinkay('RODRIGUEZ PENA', '1002 - 1098'),
          'Rodríguez Peña 1050',
        );
        expect(normalizeStreetForBlinkay('SAENZ PENA, LUIS', '550'), 'Luis Sáenz Peña 550');
      },
    );

    test(
      'buildStreetInspectLinks generates valid exact-coordinate links for Street View, Mapillary, KartaView, Satellite, and Mapa BA',
      () {
        final links = buildStreetInspectLinks(-34.601155, -58.435742);
        expect(links.length, 5);
        final byId = {for (final l in links) l.id: l.href};
        expect(
          byId[StreetInspectLinkId.streetview],
          'https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=-34.601155,-58.435742',
        );
        expect(
          byId[StreetInspectLinkId.mapillary],
          'https://www.mapillary.com/app/?lat=-34.601155&lng=-58.435742&z=19&focus=photo',
        );
        expect(
          byId[StreetInspectLinkId.kartaview],
          'https://kartaview.org/map/@-34.601155,-58.435742,18z',
        );
        expect(
          byId[StreetInspectLinkId.satellite],
          'https://www.google.com/maps/@-34.601155,-58.435742,19z/data=!3m1!1e3',
        );
        expect(
          byId[StreetInspectLinkId.mapaba],
          'https://mapa.buenosaires.gob.ar/mapas/?lat=-34.601155&lng=-58.435742&zl=18&modo=transporte',
        );

        final blinkay = buildBlinkayLinks(normalizedAddress: 'Agüero 1652');
        expect(blinkay.androidPackage, 'com.integrapark.iparkmerel');
        expect(blinkay.webUrl, 'https://webapp.blinkay.app/');
        expect(blinkay.normalizedAddress, 'Agüero 1652');

        expect(
          buildGoogleMapsDirectionsUrl(-34.601155, -58.435742),
          'https://www.google.com/maps/dir/?api=1&destination=-34.601155,-58.435742&travelmode=walking',
        );
      },
    );
  });

  group('Bundled offline assets', () {
    test('feriados_ar.json, barrios_index.json, and caba_estacionamiento.pmtiles are bundled and valid', () {
      final feriadosFile = File('assets/data/feriados_ar.json');
      final barriosFile = File('assets/data/barrios_index.json');
      final pmtilesFile = File('assets/data/caba_estacionamiento.pmtiles');

      expect(feriadosFile.existsSync(), isTrue);
      expect(barriosFile.existsSync(), isTrue);
      expect(pmtilesFile.existsSync(), isTrue);
      expect(pmtilesFile.lengthSync(), greaterThan(1000000));

      final holidayList = parseHolidaysJson(feriadosFile.readAsStringSync());
      expect(holidayList, isNotEmpty);
      final holidayMap = buildHolidayMap(holidayList);
      expect(holidayMap['2026-12-25'], 'Navidad');

      final barrios = parseBarriosIndexJson(barriosFile.readAsStringSync());
      expect(barrios.length, greaterThanOrEqualTo(48));
      expect(barrios.any((b) => b.name == 'Recoleta' && b.medido > 0), isTrue);
    });
  });
}
