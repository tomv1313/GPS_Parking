import 'dart:math' as math;

import 'package:baquia_core/baquia_core.dart' show BaquiaArgentinaHolidays;

import 'models/parking_models.dart';

export 'models/parking_models.dart';

const String baTimeZone = 'America/Argentina/Buenos_Aires';

/// Argentina has been fixed at UTC-3 year-round (no DST) since 2009.
const int artOffsetMs = -3 * 60 * 60 * 1000;

enum RegimeType {
  ave,
  med,
  caj,
  centro,
  school,
  banco,
  embajada,
}

enum DayKind {
  weekday,
  saturday,
  holiday,
}

enum EvaluationSeverity {
  ok,
  temp,
  warn,
  danger,
  paid,
}

enum RegimeKind {
  free24,
  perm,
  aveNow,
  aveCross,
  aveTemp,
  medNow,
  medCross,
  medTemp,
}

class ArtParts {
  const ArtParts({
    required this.year,
    required this.month,
    required this.day,
    required this.dow,
    required this.hour,
    required this.minute,
    required this.minuteOfDay,
    required this.isoDate,
  });

  final int year;

  /// 1..12
  final int month;

  /// 1..31
  final int day;

  /// 0=Sun..6=Sat (matches JS Date.getUTCDay() and FIAB PMTiles `dow`).
  final int dow;
  final int hour;
  final int minute;
  final int minuteOfDay;

  /// `YYYY-MM-DD`
  final String isoDate;

  @override
  bool operator ==(Object other) =>
      other is ArtParts &&
      other.year == year &&
      other.month == month &&
      other.day == day &&
      other.dow == dow &&
      other.hour == hour &&
      other.minute == minute &&
      other.minuteOfDay == minuteOfDay &&
      other.isoDate == isoDate;

  @override
  int get hashCode => Object.hash(
        year,
        month,
        day,
        dow,
        hour,
        minute,
        minuteOfDay,
        isoDate,
      );
}

/// Shift epoch by UTC-3 and read UTC fields deterministically regardless of device TZ.
ArtParts toArtParts(int epochMs) {
  final shifted =
      DateTime.fromMillisecondsSinceEpoch(epochMs + artOffsetMs, isUtc: true);
  final year = shifted.year;
  final month = shifted.month;
  final day = shifted.day;
  final dow = shifted.weekday % 7; // Sunday (7) -> 0, Monday (1) -> 1, ..., Sat (6) -> 6
  final hour = shifted.hour;
  final minute = shifted.minute;
  final isoDate =
      '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
  return ArtParts(
    year: year,
    month: month,
    day: day,
    dow: dow,
    hour: hour,
    minute: minute,
    minuteOfDay: hour * 60 + minute,
    isoDate: isoDate,
  );
}

/// Convert an ART `YYYY-MM-DD` + `HH:MM` wall-clock time into UTC epoch milliseconds.
int artDateTimeToEpochMs(String isoDate, String timeHHMM) {
  final dateMatch =
      RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(isoDate.trim());
  final timeMatch = RegExp(r'^(\d{1,2}):(\d{1,2})$').firstMatch(timeHHMM.trim());
  if (dateMatch == null || timeMatch == null) return 0;
  final y = int.tryParse(dateMatch.group(1)!) ?? 0;
  final m = int.tryParse(dateMatch.group(2)!) ?? 0;
  final d = int.tryParse(dateMatch.group(3)!) ?? 0;
  final hh = int.tryParse(timeMatch.group(1)!) ?? -1;
  final mm = int.tryParse(timeMatch.group(2)!) ?? -1;
  if (m < 1 || m > 12 || d < 1 || d > 31 || hh < 0 || hh > 23 || mm < 0 || mm > 59) {
    return 0;
  }
  final check = DateTime.utc(y, m, d, 12);
  if (check.year != y || check.month != m || check.day != d) {
    return 0;
  }
  // UTC time = ART time + 3 hours
  return DateTime.utc(y, m, d, hh + 3, mm).millisecondsSinceEpoch;
}

const Map<String, List<String>> _dowShortByLang = {
  'es': ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'],
  'en': ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
  'pt': ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'],
};

List<String> _dowsForLang(String lang) => switch (lang) {
      'en' => _dowShortByLang['en']!,
      'pt' => _dowShortByLang['pt']!,
      _ => _dowShortByLang['es']!,
    };

String fmtArtDayTag(int epochMs, {String lang = 'es'}) {
  final p = toArtParts(epochMs);
  final dows = _dowsForLang(lang);
  return '${dows[p.dow]} ${p.day}/${p.month.toString().padLeft(2, '0')}';
}

String fmtArtShort(int epochMs, {int? referenceMs, String lang = 'es'}) {
  final p = toArtParts(epochMs);
  final dows = _dowsForLang(lang);
  final hm =
      '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
  final dayTag = '${dows[p.dow]} ${p.day}';
  if (referenceMs != null) {
    final ref = toArtParts(referenceMs);
    if (p.isoDate == ref.isoDate) {
      final today = switch (lang) {
        'en' => 'Today',
        'pt' => 'Hoje',
        _ => 'Hoy',
      };
      return '$today $dayTag $hm';
    }
    final tomorrow = toArtParts(referenceMs + 86400000);
    if (p.isoDate == tomorrow.isoDate) {
      final tmr = switch (lang) {
        'en' => 'Tomorrow',
        'pt' => 'Amanhã',
        _ => 'Mañana',
      };
      return '$tmr $dayTag $hm';
    }
  }
  return '$dayTag/${p.month.toString().padLeft(2, '0')} $hm';
}

String fmtArtHM(int epochMs) {
  final p = toArtParts(epochMs);
  return '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
}

String fmtDuration(num mins) {
  final rounded = math.max(0, mins.round());
  final h = rounded ~/ 60;
  final m = rounded % 60;
  if (h == 0) return '$m min';
  if (m == 0) return '$h h';
  return '$h h $m min';
}

/// Format an integer using Argentine dot thousands separator (e.g. 1000 -> "1.000")
/// deterministically regardless of host locale.
String formatArsInt(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromRight = digits.length - i;
    if (i > 0 && posFromRight % 3 == 0) {
      buf.write('.');
    }
    buf.write(digits[i]);
  }
  return negative ? '-$buf' : buf.toString();
}

String _fmtStayHours(num stayHours) {
  if (stayHours is int) return stayHours.toString();
  final d = stayHours.toDouble();
  if (d == d.truncateToDouble()) return d.toInt().toString();
  return d.toString();
}

Map<String, String> buildHolidayMap(Iterable<HolidayItem> items) {
  final map = <String, String>{};
  for (final h in items) {
    if (h.fecha.isNotEmpty) {
      map[h.fecha] = h.nombre.isNotEmpty ? h.nombre : 'Feriado Nacional';
    }
  }
  return map;
}

String? resolveHolidayName(String isoDate, Map<String, String> holidays) {
  final fromMap = holidays[isoDate];
  if (fromMap != null && fromMap.isNotEmpty) return fromMap;
  if (isoDate.length >= 4) {
    final year = int.tryParse(isoDate.substring(0, 4));
    if (year != null && year >= 2028) {
      return BaquiaArgentinaHolidays.holidayNameForIsoDate(isoDate);
    }
  }
  return null;
}

DayKind _getDayKindFromParts(ArtParts p, Map<String, String> holidays) {
  if (p.dow == 0 || resolveHolidayName(p.isoDate, holidays) != null) {
    return DayKind.holiday;
  }
  if (p.dow == 6) return DayKind.saturday;
  return DayKind.weekday;
}

