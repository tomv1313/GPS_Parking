import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../domain/parking_rules.dart';
import '../../services/parking_alarm_service.dart';

enum ParkHereSource {
  selectedCurb,
  selectedPoint,
  gpsLocation,
  mapCenter,
  activeSession,
}

enum ParkRestrictionSeverity {
  none,
  caution,
  prohibited,
}

class ParkRestrictionAssessment {
  const ParkRestrictionAssessment({
    required this.severity,
    required this.reasons,
  });

  final ParkRestrictionSeverity severity;
  final List<String> reasons;

  bool get hasRestrictions => severity != ParkRestrictionSeverity.none;
}

class ParkHereDraft {
  const ParkHereDraft({
    required this.lat,
    required this.lng,
    required this.street,
    required this.altura,
    required this.lado,
    required this.barrio,
    required this.rule,
    required this.tarifa,
    this.conv = 0,
    this.contextAlerts = const [],
    this.hasBusStop = false,
    this.hasCajon = false,
    this.hasMapillaryConflict = false,
    this.source = ParkHereSource.selectedCurb,
  });

  final double lat;
  final double lng;
  final String street;
  final String altura;
  final String lado;
  final String barrio;
  final RuleCode rule;
  final TarifaType tarifa;
  final int conv;
  final List<String> contextAlerts;
  final bool hasBusStop;
  final bool hasCajon;
  final bool hasMapillaryConflict;
  final ParkHereSource source;
}

/// Evaluates whether the selected parking spot has active or upcoming
/// restrictions/prohibitions/tariffs/alerts during the planned stay.
ParkRestrictionAssessment evaluateParkHereRestrictions({
  required ParkHereDraft draft,
  required VeredaEvaluation evaluation,
  required AppLang lang,
}) {
  final tr = ParkingStrings(lang);
  var severity = ParkRestrictionSeverity.none;
  final reasons = <String>[];

  void elevate(ParkRestrictionSeverity next) {
    if (next.index > severity.index) severity = next;
  }

  void addReason(String text) {
    final clean = text.trim();
    if (clean.isNotEmpty && !reasons.contains(clean)) {
      reasons.add(clean);
    }
  }

  if (evaluation.severity == EvaluationSeverity.danger ||
      (evaluation.severity == EvaluationSeverity.warn &&
          evaluation.regimeKind == RegimeKind.aveCross)) {
    elevate(ParkRestrictionSeverity.prohibited);
    final headline = localizeParkingText(evaluation.headline, lang);
    final detail = localizeParkingText(evaluation.detail, lang);
    addReason(detail.isNotEmpty ? '$headline — $detail' : headline);
  } else if (evaluation.severity == EvaluationSeverity.paid ||
      evaluation.severity == EvaluationSeverity.warn) {
    elevate(ParkRestrictionSeverity.caution);
    final headline = localizeParkingText(evaluation.headline, lang);
    final detail = localizeParkingText(evaluation.detail, lang);
    addReason(detail.isNotEmpty ? '$headline — $detail' : headline);
  }

  if (draft.hasMapillaryConflict) {
    elevate(ParkRestrictionSeverity.prohibited);
    addReason(tr.s('parkRestrictionMapillaryConflict'));
  }

  if (draft.hasBusStop) {
    elevate(ParkRestrictionSeverity.caution);
    addReason(tr.s('parkRestrictionBusStop'));
  }

  if (draft.hasCajon) {
    elevate(ParkRestrictionSeverity.caution);
    addReason(tr.s('parkRestrictionCajon'));
  }

  for (final alert in draft.contextAlerts) {
    elevate(ParkRestrictionSeverity.caution);
    addReason(localizeParkingText(alert, lang));
  }

  return ParkRestrictionAssessment(
    severity: severity,
    reasons: reasons.take(4).toList(growable: false),
  );
}

class ParkHereSubmission {
  const ParkHereSubmission({
    required this.session,
    required this.showOngoingNotification,
  });

  final ParkingSession session;
  final bool showOngoingNotification;
}

