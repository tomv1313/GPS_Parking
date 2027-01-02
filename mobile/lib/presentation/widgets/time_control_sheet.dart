import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../domain/parking_rules.dart';
import '../../services/official_clock_service.dart';
import '../map/parking_map_style.dart';

enum QuickTimeScenario {
  live,
  eve1930,
  night22,
  sat10,
}

class TimeControlSelection {
  const TimeControlSelection({
    required this.isCustom,
    required this.customStartMs,
    required this.stayHours,
  });

  final bool isCustom;
  final int customStartMs;
  final int stayHours;
}

/// Computes preset planned scenarios in ART (UTC-3), matching `src/App.tsx`.
TimeControlSelection computeQuickScenario({
  required QuickTimeScenario scenario,
  required int liveNowMs,
  required Map<String, String> holidays,
}) {
  if (scenario == QuickTimeScenario.live) {
    return TimeControlSelection(
      isCustom: false,
      customStartMs: liveNowMs,
      stayHours: 3,
    );
  }
  final nowArt = toArtParts(liveNowMs);
  if (scenario == QuickTimeScenario.eve1930) {
    var ms = artDateTimeToEpochMs(nowArt.isoDate, '19:30');
    while ([0, 5, 6].contains(toArtParts(ms).dow) ||
        holidays.containsKey(toArtParts(ms).isoDate)) {
      ms += 86400000;
    }
    return TimeControlSelection(isCustom: true, customStartMs: ms, stayHours: 3);
  }
  if (scenario == QuickTimeScenario.night22) {
    var ms = artDateTimeToEpochMs(nowArt.isoDate, '22:00');
    while ([0, 5, 6].contains(toArtParts(ms).dow) ||
        holidays.containsKey(toArtParts(ms).isoDate)) {
      ms += 86400000;
    }
    return TimeControlSelection(
      isCustom: true,
      customStartMs: ms,
      stayHours: 11,
    );
  }
  // Saturday 10:00 (4 h)
  var ms = artDateTimeToEpochMs(nowArt.isoDate, '10:00');
  while (toArtParts(ms).dow != 6) {
    ms += 86400000;
  }
  return TimeControlSelection(isCustom: true, customStartMs: ms, stayHours: 4);
}

const List<int> stayHourChoices = [1, 2, 3, 4, 5, 6, 8, 10, 11, 12, 14];

/// Bottom sheet to switch between Live ART clock and Planned arrival date/time,
/// adjust stay duration (`stayHours`), and inspect the active CABA regime ribbon.
/// Fully localized in ES / EN / PT.
class TimeControlSheet extends StatefulWidget {
  const TimeControlSheet({
    super.key,
    required this.liveNowMs,
    required this.isCustomMode,
    required this.customStartMs,
    required this.stayHours,
    required this.holidays,
    required this.clockStatus,
    required this.offlineMode,
    required this.onChanged,
    required this.onSyncClock,
    this.lang = AppLang.es,
  });

  final int liveNowMs;
  final bool isCustomMode;
  final int customStartMs;
  final int stayHours;
  final Map<String, String> holidays;
  final ClockStatus clockStatus;
  final bool offlineMode;
  final ValueChanged<TimeControlSelection> onChanged;
  final Future<void> Function() onSyncClock;
  final AppLang lang;

  @override
  State<TimeControlSheet> createState() => _TimeControlSheetState();
}

class _TimeControlSheetState extends State<TimeControlSheet> {
  late bool _isCustom;
  late int _customStartMs;
  late int _stayHours;
  bool _syncingClock = false;

  @override
  void initState() {
    super.initState();
    _isCustom = widget.isCustomMode;
    _customStartMs = widget.customStartMs;
    _stayHours = widget.stayHours;
  }

  int get _activeStartMs => _isCustom ? _customStartMs : widget.liveNowMs;

  void _emit() {
    widget.onChanged(
      TimeControlSelection(
        isCustom: _isCustom,
        customStartMs: _customStartMs,
        stayHours: _stayHours,
      ),
    );
  }

  Future<void> _pickDate(ParkingStrings tr) async {
    final p = toArtParts(_activeStartMs);
    final initial = DateTime(p.year, p.month, p.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(p.year - 1, 1, 1),
      lastDate: DateTime(p.year + 2, 12, 31),
      helpText: tr.s('pickArrivalDateHelp'),
    );
    if (picked == null || !mounted) return;
    final iso =
        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    final hm =
        '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
    setState(() {
      _customStartMs = artDateTimeToEpochMs(iso, hm);
      _isCustom = true;
    });
    _emit();
  }