DayKind getDayKindAt(int epochMs, Map<String, String> holidays) {
  return _getDayKindFromParts(toArtParts(epochMs), holidays);
}

bool isRegimeActiveAt(
  RegimeType regime,
  int epochMs,
  Map<String, String> holidays,
) {
  final p = toArtParts(epochMs);
  final kind = _getDayKindFromParts(p, holidays);
  switch (regime) {
    case RegimeType.ave:
      return kind == DayKind.weekday &&
          p.minuteOfDay >= 7 * 60 &&
          p.minuteOfDay < 21 * 60;
    case RegimeType.centro:
      // Ley 5.786 Área Ambiental Buenos Aires Centro: días hábiles 11:00–16:00
      return kind == DayKind.weekday &&
          p.minuteOfDay >= 11 * 60 &&
          p.minuteOfDay < 16 * 60;
    case RegimeType.school:
      // Art. 7.1.9 inc. l.2 + Sube y Baja: horario escolar hábil típico 07:00–19:00
      return kind == DayKind.weekday &&
          p.minuteOfDay >= 7 * 60 &&
          p.minuteOfDay < 19 * 60;
    case RegimeType.banco:
      // Art. 7.1.9 inc. l.5: horario bancario CABA días hábiles 10:00–15:00
      return kind == DayKind.weekday &&
          p.minuteOfDay >= 10 * 60 &&
          p.minuteOfDay < 15 * 60;
    case RegimeType.embajada:
      // Cap. 7.2 Art. 7.2.2 b / 7.2.3: horario habitual de atención 09:00–17:00
      return kind == DayKind.weekday &&
          p.minuteOfDay >= 9 * 60 &&
          p.minuteOfDay < 17 * 60;
    case RegimeType.med:
    case RegimeType.caj:
      // med (Blinkay) and caj (Cajones Azules): Lun-Vie hábiles 8-20, Sábados 8-13, Dom/Feriados gratis/libre
      if (kind == DayKind.weekday) {
        return p.minuteOfDay >= 8 * 60 && p.minuteOfDay < 20 * 60;
      }
      if (kind == DayKind.saturday) {
        return p.minuteOfDay >= 8 * 60 && p.minuteOfDay < 13 * 60;
      }
      return false;
  }
}

class FeriaWindowResult {
  const FeriaWindowResult({
    required this.nowActive,
    required this.crossesIntoActive,
    required this.firstOnMs,
    required this.firstOffMs,
  });

  final bool nowActive;
  final bool crossesIntoActive;
  final int? firstOnMs;
  final int? firstOffMs;
}

/// Evaluate whether a weekly FIAB street fair (single weekday dow 0..6,
/// h0Min..h1Min minutes) is active now or starts during the planned stay.
FeriaWindowResult evalFeriaWindow(
  int dow,
  int h0Min,
  int h1Min,
  int startMs,
  num stayHours,
) {
  if (dow < 0 || dow > 6 || h1Min <= h0Min) {
    return const FeriaWindowResult(
      nowActive: false,
      crossesIntoActive: false,
      firstOnMs: null,
      firstOffMs: null,
    );
  }
  final endMs = startMs + math.max(0, (stayHours * 60).round()) * 60000;
  final startParts = toArtParts(startMs);
  final nowActive = startParts.dow == dow &&
      startParts.minuteOfDay >= h0Min &&
      startParts.minuteOfDay < h1Min;
  final startArtDayMidnightMs = DateTime.utc(
    startParts.year,
    startParts.month,
    startParts.day,
    3,
  ).millisecondsSinceEpoch;
  final maxDays =
      math.min(31, (math.max(0, endMs - startMs) / 86400000).ceil() + 2);
  int? firstOnMs;
  int? firstOffMs;

  for (var dayOffset = 0; dayOffset < maxDays; dayOffset++) {
    final dayMidnightMs = startArtDayMidnightMs + dayOffset * 86400000;
    final dayDow = (startParts.dow + dayOffset) % 7;
    if (dayDow != dow) continue;
    final winStartMs = dayMidnightMs + h0Min * 60000;
    final winEndMs = dayMidnightMs + h1Min * 60000;
    if (nowActive && dayOffset == 0) {
      if (winEndMs < endMs) {
        firstOffMs = winEndMs;
      }
    } else if (winStartMs > startMs && winStartMs < endMs) {
      firstOnMs ??= winStartMs;
      if (winEndMs < endMs && firstOffMs == null) {
        firstOffMs = winEndMs;
      }
      break;
    }
  }

  return FeriaWindowResult(
    nowActive: nowActive,
    crossesIntoActive: !nowActive && firstOnMs != null,
    firstOnMs: firstOnMs,
    firstOffMs: firstOffMs,
  );
}

class FeriaDowStates {
  const FeriaDowStates({
    required this.activeNowDows,
    required this.crossingDows,
  });

  final List<int> activeNowDows;
  final List<int> crossingDows;
}

/// Compute which FIAB weekdays (0..6) are currently active vs. starting during
/// the stay window (for MapLibre dynamic styling).
FeriaDowStates computeFeriaDowStates(int startMs, num stayHours) {
  final activeNowDows = <int>[];
  final crossingDows = <int>[];
  for (var d = 0; d <= 6; d++) {
    // Representative FIAB core hours (8:00–14:00 covers 87% of fairs; map uses
    // broad 08:00–20:00 indicator and exact inspector checks h0..h1).
    final w = evalFeriaWindow(d, 8 * 60, 14 * 60, startMs, stayHours);
    if (w.nowActive) {
      activeNowDows.add(d);
    } else if (w.crossesIntoActive) {
      crossingDows.add(d);
    }
  }
  return FeriaDowStates(
    activeNowDows: activeNowDows,
    crossingDows: crossingDows,
  );
}

const Map<String, List<String>> _feriaWeeklyDayLabelsByLang = {
  'es': [
    'Todos los domingos',
    'Todos los lunes',
    'Todos los martes',
    'Todos los miércoles',
    'Todos los jueves',
    'Todos los viernes',
    'Todos los sábados',
  ],
  'en': [
    'Every Sunday',
    'Every Monday',
    'Every Tuesday',
    'Every Wednesday',
    'Every Thursday',
    'Every Friday',
    'Every Saturday',
  ],
  'pt': [
    'Todos os domingos',
    'Todas as segundas',
    'Todas as terças',
    'Todas as quartas',
    'Todas as quintas',
    'Todas as sextas',
    'Todos os sábados',
  ],
};

List<String> _feriaDayLabelsForLang(String lang) => switch (lang) {
      'en' => _feriaWeeklyDayLabelsByLang['en']!,
      'pt' => _feriaWeeklyDayLabelsByLang['pt']!,
      _ => _feriaWeeklyDayLabelsByLang['es']!,
    };