/// Bottom sheet to confirm "Estacioné acá" (or edit an existing active parking
/// alarm), add an optional note, choose stay duration OR fixed calendar
/// departure time, pick alarm mode (Auto / Rule change / Exact date & time),
/// and schedule a native Android AlarmManager alert. Fully localized in ES / EN / PT.
class ParkHereSheet extends StatefulWidget {
  const ParkHereSheet({
    super.key,
    required this.draft,
    required this.startMs,
    required this.liveNowMs,
    required this.initialStayHours,
    required this.initialReminderEnabled,
    required this.initialReminderLeadMin,
    required this.holidays,
    this.existingSession,
    this.editingSession,
    this.initialShowOngoing = true,
    this.promptNote = false,
    this.lang = AppLang.es,
    this.coordinateFormat = CoordinateFormat.decimal,
  });

  final ParkHereDraft draft;
  final int startMs;
  final int liveNowMs;
  final int initialStayHours;
  final bool initialReminderEnabled;
  final int initialReminderLeadMin;
  final Map<String, String> holidays;
  final ParkingSession? existingSession;
  final ParkingSession? editingSession;
  final bool initialShowOngoing;
  final bool promptNote;
  final AppLang lang;
  final CoordinateFormat coordinateFormat;

  @override
  State<ParkHereSheet> createState() => _ParkHereSheetState();
}

class _ParkHereSheetState extends State<ParkHereSheet> {
  static const List<int> _stayChoices = [1, 2, 3, 4, 6, 8, 11, 12];
  static const List<int> _leadChoices = [10, 15, 20, 30, 45, 60];

  late final TextEditingController _streetController;
  late final TextEditingController _noteController;
  late int _stayHours;
  late bool _remEnabled;
  late int _remLeadMin;
  late bool _showOngoing;

  // Advanced schedule (fixed calendar departure + exact alarm time)
  bool _advancedExpanded = false;
  bool _useFixedEnd = false;
  late int _fixedEndMs;
  ParkingAlarmMode _alarmMode = ParkingAlarmMode.auto;
  late int _customAlarmMs;

  @override
  void initState() {
    super.initState();
    final edit = widget.editingSession;
    final formattedAddr =
        formatCabaAddress(widget.draft.street, widget.draft.altura);
    _streetController = TextEditingController(
      text: formattedAddr.isNotEmpty
          ? formattedAddr
          : (widget.draft.street.isNotEmpty
              ? widget.draft.street
              : formatCoordinates(
                  widget.draft.lat,
                  widget.draft.lng,
                  format: widget.coordinateFormat,
                )),
    );
    _noteController = TextEditingController(text: edit?.note ?? '');
    _stayHours = (edit != null ? edit.stayHours.round() : widget.initialStayHours)
        .clamp(1, 24);
    _remEnabled = edit?.reminderEnabled ?? widget.initialReminderEnabled;
    _remLeadMin = (edit?.reminderLeadMin ?? widget.initialReminderLeadMin)
        .clamp(5, 720);
    _showOngoing = widget.initialShowOngoing;

    // Sensible initial fixed departure & exact alarm defaults aligned to ART,
    // pre-populated from editingSession when editing an active alarm.
    final defaultEnd = widget.startMs + _stayHours * 3600000;
    if (edit?.plannedEndMs != null && edit!.plannedEndMs! > widget.startMs) {
      _useFixedEnd = true;
      _fixedEndMs = edit.plannedEndMs!;
      _advancedExpanded = true;
    } else {
      _useFixedEnd = false;
      _fixedEndMs = _roundToNext15Min(defaultEnd);
    }

    _alarmMode = edit?.alarmMode ?? ParkingAlarmMode.auto;
    if (_alarmMode != ParkingAlarmMode.auto) {
      _advancedExpanded = true;
    }

    if (edit?.customAlarmAtMs != null && edit!.customAlarmAtMs! > 0) {
      _customAlarmMs = edit.customAlarmAtMs!;
      if (_alarmMode == ParkingAlarmMode.customExactTime) {
        _advancedExpanded = true;
      }
    } else {
      final defaultCustomAlarm = _fixedEndMs - _remLeadMin * 60000;
      _customAlarmMs = defaultCustomAlarm > widget.liveNowMs + 60000
          ? defaultCustomAlarm
          : _roundToNext15Min(widget.liveNowMs + 30 * 60000);
    }
  }

