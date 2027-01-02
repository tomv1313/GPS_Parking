import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../domain/parking_rules.dart';
import '../../services/parking_alarm_service.dart';
import 'street_inspect_bar.dart';

/// Persistent banner displayed while the user has an active parked car session,
/// offering quick actions: "Ir a mi auto", walking navigation, Blinkay,
/// expandable street inspection (Street View / Mapillary / KartaView / Satellite /
/// Mapa BA), cloud sync, and "Ya salí" — 100% localized in ES / EN / PT.
class ActiveSessionBanner extends StatefulWidget {
  const ActiveSessionBanner({
    super.key,
    required this.session,
    required this.nowMs,
    required this.onCenterOnCar,
    required this.onNavigateWalking,
    required this.onFinishSession,
    this.onEditSession,
    this.onOpenBlinkay,
    this.onOpenExternalUrl,
    this.isSyncedToCloud = false,
    this.onSyncToCloud,
    this.compact = false,
    this.lang = AppLang.es,
    this.coordinateFormat = CoordinateFormat.decimal,
  });

  final ParkingSession session;
  final int nowMs;
  final VoidCallback onCenterOnCar;
  final VoidCallback onNavigateWalking;
  final VoidCallback onFinishSession;
  final VoidCallback? onEditSession;
  final VoidCallback? onOpenBlinkay;
  final void Function(String url, String label)? onOpenExternalUrl;
  final bool isSyncedToCloud;
  final VoidCallback? onSyncToCloud;
  final bool compact;
  final AppLang lang;
  final CoordinateFormat coordinateFormat;

  @override
  State<ActiveSessionBanner> createState() => _ActiveSessionBannerState();
}

class _ActiveSessionBannerState extends State<ActiveSessionBanner> {
  bool _showInspect = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tr = ParkingStrings(widget.lang);
    final session = widget.session;
    final nowMs = widget.nowMs;
    final addr = formatCabaAddress(session.street, session.altura);
    final titleAddr = addr.isNotEmpty
        ? addr
        : (session.barrio.isNotEmpty
            ? formatCabaBarrio(session.barrio)
            : tr.s('parkedCarLabel'));

    final elapsedMin = ((nowMs - session.parkedAtMs) / 60000).floor();
    final target = computeSessionAlarmTarget(session, nowMs: nowMs);
    final isMetered = session.rule == RuleCode.meteredSimple ||
        session.rule == RuleCode.meteredProgressive;

    final String timingSummary;
    if (target != null && target.isCustomTime) {
      final triggerText = fmtArtShort(
        target.triggerAtMs,
        referenceMs: nowMs,
        lang: widget.lang.code,
      );
      timingSummary = target.eventAtMs > target.triggerAtMs
          ? '${tr.s('customAlarmPreview', {'trigger': triggerText})} · ${tr.s('stayEndsAtSuffix', {'when': fmtArtHM(target.eventAtMs)})}'
          : tr.s('customAlarmPreview', {'trigger': triggerText});
    } else if (target != null) {
      final minsToEvent = ((target.eventAtMs - nowMs) / 60000).round();
      final eventText = target.isRuleChange
          ? (isMetered ? tr.s('blinkayStarts') : tr.s('ruleChange'))
          : tr.s('stayEnds');
      timingSummary = tr.s('alarmTimingSummary', {
        'event': eventText,
        'eventTime': fmtArtHM(target.eventAtMs),
        'inDur': fmtDuration(minsToEvent),
        'alarmTime': fmtArtHM(target.triggerAtMs),
      });
    } else if (elapsedMin >= 0) {
      timingSummary = tr.s('parkedSince', {
        'time': fmtArtHM(session.parkedAtMs),
        'elapsed': fmtDuration(elapsedMin),
      });
    } else {
      timingSummary = tr.s('plannedAt', {
        'when': fmtArtShort(
          session.parkedAtMs,
          referenceMs: nowMs,
          lang: widget.lang.code,
        ),
      });
    }