String _fmtMinsHm(int mins) {
  final hh = (mins ~/ 60).toString().padLeft(2, '0');
  final mm = (mins % 60).toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Formats a FIAB street fair weekday. Only adds "Todos los `<día>`" /
/// "Every `<day>`" when the fair has a fixed constant weekly day (`dow` 0..6);
/// otherwise returns [fallbackDia] untouched.
String formatFeriaWeeklyDay(
  int? dow, [
  String? fallbackDia,
  String lang = 'es',
]) {
  if (dow != null && dow >= 0 && dow <= 6) {
    return _feriaDayLabelsForLang(lang)[dow];
  }
  return (fallbackDia ?? '').trim();
}

String formatFeriaWeeklySchedule({
  int? dow,
  int? h0,
  int? h1,
  String? dia,
  String? horario,
  String lang = 'es',
}) {
  if (dow != null && dow >= 0 && dow <= 6) {
    final dayLabel = _feriaDayLabelsForLang(lang)[dow];
    if (h0 != null && h1 != null && h0 >= 0 && h0 < h1 && h1 <= 24 * 60) {
      return '$dayLabel · ${_fmtMinsHm(h0)}–${_fmtMinsHm(h1)} h';
    }
    final match = RegExp(
      r'\d{1,2}:\d{2}\s*[–-]\s*\d{1,2}:\d{2}(?:\s*h)?',
      caseSensitive: false,
    ).firstMatch(horario ?? '');
    if (match != null) {
      return '$dayLabel · ${match.group(0)!.trim()}';
    }
    return dayLabel;
  }
  return (horario?.trim().isNotEmpty == true ? horario! : (dia ?? '')).trim();
}

/// Offline RFC 5545 (.ics) calendar reminder generator matching Web
/// `src/core/calendarIcs.ts` with full ES / EN / PT localization.
String buildParkingReminderIcs({
  required String street,
  required String altura,
  String? barrio,
  required int targetMs,
  required int leadMin,
  required bool isMetered,
  String? blinkayAddress,
  String eventKind = 'rule_change',
  String lang = 'es',
}) {
  String fmtUtc(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${d.year}${p2(d.month)}${p2(d.day)}T${p2(d.hour)}${p2(d.minute)}${p2(d.second)}Z';
  }

  String esc(String raw) => raw
      .replaceAll('\\', '\\\\')
      .replaceAll(RegExp(r'\r?\n'), r'\n')
      .replaceAll(',', r'\,')
      .replaceAll(';', r'\;');

  final safeLead = eventKind == 'custom_time' ? 0 : leadMin.clamp(5, 720);
  final targetArt = '${fmtArtDayTag(targetMs, lang: lang)} ${fmtArtHM(targetMs)}';
  final alarmMs = targetMs - safeLead * 60000;
  final alarmArt = '${fmtArtDayTag(alarmMs, lang: lang)} ${fmtArtHM(alarmMs)}';
  final place = '$street $altura'.trim();
  final location =
      (barrio != null && barrio.trim().isNotEmpty) ? '$place, $barrio, CABA' : '$place, CABA';

  final summary = switch (lang) {
    'en' => switch (eventKind) {
        'custom_time' => 'Parking alarm ($targetArt): $place',
        'stay_end' => 'Pick up car ($targetArt): $place',
        _ => isMetered
            ? 'Activate Blinkay ($targetArt): $place'
            : 'Move car ($targetArt): $place',
      },
    'pt' => switch (eventKind) {
        'custom_time' => 'Alarme de estacionamento ($targetArt): $place',
        'stay_end' => 'Retirar carro ($targetArt): $place',
        _ => isMetered
            ? 'Ativar Blinkay ($targetArt): $place'
            : 'Mover carro ($targetArt): $place',
      },
    _ => switch (eventKind) {
        'custom_time' => 'Alarma estacionamiento ($targetArt): $place',
        'stay_end' => 'Retirar auto ($targetArt): $place',
        _ => isMetered
            ? 'Activar Blinkay ($targetArt): $place'
            : 'Mover auto ($targetArt): $place',
      },
  };

  final descLines = <String>[
    switch (lang) {
      'en' => isMetered
          ? 'Metered parking (Blinkay) starts on $targetArt ART at $location.'
          : 'Parking window ends on $targetArt ART at $location.',
      'pt' => isMetered
          ? 'O estacionamento rotativo (Blinkay) começa em $targetArt ART em $location.'
          : 'A janela de estacionamento termina em $targetArt ART em $location.',
      _ => isMetered
          ? 'Arranca el horario medido (Blinkay) el $targetArt ART en $location.'
          : 'Finaliza la ventana de estacionamiento el $targetArt ART en $location.',
    },
    if (safeLead > 0)
      switch (lang) {
        'en' => 'Reminder set: $safeLead min before ($alarmArt ART).',
        'pt' => 'Aviso configurado: $safeLead min antes ($alarmArt ART).',
        _ => 'Aviso configurado: $safeLead min antes ($alarmArt ART).',
      },
    if (isMetered && blinkayAddress != null && blinkayAddress.trim().isNotEmpty)
      'Blinkay: ${blinkayAddress.trim()} (https://webapp.blinkay.app/)',
    switch (lang) {
      'en' => 'Generated by Baquía Parking · CABA (official ART time).',
      'pt' => 'Gerado por Baquía Estacionar · CABA (horário oficial ART).',
      _ => 'Generado por Baquía Estacionar · CABA (hora oficial ART).',
    },
  ];

  final prodLang = lang.toUpperCase();
  final uid = 'baquia-$targetMs-$safeLead@baquia-estacionar.local';
  final stampUtc = fmtUtc(DateTime.now().millisecondsSinceEpoch);

  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Baquia Estacionar//CABA Parking//$prodLang',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    'UID:$uid',
    'DTSTAMP:$stampUtc',
    'DTSTART:${fmtUtc(targetMs)}',
    'DTEND:${fmtUtc(targetMs + 15 * 60000)}',
    'SUMMARY:${esc(summary)}',
    'LOCATION:${esc(location)}',
    'DESCRIPTION:${esc(descLines.join('\n'))}',
    'BEGIN:VALARM',
    'ACTION:DISPLAY',
    'TRIGGER:-PT${safeLead}M',
    'DESCRIPTION:${esc('$summary ($alarmArt ART)')}',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
    '',
  ].join('\r\n');
}

class RegimeWindowResult {
  const RegimeWindowResult({
    required this.nowActive,
    required this.activeMins,
    required this.crossesIntoActive,
    required this.firstOnMs,
    required this.firstOffMs,
    required this.nextOnMs,
    required this.startMs,
    required this.endMs,
  });

  final bool nowActive;
  final int activeMins;
  final bool crossesIntoActive;
  final int? firstOnMs;
  final int? firstOffMs;

  /// Either [firstOnMs] during stay, or next upcoming ON within +120h.
  final int? nextOnMs;
  final int startMs;
  final int endMs;
}

RegimeWindowResult evalRegimeWindow(
  RegimeType regime,
  int startMs,
  num stayHours,
  Map<String, String> holidays,
) {
  const stepMs = 5 * 60000;
  final endMs = startMs + (stayHours * 60).round() * 60000;
  final nowActive = isRegimeActiveAt(regime, startMs, holidays);
  var activeMins = 0.0;
  int? firstOnMs;
  int? firstOffMs;
  var prev = nowActive;

  // Align loop to exact 5-minute boundaries so 07:00 / 08:00 / 20:00 hits cleanly.
  var t = startMs;
  while (t < endMs) {
    final nextBoundary =
        math.min(endMs, (t / stepMs).floor() * stepMs + stepMs);
    final sliceMins = (nextBoundary - t) / 60000.0;
    final active = isRegimeActiveAt(regime, t, holidays);
    if (active) activeMins += sliceMins;
    if (!prev && active && firstOnMs == null) firstOnMs = t;
    if (prev && !active && firstOffMs == null) firstOffMs = t;
    prev = active;
    t = nextBoundary;
  }

  int? nextOnBeyond;
  if (!nowActive && firstOnMs == null) {
    // Scan up to 120 hours ahead (handles long weekends like Thu-Sun holidays!)
    const scanStep = 15 * 60000;
    final scanStart = (endMs / scanStep).ceil() * scanStep;
    final scanLimit = startMs + 120 * 3600000;
    for (var st = scanStart; st < scanLimit; st += scanStep) {
      if (isRegimeActiveAt(regime, st, holidays)) {
        nextOnBeyond = st;
        break;
      }
    }
  }

  return RegimeWindowResult(
    nowActive: nowActive,
    activeMins: activeMins.round(),
    crossesIntoActive: !nowActive && firstOnMs != null,
    firstOnMs: firstOnMs,
    firstOffMs: firstOffMs,
    nextOnMs: firstOnMs ?? nextOnBeyond,
    startMs: startMs,
    endMs: endMs,
  );
}