  @override
  void dispose() {
    _streetController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  static int _roundToNext15Min(int epochMs) {
    const step = 15 * 60000;
    return ((epochMs + step - 1) ~/ step) * step;
  }

  double get _effectiveStayHours {
    if (_useFixedEnd && _fixedEndMs > widget.startMs) {
      final raw = (_fixedEndMs - widget.startMs) / 3600000.0;
      return raw.clamp(0.25, 72.0);
    }
    return _stayHours.toDouble();
  }

  int get _effectiveEndMs {
    if (_useFixedEnd && _fixedEndMs > widget.startMs) {
      return _fixedEndMs;
    }
    return widget.startMs + _stayHours * 3600000;
  }

  Future<void> _pickArtDate({required bool forDeparture}) async {
    final baseMs = forDeparture ? _fixedEndMs : _customAlarmMs;
    final parts = toArtParts(baseMs);
    final nowParts = toArtParts(widget.liveNowMs);
    final initialDate = DateTime(parts.year, parts.month, parts.day);
    final firstDate = DateTime(nowParts.year, nowParts.month, nowParts.day);
    final lastDate = firstDate.add(const Duration(days: 14));

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate.isBefore(firstDate)
          ? firstDate
          : (initialDate.isAfter(lastDate) ? lastDate : initialDate),
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked == null || !mounted) return;
    final isoDate =
        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    final hm =
        '${parts.hour.toString().padLeft(2, '0')}:${parts.minute.toString().padLeft(2, '0')}';
    final nextMs = artDateTimeToEpochMs(isoDate, hm);
    setState(() {
      if (forDeparture) {
        _fixedEndMs = nextMs;
        _useFixedEnd = true;
      } else {
        _customAlarmMs = nextMs;
        _alarmMode = ParkingAlarmMode.customExactTime;
      }
    });
  }