  Future<void> _pickTime(ParkingStrings tr) async {
    final p = toArtParts(_activeStartMs);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: p.hour, minute: p.minute),
      helpText: tr.s('pickArrivalTimeHelp'),
    );
    if (picked == null || !mounted) return;
    final hm =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      _customStartMs = artDateTimeToEpochMs(p.isoDate, hm);
      _isCustom = true;
    });
    _emit();
  }

  void _applyScenario(QuickTimeScenario scenario) {
    final next = computeQuickScenario(
      scenario: scenario,
      liveNowMs: widget.liveNowMs,
      holidays: widget.holidays,
    );
    setState(() {
      _isCustom = next.isCustom;
      _customStartMs = next.customStartMs;
      _stayHours = next.stayHours;
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(widget.lang);
    final startMs = _activeStartMs;
    final endMs = startMs + _stayHours * 3600000;
    final artStart = toArtParts(startMs);
    final holidayName = widget.holidays[artStart.isoDate];
    final regime = ParkingRegimeSnapshot.evaluate(
      startMs: startMs,
      stayHours: _stayHours,
      holidays: widget.holidays,
    );
    final blinkayCost = calcBlinkayCost(regime.medWindow.activeMins);

    final clockSourceText = switch (widget.clockStatus.source) {
      ClockSource.server => tr.s('clockSourceServer'),
      ClockSource.gps => tr.s('clockSourceGps'),
      ClockSource.device => tr.s('clockSourceDevice'),
    };
    final skewText = widget.clockStatus.hasSignificantSkew
        ? tr.s('clockSkewMinutes', {
            'min': (widget.clockStatus.skewMs.abs() / 60000).round(),
          })
        : '';

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.schedule_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr.s('timeSheetTitle'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        tr.s('timeSheetSubtitle'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: tr.s('close'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment<bool>(
                  value: false,
                  icon: const Icon(Icons.sensors_rounded, size: 16),
                  label: Text(tr.s('live')),
                ),
                ButtonSegment<bool>(
                  value: true,
                  icon: const Icon(Icons.event_rounded, size: 16),
                  label: Text(tr.s('planMode')),
                ),
              ],
              selected: {_isCustom},
              onSelectionChanged: (sel) {
                final wantCustom = sel.first;
                setState(() {
                  _isCustom = wantCustom;
                  if (wantCustom && _customStartMs <= 0) {
                    _customStartMs = widget.liveNowMs;
                  }
                });
                _emit();
              },
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.access_time_filled_rounded, size: 15),
                  label: Text(tr.s('presetNow3h')),
                  onPressed: () => _applyScenario(QuickTimeScenario.live),
                ),
                ActionChip(
                  label: Text(tr.s('presetWeekday1930')),
                  onPressed: () => _applyScenario(QuickTimeScenario.eve1930),
                ),
                ActionChip(
                  label: Text(tr.s('presetNight22')),
                  onPressed: () => _applyScenario(QuickTimeScenario.night22),
                ),
                ActionChip(
                  label: Text(tr.s('presetSat10')),
                  onPressed: () => _applyScenario(QuickTimeScenario.sat10),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickDate(tr),
                    icon: const Icon(Icons.calendar_today_rounded, size: 16),
                    label: Text(fmtArtDayTag(startMs, lang: widget.lang.code)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickTime(tr),
                    icon: const Icon(Icons.schedule_rounded, size: 16),
                    label: Text('${fmtArtHM(startMs)} ART'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              tr.s('estimatedStayDuration', {'hours': _stayHours}),
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final h in stayHourChoices)
                  ChoiceChip(
                    label: Text('$h h'),
                    selected: _stayHours == h,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _stayHours = h);
                      _emit();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${fmtArtShort(startMs, referenceMs: widget.liveNowMs, lang: widget.lang.code)} → ${fmtArtShort(endMs, referenceMs: widget.liveNowMs, lang: widget.lang.code)} ($_stayHours h)',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (holidayName != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      tr.s('holidayBanner', {'name': holidayName}),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF10B981),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  _StatusLine(
                    color: regime.aveWindow.nowActive
                        ? const Color(0xFFF59E0B)
                        : (regime.aveWindow.crossesIntoActive
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF10B981)),
                    text: regime.aveWindow.crossesIntoActive &&
                            regime.aveWindow.firstOnMs != null
                        ? tr.s('avenuesProhibitedFrom', {
                            'when': fmtArtShort(
                              regime.aveWindow.firstOnMs!,
                              referenceMs: widget.liveNowMs,
                              lang: widget.lang.code,
                            ),
                          })
                        : (!regime.aveWindow.nowActive
                            ? tr.s('avenuesFreeUntil', {
                                'when': regime.aveWindow.nextOnMs != null
                                    ? fmtArtShort(
                                        regime.aveWindow.nextOnMs!,
                                        referenceMs: widget.liveNowMs,
                                        lang: widget.lang.code,
                                      )
                                    : tr.s('nextWeekday'),
                              })
                            : tr.s('avenuesProhibitedNow')),
                  ),
                  const SizedBox(height: 4),
                  _StatusLine(
                    color: regime.medWindow.nowActive
                        ? const Color(0xFF3B82F6)
                        : (regime.medWindow.crossesIntoActive
                            ? const Color(0xFFC026D3)
                            : const Color(0xFF10B981)),
                    text: regime.medWindow.activeMins > 0
                        ? tr.s('blinkayPaidSummary', {
                            'dur': fmtDuration(regime.medWindow.activeMins),
                            'simple': formatArsInt(blinkayCost.simple),
                            'prog': formatArsInt(blinkayCost.progresiva),
                          })
                        : tr.s('meteredFreeWholeStay'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr.s('clockStatusLine', {
                      'source': clockSourceText,
                      'skew': skewText,
                    }),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: widget.clockStatus.hasSignificantSkew
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (!widget.offlineMode)
                  TextButton.icon(
                    onPressed: _syncingClock
                        ? null
                        : () async {
                            setState(() => _syncingClock = true);
                            try {
                              await widget.onSyncClock();
                            } finally {
                              if (mounted) {
                                setState(() => _syncingClock = false);
                              }
                            }
                          },
                    icon: _syncingClock
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 16),
                    label: Text(tr.s('syncClockBtn')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(top: 5, right: 8),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        Expanded(
          child: Text(text, style: theme.textTheme.bodySmall),
        ),
      ],
    );
  }
}