class BlinkayCost {
  const BlinkayCost({
    required this.billMins,
    required this.simple,
    required this.progresiva,
    required this.progresivaSteps,
  });

  final int billMins;
  final int simple;
  final int progresiva;
  final String progresivaSteps;
}

/// Exact CABA Blinkay rates (Base $1.000/h, Progresiva +30%/h up to 4th hour:
/// $1000 / $1300 / $1690 / $2197, 15-min minimum).
BlinkayCost calcBlinkayCost(num paidMins) {
  if (paidMins <= 0) {
    return const BlinkayCost(
      billMins: 0,
      simple: 0,
      progresiva: 0,
      progresivaSteps: 'Sin cobro (\$0)',
    );
  }
  final billMins = math.max(15, (paidMins / 5).ceil() * 5);
  final simple = ((billMins / 60) * 1000).round();
  const rates = [1000, 1300, 1690, 2197];
  var rem = billMins;
  var progresiva = 0;
  final parts = <String>[];
  for (var h = 0; rem > 0; h++) {
    final chunk = math.min(60, rem);
    final rate = rates[math.min(h, 3)];
    final cost = ((chunk / 60) * rate).round();
    progresiva += cost;
    if (parts.length < 4) {
      parts.add('+\$${formatArsInt(cost)}');
    }
    rem -= chunk;
  }
  if (billMins > 240) parts.add('…');
  return BlinkayCost(
    billMins: billMins,
    simple: simple,
    progresiva: progresiva,
    progresivaSteps: parts.join(' · '),
  );
}

class VeredaEvaluation {
  const VeredaEvaluation({
    required this.color,
    required this.dashed,
    required this.headline,
    required this.detail,
    required this.severity,
    required this.nextChangeMs,
    required this.crossesChange,
    required this.regimeKind,
    required this.paidMins,
    required this.estCost,
  });

  final String color;
  final bool dashed;
  final String headline;
  final String detail;
  final EvaluationSeverity severity;
  final int? nextChangeMs;
  final bool crossesChange;
  final RegimeKind regimeKind;
  final int paidMins;
  final int estCost;
}

VeredaEvaluation evaluateVeredaWindow(
  RuleCode rule,
  int startMs,
  num stayHours,
  Map<String, String> holidays, {
  int? referenceMs,
  int conv = 0,
}) {
  final refMs = referenceMs ?? startMs;
  final stayLabel = _fmtStayHours(stayHours);

  if (rule == RuleCode.prohibited24h) {
    if (conv == 1) {
      return const VeredaEvaluation(
        color: '#ef4444',
        dashed: false,
        headline: 'PROHIBIDO 24 h · CALLE DE CONVIVENCIA (solo dársenas)',
        detail:
            'Ley 2.148 Art. 7.1.9 inc. a: en calles de convivencia está prohibido estacionar las 24 h en ambas aceras (sin cartel), salvo en dársenas expresamente demarcadas.',
        severity: EvaluationSeverity.danger,
        nextChangeMs: null,
        crossesChange: false,
        regimeKind: RegimeKind.perm,
        paidMins: 0,
        estCost: 0,
      );
    }
    if (conv == 2) {
      return const VeredaEvaluation(
        color: '#ef4444',
        dashed: false,
        headline: 'PROHIBIDO 24 h · CALLE PEATONAL',
        detail:
            'Ley 2.148 Art. 7.1.9 inc. a y Art. 7.1.12: calle peatonal, prohibido circular y estacionar las 24 h (sin necesidad de cartel).',
        severity: EvaluationSeverity.danger,
        nextChangeMs: null,
        crossesChange: false,
        regimeKind: RegimeKind.perm,
        paidMins: 0,
        estCost: 0,
      );
    }
    if (conv == 3) {
      return const VeredaEvaluation(
        color: '#ef4444',
        dashed: false,
        headline: 'CALLE DE CONVIVENCIA · SOLO DÁRSENAS DEMARCADAS',
        detail:
            'Ley 2.148 Art. 7.1.9 inc. a: prohibido estacionar sobre la calzada 24 h; únicamente se admite dentro de las dársenas/bahías expresamente demarcadas.',
        severity: EvaluationSeverity.danger,
        nextChangeMs: null,
        crossesChange: false,
        regimeKind: RegimeKind.perm,
        paidMins: 0,
        estCost: 0,
      );
    }
    return const VeredaEvaluation(
      color: '#ef4444',
      dashed: false,
      headline: 'PROHIBIDO 24 h',
      detail: 'Prohibición permanente las 24 h (riesgo de multa o acarreo).',
      severity: EvaluationSeverity.danger,
      nextChangeMs: null,
      crossesChange: false,
      regimeKind: RegimeKind.perm,
      paidMins: 0,
      estCost: 0,
    );
  }

  if (rule == RuleCode.permitted24h || rule == RuleCode.permitted24hAngle) {
    final isAngle = rule == RuleCode.permitted24hAngle;
    return VeredaEvaluation(
      color: isAngle ? '#14b8a6' : '#10b981',
      dashed: false,
      headline: isAngle
          ? 'PERMITIDO 24 h (45°/90°/paralelo)'
          : 'PERMITIDO 24 h (Gratis)',
      detail:
          'Sin vencimiento horario ni tarifa medida (revisá entradas de garaje, esquinas y paradas).',
      severity: EvaluationSeverity.ok,
      nextChangeMs: null,
      crossesChange: false,
      regimeKind: RegimeKind.free24,
      paidMins: 0,
      estCost: 0,
    );
  }

  if (rule == RuleCode.avenueProhibited7to21 ||
      rule == RuleCode.exceptionProhibited7to21) {
    final w = evalRegimeWindow(RegimeType.ave, startMs, stayHours, holidays);
    if (w.nowActive) {
      return VeredaEvaluation(
        color: '#f59e0b',
        dashed: false,
        headline: 'PROHIBIDO AHORA (hábiles 7–21 h)',
        detail: w.firstOffMs != null
            ? 'Se libera a las ${fmtArtHM(w.firstOffMs!)} hs.'
            : 'Prohibido durante toda tu estadía.',
        severity: EvaluationSeverity.danger,
        nextChangeMs: w.firstOffMs,
        crossesChange: false,
        regimeKind: RegimeKind.aveNow,
        paidMins: 0,
        estCost: 0,
      );
    }
    if (w.crossesIntoActive && w.firstOnMs != null) {
      final firstOnStr = fmtArtShort(w.firstOnMs!, referenceMs: refMs);
      return VeredaEvaluation(
        color: '#f97316',
        dashed: true,
        headline: '⚠ LIBRE AHORA · PROHIBIDO DESDE $firstOnStr',
        detail:
            'Tu estadía ($stayLabel h) supera la ventana libre: desde $firstOnStr pasa a PROHIBIDO (riesgo de grúa).',
        severity: EvaluationSeverity.warn,
        nextChangeMs: w.firstOnMs,
        crossesChange: true,
        regimeKind: RegimeKind.aveCross,
        paidMins: 0,
        estCost: 0,
      );
    }
    final nextOnStr = w.nextOnMs != null
        ? fmtArtShort(w.nextOnMs!, referenceMs: refMs)
        : null;
    return VeredaEvaluation(
      color: '#84cc16',
      dashed: true,
      headline:
          '⏱ LIBRE TEMPORAL${nextOnStr != null ? ' (hasta $nextOnStr)' : ''}',
      detail:
          'Cubierto durante tus $stayLabel h, pero vuelve a prohibirse ${nextOnStr ?? 'el próximo día hábil 07:00'}.',
      severity: EvaluationSeverity.temp,
      nextChangeMs: w.nextOnMs,
      crossesChange: false,
      regimeKind: RegimeKind.aveTemp,
      paidMins: 0,
      estCost: 0,
    );
  }

  // rule 5 (Simple) or 6 (Progresiva)
  final isProg = rule == RuleCode.meteredProgressive;
  final w = evalRegimeWindow(RegimeType.med, startMs, stayHours, holidays);
  final cost = calcBlinkayCost(w.activeMins);
  final estCost = isProg ? cost.progresiva : cost.simple;
  final lbl =
      isProg ? 'Tarifa Progresiva (+30%/h)' : 'Tarifa Simple (\$1.000/h)';
  final convBaySuffix = conv == 3
      ? ' Calle de convivencia: estacioná únicamente dentro de las dársenas/sector demarcado.'
      : '';

  if (w.nowActive) {
    return VeredaEvaluation(
      color: isProg ? '#8b5cf6' : '#3b82f6',
      dashed: false,
      headline: 'MEDIDO AHORA · $lbl',
      detail:
          'Tiempo pago: ${fmtDuration(w.activeMins)} → estimado \$${formatArsInt(estCost)}${w.firstOffMs != null ? ' (gratis desde ${fmtArtHM(w.firstOffMs!)})' : ''}.$convBaySuffix',
      severity: EvaluationSeverity.paid,
      nextChangeMs: w.firstOffMs ?? w.endMs,
      crossesChange: false,
      regimeKind: RegimeKind.medNow,
      paidMins: w.activeMins,
      estCost: estCost,
    );
  }
  if (w.crossesIntoActive && w.firstOnMs != null) {
    final firstOnStr = fmtArtShort(w.firstOnMs!, referenceMs: refMs);
    return VeredaEvaluation(
      color: isProg ? '#c026d3' : '#0ea5e9',
      dashed: true,
      headline: '⚠ GRATIS HASTA $firstOnStr · LUEGO BLINKAY',
      detail:
          'Tu estadía ($stayLabel h) cruza el inicio del medido ($firstOnStr): ${fmtDuration(w.activeMins)} pagos (~\$${formatArsInt(estCost)}).$convBaySuffix',
      severity: EvaluationSeverity.warn,
      nextChangeMs: w.firstOnMs,
      crossesChange: true,
      regimeKind: RegimeKind.medCross,
      paidMins: w.activeMins,
      estCost: estCost,
    );
  }
  final nextOnStr =
      w.nextOnMs != null ? fmtArtShort(w.nextOnMs!, referenceMs: refMs) : null;
  return VeredaEvaluation(
    color: '#84cc16',
    dashed: true,
    headline:
        '⏱ GRATIS EN TU VENTANA${nextOnStr != null ? ' (Medido $nextOnStr)' : ''}',
    detail:
        'Sin costo durante tus $stayLabel h. Si extendés después de ${nextOnStr ?? 'las 08:00'}, debés activar Blinkay.$convBaySuffix',
    severity: EvaluationSeverity.temp,
    nextChangeMs: w.nextOnMs,
    crossesChange: false,
    regimeKind: RegimeKind.medTemp,
    paidMins: 0,
    estCost: 0,
  );
}