  Future<void> _pickArtTime({required bool forDeparture}) async {
    final baseMs = forDeparture ? _fixedEndMs : _customAlarmMs;
    final parts = toArtParts(baseMs);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: parts.hour, minute: parts.minute),
    );
    if (picked == null || !mounted) return;
    final hm =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    var nextMs = artDateTimeToEpochMs(parts.isoDate, hm);
    // If user picks an earlier clock hour on today's date, advance smoothly to tomorrow.
    final minRef = forDeparture ? widget.startMs : widget.liveNowMs;
    final nowParts = toArtParts(widget.liveNowMs);
    if (nextMs <= minRef && parts.isoDate == nowParts.isoDate) {
      nextMs += 86400000;
    }
    setState(() {
      if (forDeparture) {
        _fixedEndMs = nextMs;
        _useFixedEnd = true;
      } else {
        _customAlarmMs = nextMs;
        _alarmMode = ParkingAlarmMode.customExactTime;
      }
    });
  }

  void _applyQuickDeparturePreset(int hour, int minute, {int addDays = 0}) {
    final refParts = toArtParts(widget.startMs + addDays * 86400000);
    final hm =
        '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
    var ms = artDateTimeToEpochMs(refParts.isoDate, hm);
    if (addDays == 0 && ms <= widget.startMs + 10 * 60000) {
      ms += 86400000;
    }
    setState(() {
      _fixedEndMs = ms;
      _useFixedEnd = true;
    });
  }

  String _sourceLabel(ParkingStrings tr) {
    return switch (widget.draft.source) {
      ParkHereSource.selectedCurb => tr.s('parkSourceSelectedCurb'),
      ParkHereSource.selectedPoint => tr.s('parkSourceSelectedPoint'),
      ParkHereSource.gpsLocation => tr.s('parkSourceGps'),
      ParkHereSource.mapCenter => tr.s('parkSourceMapCenter'),
      ParkHereSource.activeSession => tr.s('parkSourceActiveSession'),
    };
  }

  IconData get _sourceIcon => switch (widget.draft.source) {
        ParkHereSource.selectedCurb => Icons.add_road_rounded,
        ParkHereSource.selectedPoint => Icons.push_pin_outlined,
        ParkHereSource.gpsLocation => Icons.my_location_rounded,
        ParkHereSource.mapCenter => Icons.center_focus_strong_rounded,
        ParkHereSource.activeSession => Icons.edit_notifications_rounded,
      };

  ParkingSession _buildSession(VeredaEvaluation ev) {
    final edit = widget.editingSession;
    final isMetered = widget.draft.rule == RuleCode.meteredSimple ||
        widget.draft.rule == RuleCode.meteredProgressive;
    final blinkayAddr = isMetered
        ? (edit != null && edit.blinkayAddress.isNotEmpty
            ? edit.blinkayAddress
            : normalizeStreetForBlinkay(widget.draft.street, widget.draft.altura))
        : '';
    final streetText = _streetController.text.trim();
    final useRawStreet = widget.draft.street.isNotEmpty &&
        streetText ==
            formatCabaAddress(widget.draft.street, widget.draft.altura);

    final effectiveHours = _effectiveStayHours;
    final plannedEnd =
        (_useFixedEnd && _fixedEndMs > widget.startMs) ? _fixedEndMs : null;
    final customAlarm = (_remEnabled &&
            _alarmMode == ParkingAlarmMode.customExactTime &&
            _customAlarmMs > widget.liveNowMs)
        ? _customAlarmMs
        : null;

    return ParkingSession(
      id: edit?.id ?? 'local_${widget.liveNowMs}',
      ownerId: edit?.ownerId ?? 'local',
      lat: widget.draft.lat,
      lng: widget.draft.lng,
      street: useRawStreet ? widget.draft.street : streetText,
      altura: useRawStreet ? widget.draft.altura : '',
      lado: widget.draft.lado,
      barrio: widget.draft.barrio,
      rule: widget.draft.rule,
      tarifa: widget.draft.tarifa,
      blinkayAddress: blinkayAddr,
      parkedAtMs: edit?.parkedAtMs ?? widget.startMs,
      stayHours: effectiveHours,
      reminderEnabled: _remEnabled,
      reminderLeadMin: _remLeadMin,
      nextChangeMs: ev.nextChangeMs ?? 0,
      note: _noteController.text.trim(),
      active: true,
      plannedEndMs: plannedEnd,
      alarmMode: _alarmMode,
      customAlarmAtMs: customAlarm,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(widget.lang);
    final ev = evaluateVeredaWindow(
      widget.draft.rule,
      widget.startMs,
      _effectiveStayHours,
      widget.holidays,
      referenceMs: widget.liveNowMs,
      conv: widget.draft.conv,
    );
    final restrictions = evaluateParkHereRestrictions(
      draft: widget.draft,
      evaluation: ev,
      lang: widget.lang,
    );
    final previewSession = _buildSession(ev);
    final alarmTarget = computeSessionAlarmTarget(
      previewSession,
      nowMs: widget.liveNowMs,
    );
    final isMetered = widget.draft.rule == RuleCode.meteredSimple ||
        widget.draft.rule == RuleCode.meteredProgressive;
    final blinkayCost = isMetered ? calcBlinkayCost(ev.paidMins) : null;

    final existing = widget.existingSession;
    final existingAddr = existing != null
        ? (formatCabaAddress(existing.street, existing.altura).isNotEmpty
            ? formatCabaAddress(existing.street, existing.altura)
            : existing.street)
        : '';

    final endMs = _effectiveEndMs;
    final stayDurationMins =
        math.max(15, ((endMs - widget.startMs) / 60000).round());
    final hasLaterRuleChange = _remEnabled &&
        alarmTarget != null &&
        !alarmTarget.isRuleChange &&
        !alarmTarget.isCustomTime &&
        ev.nextChangeMs != null &&
        ev.nextChangeMs! > endMs;
    final customAlarmInvalid = _remEnabled &&
        _alarmMode == ParkingAlarmMode.customExactTime &&
        _customAlarmMs <= widget.liveNowMs;
    final fixedEndInvalid = _useFixedEnd && _fixedEndMs <= widget.startMs;

    final String alarmSubtitle;
    if (customAlarmInvalid) {
      alarmSubtitle = tr.s('customTimeMustBeFuture');
    } else if (alarmTarget == null) {
      alarmSubtitle = tr.s('alarmFallbackSub');
    } else if (alarmTarget.isCustomTime) {
      alarmSubtitle = tr.s('customAlarmPreview', {
        'trigger': fmtArtShort(
          alarmTarget.triggerAtMs,
          referenceMs: widget.liveNowMs,
          lang: widget.lang.code,
        ),
      });
    } else {
      alarmSubtitle = tr.s('alarmPreviewSub', {
        'trigger': fmtArtShort(
          alarmTarget.triggerAtMs,
          referenceMs: widget.liveNowMs,
          lang: widget.lang.code,
        ),
        'kind': alarmTarget.isRuleChange
            ? tr.s('ruleChangeKind')
            : tr.s('stayEndKind'),
        'eventTime': fmtArtHM(alarmTarget.eventAtMs),
      });
    }

    final depParts = toArtParts(_fixedEndMs);
    final customParts = toArtParts(_customAlarmMs);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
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
                  Icon(
                    widget.editingSession != null
                        ? Icons.edit_notifications_rounded
                        : Icons.directions_car_filled_rounded,
                    color: widget.editingSession != null
                        ? const Color(0xFFFF0080)
                        : theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.editingSession != null
                              ? tr.s('editParkHereTitle')
                              : tr.s('parkHereTitle'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              widget.draft.barrio.isNotEmpty
                                  ? '${formatCabaBarrio(widget.draft.barrio)} · ${tr.s('startArtLabel', {'time': fmtArtHM(widget.startMs)})}'
                                  : tr.s('startArtLabel', {
                                      'time': fmtArtHM(widget.startMs),
                                    }),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.secondaryContainer
                                    .withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _sourceIcon,
                                    size: 11,
                                    color:
                                        theme.colorScheme.onSecondaryContainer,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    _sourceLabel(tr),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: theme
                                          .colorScheme.onSecondaryContainer,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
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
              if (restrictions.hasRestrictions) ...[
                const SizedBox(height: 8),
                _buildRestrictionHeaderBanner(theme, tr, restrictions),
              ],
              if (existing != null && widget.editingSession == null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey('park-overwrite-warning'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: Color(0xFFD97706),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr.s('parkOverwriteWarn', {'addr': existingAddr}),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _streetController,
                decoration: InputDecoration(
                  labelText: tr.s('streetRefLabel'),
                  prefixIcon: const Icon(Icons.place_outlined, size: 18),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteController,
                autofocus: widget.promptNote,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: tr.s('optionalNoteLabel'),
                  helperText: widget.promptNote
                      ? switch (widget.lang) {
                          AppLang.en => 'Add a quick note (e.g. floor, corner, reference).',
                          AppLang.pt => 'Adicione uma nota rápida (ex.: andar, esquina, referência).',
                          AppLang.es => 'Anotá una referencia rápida (piso, esquina o cochera).',
                        }
                      : null,
                  prefixIcon: const Icon(Icons.edit_note_rounded, size: 18),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _useFixedEnd
                    ? tr.s('stayUntilSummary', {
                        'when': fmtArtShort(
                          endMs,
                          referenceMs: widget.liveNowMs,
                          lang: widget.lang.code,
                        ),
                        'dur': fmtDuration(stayDurationMins),
                      })
                    : '${tr.s('estimatedStayHours', {'hours': _stayHours})} (${tr.s('stayEndsAtSuffix', {'when': fmtArtHM(endMs)})})',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final h in _stayChoices)
                    ChoiceChip(
                      label: Text('$h h'),
                      selected: !_useFixedEnd && _stayHours == h,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() {
                        _useFixedEnd = false;
                        _stayHours = h;
                      }),
                    ),
                ],
              ),
              if (blinkayCost != null && ev.paidMins > 0) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    widget.draft.rule == RuleCode.meteredProgressive
                        ? tr.s('blinkayProgEstimate', {
                            'dur': fmtDuration(ev.paidMins),
                            'amount': formatArsInt(blinkayCost.progresiva),
                            'steps': blinkayCost.progresivaSteps,
                          })
                        : tr.s('blinkaySimpleEstimate', {
                            'dur': fmtDuration(ev.paidMins),
                            'amount': formatArsInt(blinkayCost.simple),
                          }),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _remEnabled,
                onChanged: (v) => setState(() => _remEnabled = v),
                title: Text(
                  tr.s('nativeAlarmSwitchTitle'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  alarmSubtitle,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: customAlarmInvalid
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (hasLaterRuleChange)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    tr.s('ruleChangeLaterHint', {
                      'when': fmtArtShort(
                        ev.nextChangeMs!,
                        referenceMs: widget.liveNowMs,
                        lang: widget.lang.code,
                      ),
                    }),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (alarmTarget?.ruleChangeEarlierMs != null)
                Container(
                  key: const ValueKey('rule-change-earlier-warn'),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    tr.s('ruleChangeEarlierWarn', {
                      'when': fmtArtShort(
                        alarmTarget!.ruleChangeEarlierMs!,
                        referenceMs: widget.liveNowMs,
                        lang: widget.lang.code,
                      ),
                    }),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (_remEnabled &&
                  _alarmMode != ParkingAlarmMode.customExactTime) ...[
                Text(
                  tr.s('remindBeforeMin', {'min': _remLeadMin}),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in _leadChoices)
                      ChoiceChip(
                        label: Text('$m min'),
                        selected: _remLeadMin == m,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _remLeadMin = m),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              // Advanced configuration (calendar / fixed departure / exact alarm time)
              Material(
                color: theme.colorScheme.surfaceContainerLow,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: (_useFixedEnd || _alarmMode != ParkingAlarmMode.auto)
                        ? theme.colorScheme.primary.withValues(alpha: 0.5)
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      key: const ValueKey('park-advanced-schedule-toggle'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(
                        () => _advancedExpanded = !_advancedExpanded,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.calendar_month_rounded,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr.s('advancedScheduleTitle'),
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    tr.s('advancedScheduleSub'),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              _advancedExpanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_advancedExpanded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Divider(height: 12),
                            SwitchListTile.adaptive(
                              key: const ValueKey('fixed-stay-end-switch'),
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              value: _useFixedEnd,
                              onChanged: (v) => setState(() {
                                _useFixedEnd = v;
                                if (v && _fixedEndMs <= widget.startMs) {
                                  _fixedEndMs = _roundToNext15Min(
                                    widget.startMs + _stayHours * 3600000,
                                  );
                                }
                              }),
                              title: Text(
                                tr.s('fixedStayEndSwitch'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                tr.s('fixedStayEndSub'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (_useFixedEnd) ...[
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      key: const ValueKey('departure-date-btn'),
                                      onPressed: () =>
                                          _pickArtDate(forDeparture: true),
                                      icon: const Icon(
                                        Icons.event_outlined,
                                        size: 16,
                                      ),
                                      label: Text(
                                        '${tr.s('departureDateLabel')}: ${fmtArtDayTag(_fixedEndMs, lang: widget.lang.code)}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      key: const ValueKey('departure-time-btn'),
                                      onPressed: () =>
                                          _pickArtTime(forDeparture: true),
                                      icon: const Icon(
                                        Icons.schedule_rounded,
                                        size: 16,
                                      ),
                                      label: Text(
                                        '${depParts.hour.toString().padLeft(2, '0')}:${depParts.minute.toString().padLeft(2, '0')} ART',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final preset in const [
                                    (17, 0, '17:00', 0),
                                    (18, 0, '18:00', 0),
                                    (20, 0, '20:00', 0),
                                    (22, 0, '22:00', 0),
                                    (8, 0, '08:00 +1d', 1),
                                  ])
                                    ActionChip(
                                      label: Text(preset.$3),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          _applyQuickDeparturePreset(
                                        preset.$1,
                                        preset.$2,
                                        addDays: preset.$4,
                                      ),
                                    ),
                                ],
                              ),
                              if (fixedEndInvalid)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    tr.s('customTimeMustBeFuture'),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                                ),
                            ],
                            if (_remEnabled) ...[
                              const SizedBox(height: 8),
                              Text(
                                tr.s('alarmModeLabel'),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  ChoiceChip(
                                    key: const ValueKey('alarm-mode-auto-chip'),
                                    label: Text(tr.s('alarmModeAuto')),
                                    selected:
                                        _alarmMode == ParkingAlarmMode.auto,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) => setState(
                                      () => _alarmMode = ParkingAlarmMode.auto,
                                    ),
                                  ),
                                  ChoiceChip(
                                    key: const ValueKey('alarm-mode-rule-chip'),
                                    label: Text(tr.s('alarmModeRuleChange')),
                                    selected: _alarmMode ==
                                        ParkingAlarmMode.ruleChangeOnly,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) => setState(
                                      () => _alarmMode =
                                          ParkingAlarmMode.ruleChangeOnly,
                                    ),
                                  ),
                                  ChoiceChip(
                                    key: const ValueKey(
                                      'alarm-mode-custom-chip',
                                    ),
                                    label: Text(tr.s('alarmModeCustomTime')),
                                    selected: _alarmMode ==
                                        ParkingAlarmMode.customExactTime,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) => setState(() {
                                      _alarmMode =
                                          ParkingAlarmMode.customExactTime;
                                      if (_customAlarmMs <= widget.liveNowMs) {
                                        _customAlarmMs = _roundToNext15Min(
                                          widget.liveNowMs + 30 * 60000,
                                        );
                                      }
                                    }),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                switch (_alarmMode) {
                                  ParkingAlarmMode.auto =>
                                    tr.s('alarmModeAutoHint'),
                                  ParkingAlarmMode.ruleChangeOnly =>
                                    tr.s('alarmModeRuleChangeHint'),
                                  ParkingAlarmMode.customExactTime =>
                                    tr.s('alarmModeCustomTimeHint'),
                                },
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (_alarmMode ==
                                  ParkingAlarmMode.customExactTime) ...[
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        key: const ValueKey(
                                          'custom-alarm-date-btn',
                                        ),
                                        onPressed: () =>
                                            _pickArtDate(forDeparture: false),
                                        icon: const Icon(
                                          Icons.event_outlined,
                                          size: 16,
                                        ),
                                        label: Text(
                                          '${tr.s('customAlarmDateLabel')}: ${fmtArtDayTag(_customAlarmMs, lang: widget.lang.code)}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        key: const ValueKey(
                                          'custom-alarm-time-btn',
                                        ),
                                        onPressed: () =>
                                            _pickArtTime(forDeparture: false),
                                        icon: const Icon(
                                          Icons.alarm_rounded,
                                          size: 16,
                                        ),
                                        label: Text(
                                          '${customParts.hour.toString().padLeft(2, '0')}:${customParts.minute.toString().padLeft(2, '0')} ART',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _showOngoing,
                onChanged: (v) => setState(() => _showOngoing = v),
                title: Text(tr.s('ongoingNotifTitle')),
                subtitle: Text(tr.s('ongoingNotifSub')),
              ),
              const SizedBox(height: 4),
              Text(
                tr.s('parkDisclaimerShort'),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const ValueKey('confirm-park-here-btn'),
                onPressed: (customAlarmInvalid || fixedEndInvalid)
                    ? null
                    : () {
                        Navigator.of(context).pop(
                          ParkHereSubmission(
                            session: _buildSession(ev),
                            showOngoingNotification: _showOngoing,
                          ),
                        );
                      },
                icon: const Icon(Icons.check_rounded),
                label: Text(
                  widget.editingSession != null
                      ? tr.s('saveAlarmChangesBtn')
                      : (_remEnabled
                          ? tr.s('saveCarAndAlarmBtn')
                          : tr.s('saveCarOnlyBtn')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRestrictionHeaderBanner(
    ThemeData theme,
    ParkingStrings tr,
    ParkRestrictionAssessment assessment,
  ) {
    final isProhibited =
        assessment.severity == ParkRestrictionSeverity.prohibited;
    final accent =
        isProhibited ? const Color(0xFFDC2626) : const Color(0xFFD97706);
    final bg = accent.withValues(alpha: 0.13);
    final border = accent.withValues(alpha: 0.55);

    return Container(
      key: const ValueKey('park-restriction-header-warning'),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border, width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  tr.s(
                    isProhibited
                        ? 'parkRestrictionHeaderTitle'
                        : 'parkRestrictionCautionTitle',
                  ),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (assessment.reasons.isNotEmpty) ...[
            const SizedBox(height: 5),
            for (final reason in assessment.reasons)
              Padding(
                padding: const EdgeInsets.only(left: 25, bottom: 2),
                child: Text(
                  '• $reason',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
          ],
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 25),
            child: Text(
              tr.s('parkRestrictionOrientativeNote'),
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10.5,
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
