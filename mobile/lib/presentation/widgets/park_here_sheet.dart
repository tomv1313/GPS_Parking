import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../domain/parking_rules.dart';
import '../../services/parking_alarm_service.dart';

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
}

class ParkHereSubmission {
  const ParkHereSubmission({
    required this.session,
    required this.showOngoingNotification,
  });

  final ParkingSession session;
  final bool showOngoingNotification;
}

/// Bottom sheet to confirm "Estacioné acá", add an optional note, choose stay
/// duration and reminder lead time, and schedule a native Android AlarmManager alert.
/// Fully localized in ES / EN / PT.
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
  bool _showOngoing = true;

  @override
  void initState() {
    super.initState();
    final formattedAddr =
        formatCabaAddress(widget.draft.street, widget.draft.altura);
    _streetController = TextEditingController(
      text: formattedAddr.isNotEmpty
          ? formattedAddr
          : formatCoordinates(
              widget.draft.lat,
              widget.draft.lng,
              format: widget.coordinateFormat,
            ),
    );
    _noteController = TextEditingController();
    _stayHours = widget.initialStayHours.clamp(1, 24);
    _remEnabled = widget.initialReminderEnabled;
    _remLeadMin = widget.initialReminderLeadMin.clamp(5, 720);
  }

  @override
  void dispose() {
    _streetController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  ParkingSession _buildSession(VeredaEvaluation ev) {
    final isMetered = widget.draft.rule == RuleCode.meteredSimple ||
        widget.draft.rule == RuleCode.meteredProgressive;
    final blinkayAddr = isMetered
        ? normalizeStreetForBlinkay(widget.draft.street, widget.draft.altura)
        : '';
    final streetText = _streetController.text.trim();
    final useRawStreet = widget.draft.street.isNotEmpty &&
        streetText ==
            formatCabaAddress(widget.draft.street, widget.draft.altura);

    return ParkingSession(
      id: 'local_${widget.liveNowMs}',
      ownerId: 'local',
      lat: widget.draft.lat,
      lng: widget.draft.lng,
      street: useRawStreet ? widget.draft.street : streetText,
      altura: useRawStreet ? widget.draft.altura : '',
      lado: widget.draft.lado,
      barrio: widget.draft.barrio,
      rule: widget.draft.rule,
      tarifa: widget.draft.tarifa,
      blinkayAddress: blinkayAddr,
      parkedAtMs: widget.startMs,
      stayHours: _stayHours.toDouble(),
      reminderEnabled: _remEnabled,
      reminderLeadMin: _remLeadMin,
      nextChangeMs: ev.nextChangeMs ?? 0,
      note: _noteController.text.trim(),
      active: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(widget.lang);
    final ev = evaluateVeredaWindow(
      widget.draft.rule,
      widget.startMs,
      _stayHours,
      widget.holidays,
      referenceMs: widget.liveNowMs,
      conv: widget.draft.conv,
    );
    final previewSession = _buildSession(ev);
    final alarmTarget = computeSessionAlarmTarget(
      previewSession,
      nowMs: widget.liveNowMs,
    );
    final isMetered = widget.draft.rule == RuleCode.meteredSimple ||
        widget.draft.rule == RuleCode.meteredProgressive;
    final blinkayCost = isMetered ? calcBlinkayCost(ev.paidMins) : null;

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
                    Icons.directions_car_filled_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.s('parkHereTitle'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          widget.draft.barrio.isNotEmpty
                              ? '${formatCabaBarrio(widget.draft.barrio)} · ${tr.s('startArtLabel', {'time': fmtArtHM(widget.startMs)})}'
                              : tr.s('startArtLabel', {'time': fmtArtHM(widget.startMs)}),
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
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: tr.s('optionalNoteLabel'),
                  prefixIcon: const Icon(Icons.edit_note_rounded, size: 18),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr.s('estimatedStayHours', {'hours': _stayHours}),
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
                      selected: _stayHours == h,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _stayHours = h),
                    ),
                ],
              ),
              if (blinkayCost != null && ev.paidMins > 0) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                  alarmTarget != null
                      ? tr.s('alarmPreviewSub', {
                          'trigger': fmtArtShort(
                            alarmTarget.triggerAtMs,
                            referenceMs: widget.liveNowMs,
                          ),
                          'kind': alarmTarget.isRuleChange
                              ? tr.s('ruleChangeKind')
                              : tr.s('stayEndKind'),
                          'eventTime': fmtArtHM(alarmTarget.eventAtMs),
                        })
                      : tr.s('alarmFallbackSub'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (_remEnabled) ...[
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
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _showOngoing,
                onChanged: (v) => setState(() => _showOngoing = v),
                title: Text(tr.s('ongoingNotifTitle')),
                subtitle: Text(tr.s('ongoingNotifSub')),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('confirm-park-here-btn'),
                onPressed: () {
                  Navigator.of(context).pop(
                    ParkHereSubmission(
                      session: _buildSession(ev),
                      showOngoingNotification: _showOngoing,
                    ),
                  );
                },
                icon: const Icon(Icons.check_rounded),
                label: Text(
                  _remEnabled
                      ? tr.s('saveCarAndAlarmBtn')
                      : tr.s('saveCarOnlyBtn'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