final RegExp _reAvEnd = RegExp(r'\bAV\.?$', caseSensitive: false);
final RegExp _reAvStart = RegExp(r'^AV\.?\b', caseSensitive: false);
final RegExp _reDrEnd = RegExp(r',\s*DR\.?$', caseSensitive: false);
final RegExp _reGralEnd = RegExp(r',\s*GRAL\.?$', caseSensitive: false);
final RegExp _reTteGralEnd =
    RegExp(r',\s*TTE\.?\s*GRAL\.?$', caseSensitive: false);
final RegExp _reTitleCase = RegExp(r'(^|\s|\.)([a-zñáéíóúü])');
final RegExp _reAvNiceStart = RegExp(r'^Av\.', caseSensitive: false);
final RegExp _reAltRange = RegExp(r'(\d+)\s*-\s*(\d+)');
final RegExp _reAltSingle = RegExp(r'(\d+)');

final List<(RegExp, String)> _blinkayAccentRules = [
  for (final entry in const <String, String>{
    'AGUERO': 'Agüero',
    'AGUSTIN': 'Agustín',
    'ALVAREZ': 'Álvarez',
    'AMENABAR': 'Amenábar',
    'AMERICA': 'América',
    'ANDRES': 'Andrés',
    'ANGEL': 'Ángel',
    'ARAOZ': 'Aráoz',
    'ARCANGEL': 'Arcángel',
    'ASUNCION': 'Asunción',
    'AZCUENAGA': 'Azcuénaga',
    'BALBIN': 'Balbín',
    'BARTOLOME': 'Bartolomé',
    'BEIRO': 'Beiró',
    'BELEN': 'Belén',
    'BOLIVAR': 'Bolívar',
    'BOYACA': 'Boyacá',
    'CAJON': 'Cajón',
    'CERVINO': 'Cerviño',
    'CESAR': 'César',
    'CLINICA': 'Clínica',
    'COLON': 'Colón',
    'COMISARIA': 'Comisaría',
    'CONCEPCION': 'Concepción',
    'CONSTITUCION': 'Constitución',
    'CORDOBA': 'Córdoba',
    'CRISTOBAL': 'Cristóbal',
    'DEAN': 'Deán',
    'DIAZ': 'Díaz',
    'EJERCITO': 'Ejército',
    'ENTRE RIOS': 'Entre Ríos',
    'ESTACION': 'Estación',
    'FELIU': 'Feliú',
    'FELIX': 'Félix',
    'FERNANDEZ': 'Fernández',
    'GARCIA': 'García',
    'GASCON': 'Gascón',
    'GOMEZ': 'Gómez',
    'GONZALEZ': 'González',
    'GUEMES': 'Güemes',
    'GUTIERREZ': 'Gutiérrez',
    'HECTOR': 'Héctor',
    'HERNANDEZ': 'Hernández',
    'HEROES': 'Héroes',
    'HIPOLITO': 'Hipólito',
    'ITAU': 'Itaú',
    'JARDIN': 'Jardín',
    'JERONIMO': 'Jerónimo',
    'JIMENEZ': 'Jiménez',
    'JOAQUIN': 'Joaquín',
    'JOSE': 'José',
    'JUAREZ': 'Juárez',
    'JULIAN': 'Julián',
    'LINEA': 'Línea',
    'LOPEZ': 'López',
    'MAIPU': 'Maipú',
    'MARIA': 'María',
    'MARMOL': 'Mármol',
    'MARTIN': 'Martín',
    'MARTINEZ': 'Martínez',
    'MATIAS': 'Matías',
    'MEDICO': 'Médico',
    'MELIAN': 'Melián',
    'MENDEZ': 'Méndez',
    'MEXICO': 'México',
    'MUNIZ': 'Muñiz',
    'NESTOR': 'Néstor',
    'NICOLAS': 'Nicolás',
    'NUNEZ': 'Núñez',
    'OLAZABAL': 'Olazábal',
    'ORTUZAR': 'Ortúzar',
    'PARANA': 'Paraná',
    'PENA': 'Peña',
    'PEREZ': 'Pérez',
    'PERON': 'Perón',
    'PERU': 'Perú',
    'POLICLINICO': 'Policlínico',
    'POTOSI': 'Potosí',
    'PUEYRREDON': 'Pueyrredón',
    'RAMIREZ': 'Ramírez',
    'RAMON': 'Ramón',
    'RAUL': 'Raúl',
    'REPUBLICA': 'República',
    'RODRIGUEZ': 'Rodríguez',
    'RUBEN': 'Rubén',
    'SAENZ': 'Sáenz',
    'SAENZ PENA': 'Sáenz Peña',
    'SAN CRISTOBAL': 'San Cristóbal',
    'SAN MARTIN': 'San Martín',
    'SAN NICOLAS': 'San Nicolás',
    'SANCHEZ': 'Sánchez',
    'SANTA FE': 'Santa Fe',
    'SARANDI': 'Sarandí',
    'SEBASTIAN': 'Sebastián',
    'SIMON': 'Simón',
    'SOLIS': 'Solís',
    'SUAREZ': 'Suárez',
    'SUPERI': 'Superí',
    'TACUARI': 'Tacuarí',
    'TOMAS': 'Tomás',
    'TUCUMAN': 'Tucumán',
    'VALENTIN': 'Valentín',
    'VAZQUEZ': 'Vázquez',
    'VELEZ': 'Vélez',
    'VICTOR': 'Víctor',
    'YAPEYU': 'Yapeyú',
  }.entries)
    (RegExp('\\b${entry.key}\\b', caseSensitive: false), entry.value),
];

