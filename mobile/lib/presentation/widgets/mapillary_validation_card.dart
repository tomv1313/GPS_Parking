import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../domain/models/parking_models.dart';
import '../../services/parking_cloud_service.dart';

/// Admin-only back-office moderation card mirroring `src/components/MapillaryValidationCard.tsx`.
///
/// Compliance guardrails:
/// - Rendered strictly for the signed-in admin account on community `SignReport` cards.
/// - Invokes server-side `POST /api/admin/validate-mapillary` and
///   `DELETE /api/admin/reports/:id` on demand only (Mapillary ToS § 5 & § 12(i)).
/// - Always shows mandatory visible Mapillary attribution (`CC BY-SA 4.0`, ToS § 11).
/// - Never embeds `ADMIN_API_KEY` or `MAPILLARY_ACCESS_TOKEN`.
class MapillaryValidationCard extends StatefulWidget {
  const MapillaryValidationCard({
    super.key,
    required this.report,
    required this.onValidate,
    required this.onAdminDelete,
    required this.onOpenExternalUrl,
    this.initialAdminKey,
    this.onSaveAdminKey,
    this.lang = AppLang.es,
  });

  final SignReport report;
  final Future<MapillaryValidationResult> Function(
    SignReport report, {
    required bool bypassCache,
    String? adminApiKey,
  }) onValidate;
  final Future<void> Function(
    SignReport report, {
    String? adminApiKey,
  }) onAdminDelete;
  final void Function(String url, String label) onOpenExternalUrl;
  final String? initialAdminKey;
  final Future<void> Function(String? key)? onSaveAdminKey;
  final AppLang lang;

  @override
  State<MapillaryValidationCard> createState() =>
      _MapillaryValidationCardState();
}

class _MapillaryValidationCardState extends State<MapillaryValidationCard> {
  bool _loading = false;
  bool _deleting = false;
  String? _error;
  MapillaryValidationResult? _result;
  bool _showKeyInput = false;
  late final TextEditingController _adminKeyController;

  @override
  void initState() {
    super.initState();
    _adminKeyController =
        TextEditingController(text: widget.initialAdminKey ?? '');
  }