    if (widget.compact) {
      return Card(
        key: const ValueKey('active-session-banner'),
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        elevation: 4,
        color: isDark ? const Color(0xF50F172A) : const Color(0xFAFFFFFF),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFFF0080), width: 1.4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              const Icon(
                Icons.directions_car_filled_rounded,
                size: 16,
                color: Color(0xFFFF0080),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr.s('parkedCompactBanner', {'addr': titleAddr}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      timingSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (widget.onEditSession != null)
                IconButton(
                  key: const ValueKey('edit-session-btn'),
                  onPressed: widget.onEditSession,
                  tooltip: tr.s('editAlarmBtn'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.edit_notifications_outlined, size: 18),
                ),
              IconButton(
                key: const ValueKey('walk-to-car-compact-btn'),
                onPressed: widget.onNavigateWalking,
                tooltip: tr.s('routeWalkToCarBtn'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: const Icon(
                  Icons.directions_walk_rounded,
                  size: 18,
                  color: Color(0xFFFF0080),
                ),
              ),
              TextButton(
                onPressed: widget.onCenterOnCar,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(tr.s('viewAction')),
              ),
              TextButton(
                key: const ValueKey('finish-session-btn'),
                onPressed: widget.onFinishSession,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: theme.colorScheme.error,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(tr.s('iLeftBtn')),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      key: const ValueKey('active-session-banner'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      elevation: 6,
      color: isDark ? const Color(0xF50F172A) : const Color(0xFAFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFFF0080), width: 1.6),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF0080).withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.directions_car_filled_rounded,
                    size: 16,
                    color: Color(0xFFFF0080),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${tr.s('parkedCarLabel')} · $titleAddr',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            widget.isSyncedToCloud
                                ? Icons.cloud_done_rounded
                                : Icons.phone_android_rounded,
                            size: 14,
                            color: widget.isSyncedToCloud
                                ? const Color(0xFF10B981)
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                      Text(
                        timingSummary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (session.note.isNotEmpty)
                        Text(
                          '${tr.s('noteLabel')}: ${session.note}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: widget.onCenterOnCar,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: const Icon(Icons.place_rounded, size: 15),
                    label: Text(tr.s('goToCarBtn')),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    key: const ValueKey('walk-to-car-btn'),
                    onPressed: widget.onNavigateWalking,
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      foregroundColor: const Color(0xFFFF0080),
                      side: const BorderSide(color: Color(0x88FF0080)),
                    ),
                    icon: const Icon(Icons.directions_walk_rounded, size: 15),
                    label: Text(tr.s('walkBtn')),
                  ),
                  if (widget.onEditSession != null) ...[
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      key: const ValueKey('edit-session-btn'),
                      onPressed: widget.onEditSession,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(
                        Icons.edit_notifications_outlined,
                        size: 15,
                      ),
                      label: Text(tr.s('editAlarmBtn')),
                    ),
                  ],
                  if (isMetered && widget.onOpenBlinkay != null) ...[
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: widget.onOpenBlinkay,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.payments_outlined, size: 15),
                      label: const Text('Blinkay'),
                    ),
                  ],
                  if (widget.onOpenExternalUrl != null) ...[
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      key: const ValueKey('session-inspect-toggle-btn'),
                      onPressed: () =>
                          setState(() => _showInspect = !_showInspect),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: Icon(
                        _showInspect
                            ? Icons.visibility_off_outlined
                            : Icons.streetview_rounded,
                        size: 15,
                      ),
                      label: Text(
                        _showInspect
                            ? tr.s('hideStreetBtn')
                            : tr.s('seeStreetBtn'),
                      ),
                    ),
                  ],
                  if (!widget.isSyncedToCloud &&
                      widget.onSyncToCloud != null) ...[
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      key: const ValueKey('sync-session-cloud-btn'),
                      onPressed: widget.onSyncToCloud,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 15),
                      label: Text(tr.s('saveToCloudBtn')),
                    ),
                  ],
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    key: const ValueKey('finish-session-btn'),
                    onPressed: widget.onFinishSession,
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: theme.colorScheme.error,
                      side: BorderSide(
                        color: theme.colorScheme.error.withValues(alpha: 0.6),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 15,
                    ),
                    label: Text(tr.s('iLeftBtn')),
                  ),
                ],
              ),
            ),
            if (_showInspect && widget.onOpenExternalUrl != null)
              StreetInspectBar(
                lat: session.lat,
                lng: session.lng,
                address: titleAddr,
                caption: tr.s('parkedCarInspectCaption'),
                showDirections: false,
                onOpenExternalUrl: widget.onOpenExternalUrl!,
                lang: widget.lang,
                coordinateFormat: widget.coordinateFormat,
              ),
          ],
        ),
      ),
    );
  }
}