final List<(RegExp, String)> _titlePrefixRules = [
  (RegExp(r'^(?:TTE\.?|TENIENTE)\s*(?:GRAL\.?|GENERAL)$', caseSensitive: false), 'Tte. Gral.'),
  (RegExp(r'^(?:DR\.?|DOCTOR)$', caseSensitive: false), 'Dr.'),
  (RegExp(r'^(?:DRA\.?|DOCTORA)$', caseSensitive: false), 'Dra.'),
  (RegExp(r'^(?:GRAL\.?|GENERAL)$', caseSensitive: false), 'Gral.'),
  (RegExp(r'^(?:TTE\.?|TENIENTE)$', caseSensitive: false), 'Tte.'),
  (RegExp(r'^(?:TCNEL\.?|TENIENTE\s+CORONEL)$', caseSensitive: false), 'Tcnel.'),
  (RegExp(r'^(?:CNEL\.?|CORONEL)$', caseSensitive: false), 'Cnel.'),
  (RegExp(r'^(?:ING\.?|INGENIERO)$', caseSensitive: false), 'Ing.'),
  (RegExp(r'^(?:PRES\.?|PTE\.?|PRESIDENTE)$', caseSensitive: false), 'Pres.'),
  (RegExp(r'^(?:ALMTE\.?|ALTE\.?|ALMIRANTE)$', caseSensitive: false), 'Almte.'),
  (RegExp(r'^(?:BRIG\.?|BRIGADIER)$', caseSensitive: false), 'Brig.'),
  (RegExp(r'^(?:MCAL\.?|MARISCAL)$', caseSensitive: false), 'Mcal.'),
  (RegExp(r'^(?:CDRO\.?|COMODORO)$', caseSensitive: false), 'Cdro.'),
  (RegExp(r'^(?:CAP\.?|CAPITAN|CAPITÁN)$', caseSensitive: false), 'Cap.'),
  (RegExp(r'^(?:CMTE\.?|CTE\.?|COMANDANTE)$', caseSensitive: false), 'Cmte.'),
  (RegExp(r'^COM\.?$', caseSensitive: false), 'Com.'),
  (RegExp(r'^(?:GDOR\.?|GOBERNADOR)$', caseSensitive: false), 'Gdor.'),
  (RegExp(r'^(?:INT\.?|INTENDENTE)$', caseSensitive: false), 'Int.'),
  (RegExp(r'^(?:MONS\.?|MONSENOR|MONSEÑOR)$', caseSensitive: false), 'Mons.'),
  (RegExp(r'^(?:PBRO\.?|PRESBITERO|PRESBÍTERO)$', caseSensitive: false), 'Pbro.'),
  (RegExp(r'^(?:PROF\.?|PROFESOR)$', caseSensitive: false), 'Prof.'),
  (RegExp(r'^(?:SGTO\.?|SARGENTO)$', caseSensitive: false), 'Sgto.'),
  (RegExp(r'^MY\.?$', caseSensitive: false), 'My.'),
  (RegExp(r'^FRAY$', caseSensitive: false), 'Fray'),
  (RegExp(r'^VIRREY$', caseSensitive: false), 'Virrey'),
  (RegExp(r'^SOLD\.?$', caseSensitive: false), 'Sold.'),
];

final RegExp _reTrailingTitle = RegExp(
  r'\s+((?:TTE\.?|TENIENTE)\s*(?:GRAL\.?|GENERAL)|DR\.?|DOCTOR|DRA\.?|DOCTORA|GRAL\.?|GENERAL|TTE\.?|TENIENTE|TCNEL\.?|CNEL\.?|CORONEL|ING\.?|INGENIERO|PRES\.?|PTE\.?|PRESIDENTE|ALMTE\.?|ALTE\.?|ALMIRANTE|BRIG\.?|MCAL\.?|MARISCAL|CDRO\.?|COMODORO|CAP\.?|CMTE\.?|CTE\.?|GDOR\.?|INT\.?|MONS\.?|PBRO\.?|PROF\.?|SGTO\.?|VIRREY)$',
  caseSensitive: false,
);
final RegExp _reRoadEnd = RegExp(
  r'\b(AVDA\.?|AV\.?|AVENIDA|BV\.?|BOULEVARD|PJE\.?|PASAJE)$',
  caseSensitive: false,
);
final RegExp _reRoadStart = RegExp(
  r'^(AVDA\.?|AV\.?|AVENIDA|BV\.?|BOULEVARD|PJE\.?|PASAJE)\s+',
  caseSensitive: false,
);
final RegExp _reTrailingNum = RegExp(
  r'^(.+?)\s+(\d{1,5}(?:\s*[-–]\s*\d{1,5})?(?:\s+(?:PB|PISO|\d+°?\s*PISO))?)$',
  caseSensitive: false,
);
final RegExp _reNumPrecededByPrep = RegExp(
  r'\b(?:DE|DEL|N°|Nº|NRO\.?)$',
  caseSensitive: false,
);
final RegExp _reJammedNum = RegExp(r'([A-Za-zÀ-ÿ.])(\d{1,5})$');
final RegExp _reLeadingHouseNum = RegExp(r'^(\d{1,5})\s+([A-Za-zÀ-ÿ].+)$');
final RegExp _reDateStreetStart =
    RegExp(r'^\d{1,2}\s+(?:DE\s+|ORIENTALES\b)', caseSensitive: false);
final RegExp _reNonStreetDesc = RegExp(
  r'^(?:BOCA\s+\d+|ACCESO\b|ENTRADA\b|SALIDA\b|AND[EÉ]N\b|PLATAFORMA\b)',
  caseSensitive: false,
);
final RegExp _reEntreClause =
    RegExp(r'^(.+?)(?:,\s*|\s+)entre\s+(.+?)\s+y\s+(.+?)\.?$', caseSensitive: false);