  @override
  void didUpdateWidget(covariant MapillaryValidationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report.id != widget.report.id) {
      _result = null;
      _error = null;
      _loading = false;
      _deleting = false;
    }
  }

  @override
  void dispose() {
    _adminKeyController.dispose();
    super.dispose();
  }

  String? get _activeAdminKey {
    final trimmed = _adminKeyController.text.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _runValidation({required bool bypassCache}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.onValidate(
        widget.report,
        bypassCache: bypassCache,
        adminApiKey: _activeAdminKey,
      );
      if (!mounted) return;
      setState(() => _result = res);
    } on ParkingCloudException catch (err) {
      if (!mounted) return;
      setState(() => _error = err.message);
    } catch (err) {
      if (!mounted) return;
      setState(
        () => _error = err.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _handleDelete(ParkingStrings tr) async {
    if (_deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr.s('adminDeleteConfirmTitle')),
        content: Text(
          tr.s('adminDeleteConfirmBody', {
            'category': localizeReportCategory(widget.report.category, widget.lang),
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr.s('cancel')),
          ),
          FilledButton(
            key: const ValueKey('admin-delete-confirm-btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr.s('remove')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await widget.onAdminDelete(
        widget.report,
        adminApiKey: _activeAdminKey,
      );
    } on ParkingCloudException catch (err) {
      if (!mounted) return;
      setState(() => _error = err.message);
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = err.toString());
    } finally {
      if (mounted) {
        setState(() => _deleting = false);
      }
    }
  }

  ({Color color, String label}) _verdictStyle(
    MapillaryValidationVerdict verdict,
    ParkingStrings tr,
  ) {
    return switch (verdict) {
      MapillaryValidationVerdict.corroborated => (
          color: const Color(0xFF16A34A),
          label: tr.s('verdictCorroborated'),
        ),
      MapillaryValidationVerdict.conflictPostReport => (
          color: const Color(0xFFDC2626),
          label: tr.s('verdictConflictPost'),
        ),
      MapillaryValidationVerdict.manualReviewPostReport => (
          color: const Color(0xFF2563EB),
          label: tr.s('verdictManualReviewPost'),
        ),
      MapillaryValidationVerdict.staleImageryDoNotReject => (
          color: const Color(0xFFD97706),
          label: tr.s('verdictStalePre'),
        ),
      MapillaryValidationVerdict.noCoverage => (
          color: const Color(0xFFD97706),
          label: tr.s('verdictNoCoverage'),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tr = ParkingStrings(widget.lang);
    final result = _result;
    final badge = result != null ? _verdictStyle(result.verdict, tr) : null;

    return Container(
      key: const ValueKey('mapillary-validation-card'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1E293B).withValues(alpha: 0.7)
            : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 15,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  tr.s('adminMapillaryTitle'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('admin-key-toggle-btn'),
                tooltip: tr.s('adminKeyTooltip'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 28, height: 28),
                onPressed: () =>
                    setState(() => _showKeyInput = !_showKeyInput),
                icon: Icon(
                  _activeAdminKey != null
                      ? Icons.key_rounded
                      : Icons.key_outlined,
                  size: 16,
                  color: _activeAdminKey != null
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilledButton.icon(
                key: const ValueKey('admin-validate-mapillary-btn'),
                onPressed: _loading
                    ? null
                    : () => _runValidation(bypassCache: result != null),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: _loading
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        result != null
                            ? Icons.refresh_rounded
                            : Icons.photo_camera_outlined,
                        size: 14,
                      ),
                label: Text(
                  _loading
                      ? tr.s('validatingMapillary')
                      : (result != null
                          ? tr.s('revalidateBtn')
                          : tr.s('validateMapillaryBtn')),
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('admin-delete-report-btn'),
                onPressed: _deleting ? null : () => _handleDelete(tr),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: theme.colorScheme.error,
                  side: BorderSide(
                    color: theme.colorScheme.error.withValues(alpha: 0.6),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 14),
                label: Text(_deleting ? '…' : tr.s('remove')),
              ),
            ],
          ),
          if (_showKeyInput) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('admin-runtime-key-field'),
                    controller: _adminKeyController,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      labelText: tr.s('adminKeyLabel'),
                      hintText: tr.s('adminKeyHint'),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: () async {
                    await widget.onSaveAdminKey?.call(_activeAdminKey);
                    if (mounted) {
                      setState(() => _showKeyInput = false);
                    }
                  },
                  child: Text(tr.s('save')),
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              key: const ValueKey('admin-mapillary-error'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (result != null && badge != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  key: const ValueKey('admin-mapillary-verdict'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: badge.color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: badge.color.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    badge.label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: badge.color,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  tr.s('mapillaryDatesSummary', {
                    'reportDate': result.reportDate ?? tr.s('noDate'),
                    'newestPhoto': result.newestImageDate ?? tr.s('none'),
                    'cached': result.cached ? tr.s('cachedTag') : '',
                  }),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (result.explanation.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                result.explanation,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
              ),
            ],
            if (result.matchingSigns.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${tr.s('detectedSignsLabel')} ',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextSpan(
                      text: result.matchingSigns
                          .take(3)
                          .map(
                            (s) =>
                                '${s.objectValue} (${s.distanceMeters} m${s.lastSeenDate != null && s.lastSeenDate!.isNotEmpty ? ', ${s.lastSeenDate}' : ''})',
                          )
                          .join(' · '),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (result.conflictingSigns.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${tr.s('opposingSignsLabel')} ',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.error,
                      ),
                    ),
                    TextSpan(
                      text: result.conflictingSigns
                          .take(3)
                          .map(
                            (s) =>
                                '${s.objectValue} (${s.distanceMeters} m${s.lastSeenDate != null && s.lastSeenDate!.isNotEmpty ? ', ${s.lastSeenDate}' : ''})',
                          )
                          .join(' · '),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (result.images.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 108,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: result.images.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final img = result.images[idx];
                    final relTag = img.relationToReport == 'post_report'
                        ? ' ✓post'
                        : (img.relationToReport == 'pre_report'
                            ? ' ⚠pre'
                            : '');
                    return SizedBox(
                      width: 136,
                      child: Material(
                        color: theme.colorScheme.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: BorderSide(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: img.viewerUrl.isNotEmpty
                              ? () => widget.onOpenExternalUrl(
                                    img.viewerUrl,
                                    'Mapillary',
                                  )
                              : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: img.thumbUrl.isNotEmpty
                                    ? Image.network(
                                        img.thumbUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => Container(
                                          color: theme.colorScheme
                                              .surfaceContainerHighest,
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            Icons.photo_camera_outlined,
                                            size: 22,
                                          ),
                                        ),
                                      )
                                    : Container(
                                        color: theme.colorScheme
                                            .surfaceContainerHighest,
                                        alignment: Alignment.center,
                                        child: const Icon(
                                          Icons.photo_camera_outlined,
                                          size: 22,
                                        ),
                                      ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${img.capturedDate ?? 's/f'} · ${img.distanceMeters}m$relTag',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(fontSize: 10),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.open_in_new_rounded,
                                      size: 11,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    result.attribution.text,
                    key: const ValueKey('admin-mapillary-attribution'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () => widget.onOpenExternalUrl(
                    result.attribution.url,
                    'Mapillary',
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Mapillary',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.open_in_new_rounded,
                        size: 11,
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
