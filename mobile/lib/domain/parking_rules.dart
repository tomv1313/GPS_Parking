import 'dart:math' as math;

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
  final dateParts = isoDate.split('-').map((s) => int.tryParse(s) ?? 0).toList();
  final timeParts =
      timeHHMM.split(':').map((s) => int.tryParse(s) ?? 0).toList();
  final y = dateParts.isNotEmpty ? dateParts[0] : 0;
  final m = dateParts.length > 1 && dateParts[1] > 0 ? dateParts[1] : 1;
  final d = dateParts.length > 2 && dateParts[2] > 0 ? dateParts[2] : 1;
  final hh = timeParts.isNotEmpty ? timeParts[0] : 0;
  final mm = timeParts.length > 1 ? timeParts[1] : 0;
  // UTC time = ART time + 3 hours
  return DateTime.utc(y, m, d, hh + 3, mm).millisecondsSinceEpoch;
}

const List<String> _dowShort = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];

String fmtArtDayTag(int epochMs) {
  final p = toArtParts(epochMs);
  return '${_dowShort[p.dow]} ${p.day}/${p.month.toString().padLeft(2, '0')}';
}

String fmtArtShort(int epochMs, {int? referenceMs}) {
  final p = toArtParts(epochMs);
  final hm =
      '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
  final dayTag = '${_dowShort[p.dow]} ${p.day}';
  if (referenceMs != null) {
    final ref = toArtParts(referenceMs);
    if (p.isoDate == ref.isoDate) return 'Hoy $dayTag $hm';
    final tomorrow = toArtParts(referenceMs + 86400000);
    if (p.isoDate == tomorrow.isoDate) return 'Mañana $dayTag $hm';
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

DayKind _getDayKindFromParts(ArtParts p, Map<String, String> holidays) {
  if (p.dow == 0 || holidays.containsKey(p.isoDate)) return DayKind.holiday;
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
  bool isAt(int ms) {
    final p = toArtParts(ms);
    return p.dow == dow && p.minuteOfDay >= h0Min && p.minuteOfDay < h1Min;
  }

  const stepMs = 10 * 60000;
  final endMs = startMs + (stayHours * 60).round() * 60000;
  final nowActive = isAt(startMs);
  var prev = nowActive;
  int? firstOnMs;
  int? firstOffMs;
  var t = startMs;
  while (t < endMs) {
    final nextB = math.min(endMs, (t / stepMs).floor() * stepMs + stepMs);
    final active = isAt(t);
    if (!prev && active && firstOnMs == null) firstOnMs = t;
    if (prev && !active && firstOffMs == null) firstOffMs = t;
    prev = active;
    t = nextB;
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

const List<String> _feriaWeeklyDayLabels = [
  'Todos los domingos',
  'Todos los lunes',
  'Todos los martes',
  'Todos los miércoles',
  'Todos los jueves',
  'Todos los viernes',
  'Todos los sábados',
];

String _fmtMinsHm(int mins) {
  final hh = (mins ~/ 60).toString().padLeft(2, '0');
  final mm = (mins % 60).toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Formats a FIAB street fair weekday. Only adds "Todos los `<día>`" when the
/// fair has a fixed constant weekly day (`dow` 0..6); otherwise returns
/// [fallbackDia] untouched.
String formatFeriaWeeklyDay(int? dow, [String? fallbackDia]) {
  if (dow != null && dow >= 0 && dow <= 6) {
    return _feriaWeeklyDayLabels[dow];
  }
  return (fallbackDia ?? '').trim();
}

String formatFeriaWeeklySchedule({
  int? dow,
  int? h0,
  int? h1,
  String? dia,
  String? horario,
}) {
  if (dow != null && dow >= 0 && dow <= 6) {
    final dayLabel = _feriaWeeklyDayLabels[dow];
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
    'ALVAREZ': 'Álvarez',
    'AMENABAR': 'Amenábar',
    'ANGEL': 'Ángel',
    'ARAOZ': 'Aráoz',
    'AZCUENAGA': 'Azcuénaga',
    'BALBIN': 'Balbín',
    'BARTOLOME': 'Bartolomé',
    'BEIRO': 'Beiró',
    'BELEN': 'Belén',
    'BOLIVAR': 'Bolívar',
    'BOYACA': 'Boyacá',
    'CERVINO': 'Cerviño',
    'COLON': 'Colón',
    'CONSTITUCION': 'Constitución',
    'CORDOBA': 'Córdoba',
    'DEAN': 'Deán',
    'DIAZ': 'Díaz',
    'ENTRE RIOS': 'Entre Ríos',
    'GASCON': 'Gascón',
    'GOMEZ': 'Gómez',
    'GUEMES': 'Güemes',
    'HIPOLITO': 'Hipólito',
    'JOSE': 'José',
    'JUAREZ': 'Juárez',
    'LOPEZ': 'López',
    'MAIPU': 'Maipú',
    'MARIA': 'María',
    'MARMOL': 'Mármol',
    'MARTIN': 'Martín',
    'MELIAN': 'Melián',
    'MEXICO': 'México',
    'MUNIZ': 'Muñiz',
    'NICOLAS': 'Nicolás',
    'OLAZABAL': 'Olazábal',
    'PARANA': 'Paraná',
    'PENA': 'Peña',
    'PERON': 'Perón',
    'PERU': 'Perú',
    'POTOSI': 'Potosí',
    'PUEYRREDON': 'Pueyrredón',
    'RAMON': 'Ramón',
    'RAUL': 'Raúl',
    'RODRIGUEZ': 'Rodríguez',
    'SAENZ': 'Sáenz',
    'SAENZ PENA': 'Sáenz Peña',
    'SAN MARTIN': 'San Martín',
    'SAN NICOLAS': 'San Nicolás',
    'SANCHEZ': 'Sánchez',
    'SANTA FE': 'Santa Fe',
    'SARANDI': 'Sarandí',
    'SOLIS': 'Solís',
    'SUPERI': 'Superí',
    'TACUARI': 'Tacuarí',
    'TUCUMAN': 'Tucumán',
    'VELEZ': 'Vélez',
    'YAPEYU': 'Yapeyú',
  }.entries)
    (RegExp('\\b${entry.key}\\b', caseSensitive: false), entry.value),
];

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