const Set<String> _lowerConnectors = {
  'de',
  'del',
  'la',
  'las',
  'los',
  'y',
  'e',
  'al',
  'a',
  'en',
  'entre',
};
const Set<String> _keepUpperTokens = {
  'FIAB',
  'GCBA',
  'REBAC',
  'UBA',
  'UTN',
  'OSM',
  'CABA',
  'S.A.',
  'S.A',
  'S.R.L.',
  'S.R.L',
  'S.A.S.',
  'S.A.S',
  'N°',
  'Nº',
  'PB',
  'I',
  'II',
  'III',
  'IV',
  'V',
  'VI',
  'VII',
  'VIII',
  'IX',
  'X',
  'A',
  'B',
  'C',
  'D',
  'E',
  'H',
};

String _canonicalRoadPrefix(String token) {
  final up = token.toUpperCase().replaceAll(RegExp(r'\.$'), '');
  if (up == 'AV' || up == 'AVDA' || up == 'AVENIDA') return 'Av.';
  if (up == 'BV' || up == 'BOULEVARD') return 'Bv.';
  if (up == 'PJE' || up == 'PASAJE') return 'Pje.';
  return token;
}

String? _matchExactTitle(String token) {
  final clean = token.trim();
  for (final (re, label) in _titlePrefixRules) {
    if (re.hasMatch(clean)) return label;
  }
  return null;
}

String _applySpanishTitleCase(String raw) {
  var nice = raw.toLowerCase().replaceAllMapped(
        _reTitleCase,
        (m) => '${m.group(1)!}${m.group(2)!.toUpperCase()}',
      );
  for (final (re, replacement) in _blinkayAccentRules) {
    nice = nice.replaceAll(re, replacement);
  }
  final words = nice.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  for (var i = 0; i < words.length; i++) {
    final up = words[i].toUpperCase();
    if (_keepUpperTokens.contains(up)) {
      if (up == 'S.R.L' || up == 'S.R.L.') {
        words[i] = 'S.R.L.';
      } else if (up == 'S.A' || up == 'S.A.') {
        words[i] = 'S.A.';
      } else if (up == 'S.A.S' || up == 'S.A.S.') {
        words[i] = 'S.A.S.';
      } else {
        words[i] = up;
      }
      continue;
    }
    final low = words[i].toLowerCase();
    if (i > 0 && _lowerConnectors.contains(low)) {
      words[i] = low;
    }
  }
  return words.join(' ');
}

/// Formats an inverted GCBA street name into natural Spanish reading order:
/// e.g. `"Anchorena, Tomas Manuel De, Dr."` -> `"Dr. Tomás Manuel de Anchorena"`,
/// `"PERON, JUAN DOMINGO, TTE. GENERAL"` -> `"Tte. Gral. Juan Domingo Perón"`,
/// `"GIANANTONIO, CARLOS A. DR."` -> `"Dr. Carlos A. Gianantonio"`,
/// `"ARREDONDO, VIRREY"` -> `"Virrey Arredondo"`,
/// `"Gomez, Valentin"` -> `"Valentín Gómez"`,
/// `"JUSTO, JUAN B. AV."` -> `"Av. Juan B. Justo"`.
String formatCabaStreetName(String rawStreet) {
  var s = rawStreet.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return '';
  if (_reNonStreetDesc.hasMatch(s)) return s;

  var roadPrefix = '';
  final mRoadStart = _reRoadStart.firstMatch(s);
  if (mRoadStart != null) {
    roadPrefix = _canonicalRoadPrefix(mRoadStart.group(1)!);
    s = s.substring(mRoadStart.end).trim();
  }
  final mRoadEnd = _reRoadEnd.firstMatch(s);
  if (mRoadEnd != null) {
    if (roadPrefix.isEmpty) {
      roadPrefix = _canonicalRoadPrefix(mRoadEnd.group(1)!);
    }
    s = s
        .substring(0, mRoadEnd.start)
        .replaceAll(RegExp(r',\s*$'), '')
        .trim();
  }

  var titlePrefix = '';
  if (s.contains(',')) {
    final parts =
        s.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    while (parts.length >= 2) {
      final maybeTitle = _matchExactTitle(parts.last);
      if (maybeTitle != null) {
        titlePrefix =
            titlePrefix.isNotEmpty ? '$maybeTitle $titlePrefix' : maybeTitle;
        parts.removeLast();
      } else {
        break;
      }
    }
    if (parts.length >= 2) {
      var given = parts.sublist(1).join(' ').trim();
      final mTrail = _reTrailingTitle.firstMatch(given);
      if (mTrail != null) {
        final matched = _matchExactTitle(mTrail.group(1)!);
        if (matched != null) {
          titlePrefix =
              titlePrefix.isNotEmpty ? '$titlePrefix $matched' : matched;
          given = given.substring(0, mTrail.start).trim();
        }
      }
      s = '$given ${parts.first}'.trim();
    } else if (parts.length == 1) {
      s = parts.first;
    }
  } else {
    final mTrail = _reTrailingTitle.firstMatch(s);
    if (mTrail != null) {
      final matched = _matchExactTitle(mTrail.group(1)!);
      if (matched != null) {
        titlePrefix = matched;
        s = s.substring(0, mTrail.start).trim();
      }
    }
  }

  final niceCore = _applySpanishTitleCase(s);
  return [roadPrefix, titlePrefix, niceCore]
      .where((p) => p.isNotEmpty)
      .join(' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _formatSingleAddressAtom(String atom) {
  var clean = atom
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\.$'), '')
      .trim();
  if (clean.isEmpty) return '';
  if (_reNonStreetDesc.hasMatch(clean)) return clean;

  // Separate jammed digits like "Alvear, Marcelo T. De1705" -> "Alvear, Marcelo T. De 1705"
  clean = clean.replaceAllMapped(_reJammedNum, (m) => '${m.group(1)!} ${m.group(2)!}');

  // US-style leading house number from Ecobici GBFS ("1501 Sarmiento" -> "Sarmiento 1501")
  final mLead = _reLeadingHouseNum.firstMatch(clean);
  if (mLead != null && !_reDateStreetStart.hasMatch(clean)) {
    final street = formatCabaStreetName(mLead.group(2)!);
    return '$street ${mLead.group(1)!}'.trim();
  }

  final mNum = _reTrailingNum.firstMatch(clean);
  if (mNum != null &&
      (mNum.group(1)!.contains(',') ||
          !_reNumPrecededByPrep.hasMatch(mNum.group(1)!.trim()))) {
    final street = formatCabaStreetName(mNum.group(1)!);
    return '$street ${mNum.group(2)!}'.trim();
  }
  return formatCabaStreetName(clean);
}

/// Formats a full CABA address (single, dual with `" / "`, Ecobici with `" & "`,
/// FIAB `"entre ... y ..."`, or split street + [rawAltura]) into natural Spanish order.
String formatCabaAddress(String rawAddress, [String rawAltura = '']) {
  final cleanAddr = rawAddress.trim().replaceAll(RegExp(r'\s+'), ' ');
  final cleanAlt = rawAltura.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (cleanAddr.isEmpty && cleanAlt.isEmpty) return '';

  if (cleanAlt.isNotEmpty) {
    final street = formatCabaStreetName(cleanAddr);
    return [street, cleanAlt].where((p) => p.isNotEmpty).join(' ').trim();
  }

  if (_reNonStreetDesc.hasMatch(cleanAddr)) return cleanAddr;

  if (cleanAddr.contains(' / ')) {
    return cleanAddr
        .split(RegExp(r'\s+/\s+'))
        .map((part) => formatCabaAddress(part))
        .where((p) => p.isNotEmpty)
        .join(' / ');
  }

  final mEntre = _reEntreClause.firstMatch(cleanAddr);
  if (mEntre != null) {
    final main = _formatSingleAddressAtom(mEntre.group(1)!);
    final a = formatCabaStreetName(mEntre.group(2)!);
    final b = formatCabaStreetName(mEntre.group(3)!);
    return '$main, entre $a y $b'.trim();
  }

  if (cleanAddr.contains(' & ')) {
    return cleanAddr
        .split(RegExp(r'\s+&\s+'))
        .map((part) => _formatSingleAddressAtom(part))
        .where((p) => p.isNotEmpty)
        .join(' y ');
  }

  return _formatSingleAddressAtom(cleanAddr);
}

/// Formats CABA barrio names with proper Spanish accents & connectors.
String formatCabaBarrio(String rawBarrio) {
  final clean = rawBarrio.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (clean.isEmpty) return '';
  if (clean.toLowerCase() == 'agronomia') return 'Agronomía';
  return _applySpanishTitleCase(clean);
}

bool _isMostlyUpper(String s) {
  final letters = s.replaceAll(RegExp(r'[^A-Za-zÀ-ÿ]'), '');
  if (letters.length < 3) return false;
  final uppers = letters.replaceAll(RegExp(r'[^A-ZÁÉÍÓÚÜÑ]'), '').length;
  return uppers / letters.length >= 0.72;
}

/// Formats POI/entity names (schools, subte stations, decks, Ecobici, etc.)
/// converting ALL-CAPS segments to natural Spanish Title Case while keeping
/// mixed-case names and known acronyms intact.
String formatCabaPlaceName(String rawName) {
  final clean = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (clean.isEmpty) return '';
  return clean
      .split(RegExp(r'\s*·\s*'))
      .map((seg) {
        final t = seg.trim();
        if (t.isEmpty) return '';
        if (RegExp(r'^FIAB\b', caseSensitive: false).hasMatch(t)) {
          return t.replaceFirst(RegExp(r'^fiab', caseSensitive: false), 'FIAB');
        }
        if (_isMostlyUpper(t)) {
          if (t.contains(' - ')) {
            return t
                .split(RegExp(r'\s+-\s+'))
                .map(_applySpanishTitleCase)
                .join(' - ');
          }
          return _applySpanishTitleCase(t);
        }
        var out = t;
        for (final (re, replacement) in _blinkayAccentRules) {
          if (re.hasMatch(out)) {
            out = out.replaceAllMapped(re, (m) {
              final matched = m.group(0)!;
              if (matched == matched.toLowerCase()) {
                return replacement.toLowerCase();
              }
              return replacement;
            });
          }
        }
        return out;
      })
      .where((p) => p.isNotEmpty)
      .join(' · ');
}

/// Produces a clean Garage title without repeating raw GCBA inverted street addresses.
String formatGarageTitle(String nombre, String dir, String tipo) {
  final cleanNombre = nombre.trim().replaceAll(RegExp(r'\s+'), ' ');
  final cleanDir = dir.trim().replaceAll(RegExp(r'\s+'), ' ');
  final cleanTipo = tipo.trim().replaceAll(RegExp(r'\s+'), ' ');
  final normalizedTipo = cleanTipo.isNotEmpty
      ? cleanTipo.replaceAll(RegExp(r'\bGarage\b', caseSensitive: false), 'Garaje')
      : 'Garaje comercial';

  if (cleanNombre.isEmpty) return normalizedTipo;
  final lowNom = cleanNombre.toLowerCase();
  final lowDir = cleanDir.toLowerCase();
  if (lowNom == 'estacionamiento / garage' ||
      lowNom == 'garage comercial' ||
      lowNom == 'garage' ||
      (lowDir.isNotEmpty &&
          (lowNom == lowDir ||
              lowNom == 'garage $lowDir' ||
              lowNom == 'garaje $lowDir')) ||
      RegExp(r'^garage\s+[A-Z0-9,.\s]+$').hasMatch(cleanNombre)) {
    return normalizedTipo;
  }
  return formatCabaPlaceName(cleanNombre);
}

/// Picks the best address string for a Cajón especial, avoiding generic labels
/// like `"Cajón Motos"` when [calle] holds the actual street name.
String resolveCajonAddress(String label, String calle) {
  final lbl = label.trim();
  final cl = calle.trim();
  final isGenericLabel = lbl.isEmpty ||
      RegExp(
        r'^(?:caj[oó]n(?:\s+(?:azul|motos|exclusivo))?|parada(?:\s+de)?\s+taxis?|carga\s+y\s+descarga)$',
        caseSensitive: false,
      ).hasMatch(lbl);
  return formatCabaAddress(isGenericLabel ? cl : lbl);
}

/// Splits a Vía Restringida into a unified element-type title and clean street/corridor subtitle.
({String title, String subtitle}) resolveViaTitleAndSubtitle(
  String kind,
  String nombre,
  String horario,
) {
  final cleanNom = nombre.trim();
  final lowHor = horario.toLowerCase();
  var title = 'Vía restringida';
  if (kind == 'carril_exclusivo') {
    title = 'Carril Exclusivo';
  } else if (kind == 'convivencia') {
    title = lowHor.contains('peatonal')
        ? 'Calle peatonal'
        : 'Calle de convivencia';
  } else if (kind == 'puente_tunel') {
    title = 'Puente / Túnel';
  }
  final stripped = cleanNom
      .replaceFirst(RegExp(r'^Carril\s+Exclusivo(?:\s*·\s*|\s+)', caseSensitive: false), '')
      .replaceFirst(
        RegExp(r'^Calle\s+(?:de\s+convivencia|peatonal)(?:\s*·\s*|\s+)', caseSensitive: false),
        '',
      )
      .trim();
  final subtitle = stripped.isNotEmpty ? formatCabaStreetName(stripped) : '';
  return (title: title, subtitle: subtitle);
}

/// Normalize GCBA callejero street ("JUSTO, JUAN B. AV.", "1301 - 1399")
/// to Blinkay search format ("Av. Juan B. Justo 1351").
String normalizeStreetForBlinkay(String rawCalle, String rawAlt) {
  var s = rawCalle.trim();
  final isAv = _reAvEnd.hasMatch(s) || _reAvStart.hasMatch(s);
  s = s
      .replaceFirst(_reAvEnd, '')
      .replaceFirst(_reDrEnd, '')
      .replaceFirst(_reGralEnd, '')
      .replaceFirst(_reTteGralEnd, '')
      .trim();
  if (s.contains(',')) {
    final parts =
        s.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    if (parts.length >= 2) s = '${parts[1]} ${parts[0]}';
  }
  var nice = s.toLowerCase().replaceAllMapped(
        _reTitleCase,
        (m) => '${m.group(1)!}${m.group(2)!.toUpperCase()}',
      );
  for (final (re, replacement) in _blinkayAccentRules) {
    nice = nice.replaceAll(re, replacement);
  }
  if (isAv && !_reAvNiceStart.hasMatch(nice)) nice = 'Av. $nice';

  var numStr = '';
  final m = _reAltRange.firstMatch(rawAlt);
  if (m != null) {
    final a = int.parse(m.group(1)!);
    final b = int.parse(m.group(2)!);
    var mid = ((a + b) / 2).round();
    if (a % 2 != mid % 2) mid += 1;
    numStr = ' $mid';
  } else {
    final m1 = _reAltSingle.firstMatch(rawAlt);
    if (m1 != null) numStr = ' ${m1.group(1)!}';
  }
  return '$nice$numStr'.trim();
}
