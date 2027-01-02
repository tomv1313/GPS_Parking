import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../data/preferences_repository.dart';
import '../../domain/parking_rules.dart';
import '../../services/parking_cloud_service.dart';
import '../map/parking_map_style.dart';
import 'mapillary_validation_card.dart';
import 'street_inspect_bar.dart';

/// Expandable/maximizable floating card shown when a map feature or arbitrary
/// map point is tapped/long-pressed.
/// Supports switching between overlapping features, quick actions
/// ("Estacioné acá", Blinkay, Google Maps, `StreetInspectBar` with Street View /
/// Mapillary / KartaView / Satellite / Mapa BA), Resident MiBA 300 m badge,
/// vehicle profile tips, community report voting/deletion, admin-only Mapillary
/// validation/deletion, and 100% ES/EN/PT localization.
class SelectionSummaryCard extends StatefulWidget {
  const SelectionSummaryCard({
    super.key,
    required this.feature,
    required this.nowMs,
    required this.stayHours,
    required this.holidays,
    required this.onClose,
    this.referenceMs,
    this.regimeSnapshot,
    this.overlappingFeatures = const [],
    this.selectedIndex = 0,
    this.onSelectIndex,
    this.onExpandedChanged,
    this.onParkHere,
    this.onParkAtPoint,
    this.onReportAtPoint,
    this.onCalculateRoute,
    this.routeLoading = false,
    this.onOpenBlinkay,
    this.onOpenExternalUrl,
    this.currentUserUid,
    this.isAdminUser = false,
    this.initialAdminKey,
    this.onSaveAdminKey,
    this.reportVoteSummary,
    this.onVoteReport,
    this.onDeleteReport,
    this.onValidateReportMapillary,
    this.onAdminDeleteReport,
    this.lang = AppLang.es,
    this.coordinateFormat = CoordinateFormat.decimal,
    this.vehicleProfile = VehicleProfile.car,
    this.applyVehicleProfileToMap = true,
    this.preferFreeOverMetered = false,
    this.avoidNightCrimeZones = false,
    this.blinkayBudgetAlertEnabled = false,
    this.blinkayMaxBudgetArs = 3000,
    this.preferredNavApp = PreferredNavApp.ask,
    this.residentMibaDistanceMeters,
  });

  final SelectedFeature feature;
  final int nowMs;
  final int? referenceMs;
  final num stayHours;
  final Map<String, String> holidays;
  final ParkingRegimeSnapshot? regimeSnapshot;
  final VoidCallback onClose;
  final List<SelectedFeature> overlappingFeatures;
  final int selectedIndex;
  final ValueChanged<int>? onSelectIndex;
  final ValueChanged<bool>? onExpandedChanged;
  final ValueChanged<SelectedVereda>? onParkHere;
  final ValueChanged<SelectedPoint>? onParkAtPoint;
  final ValueChanged<SelectedPoint>? onReportAtPoint;
  final void Function(LngLat target, String label)? onCalculateRoute;
  final bool routeLoading;
  final void Function(String normalizedAddress, String rawLabel)? onOpenBlinkay;
  final void Function(String url, String label)? onOpenExternalUrl;
  final String? currentUserUid;
  final bool isAdminUser;
  final String? initialAdminKey;
  final Future<void> Function(String? key)? onSaveAdminKey;
  final ReportVoteSummary? reportVoteSummary;
  final void Function(SignReport report, SignReportVoteKind vote)? onVoteReport;
  final void Function(SignReport report)? onDeleteReport;
  final Future<MapillaryValidationResult> Function(
    SignReport report, {
    required bool bypassCache,
    String? adminApiKey,
  })? onValidateReportMapillary;
  final Future<void> Function(
    SignReport report, {
    String? adminApiKey,
  })? onAdminDeleteReport;
  final AppLang lang;
  final CoordinateFormat coordinateFormat;
  final VehicleProfile vehicleProfile;
  final bool applyVehicleProfileToMap;
  final bool preferFreeOverMetered;
  final bool avoidNightCrimeZones;
  final bool blinkayBudgetAlertEnabled;
  final int blinkayMaxBudgetArs;
  final PreferredNavApp preferredNavApp;
  final double? residentMibaDistanceMeters;

  @override
  State<SelectionSummaryCard> createState() => _SelectionSummaryCardState();
}

class _SelectionSummaryCardState extends State<SelectionSummaryCard> {
  bool _expanded = false;

  void _toggleExpanded() {
    setState(() => _expanded = !_expanded);
    widget.onExpandedChanged?.call(_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxCardHeight = _expanded
        ? math.max(320.0, screenHeight * 0.70)
        : math.min(290.0, screenHeight * 0.40);

    final hasMultiple = widget.overlappingFeatures.length > 1;
    final showMlyAttr = widget.feature is SelectedMapillarySign ||
        (widget.feature is SelectedDriveway &&
            (widget.feature as SelectedDriveway).props.src == 'mly') ||
        (widget.feature is SelectedReserva5m &&
            (widget.feature as SelectedReserva5m).props.src == 'mly');

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      elevation: 8,
      color: isDark ? const Color(0xF70F172A) : const Color(0xFCFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxCardHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Subtle handle bar (tappable to expand/collapse)
            InkWell(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
              onTap: _toggleExpanded,
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 2),
                child: Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF475569)
                          : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),

            if (hasMultiple)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: SizedBox(
                  height: 30,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.overlappingFeatures.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, idx) {
                      final f = widget.overlappingFeatures[idx];
                      final isSelected = idx == widget.selectedIndex;
                      return ChoiceChip(
                        label: Text(
                          _shortLayerTag(f, widget.lang),
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        selected: isSelected,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        onSelected: (_) => widget.onSelectIndex?.call(idx),
                      );
                    },
                  ),
                ),
              ),

            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 4, 10, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildContent(context, theme),
                    if (widget.onOpenExternalUrl != null)
                      StreetInspectBar(
                        lat: widget.feature.lngLat.lat,
                        lng: widget.feature.lngLat.lng,
                        address: _inspectAddressFor(widget.feature),
                        showMapillaryAttribution: showMlyAttr,
                        preferredNavApp: widget.preferredNavApp,
                        onCalculateRoute: widget.onCalculateRoute == null
                            ? null
                            : () => widget.onCalculateRoute!(
                                  widget.feature.lngLat,
                                  _routeDestinationLabel(
                                    widget.feature,
                                    widget.lang,
                                  ),
                                ),
                        routeLoading: widget.routeLoading,
                        onOpenExternalUrl: widget.onOpenExternalUrl!,
                        lang: widget.lang,
                        coordinateFormat: widget.coordinateFormat,
                      )
                    else
                      _CoordsFooter(
                        lngLat: widget.feature.lngLat,
                        lang: widget.lang,
                        coordinateFormat: widget.coordinateFormat,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, ThemeData theme) {
    final feature = widget.feature;
    final tr = ParkingStrings(widget.lang);
    switch (feature) {
      case SelectedVereda(:final props, :final contextAlerts):
        final refMs = widget.referenceMs ?? widget.nowMs;
        final ev = evaluateVeredaWindow(
          props.rule,
          widget.nowMs,
          widget.stayHours,
          widget.holidays,
          referenceMs: refMs,
          conv: props.conv,
        );
        final accent = _parseHexColor(ev.color);
        final ladoTitle = props.lado == 'I'
            ? tr.s('curbLeftTitle')
            : (props.lado == 'D' ? tr.s('curbRightTitle') : tr.s('curbGenericTitle'));
        final formattedAddr = formatCabaAddress(props.calle, props.alt);
        final niceBarrio = formatCabaBarrio(props.barrio);
        final veredaSubtitle = _joinNonEmpty([
          formattedAddr.isNotEmpty ? formattedAddr : 'CABA',
          niceBarrio,
        ]);
        final isMetered = props.rule == RuleCode.meteredSimple ||
            props.rule == RuleCode.meteredProgressive;
        final blinkayAddr = isMetered
            ? normalizeStreetForBlinkay(props.calle, props.alt)
            : '';
        final blinkayCost = isMetered ? calcBlinkayCost(ev.paidMins) : null;
        final mibaDist = widget.residentMibaDistanceMeters;
        final isMibaFree = mibaDist != null && mibaDist <= 300;
        final estCostArs = blinkayCost == null
            ? 0
            : (props.rule == RuleCode.meteredProgressive
                ? blinkayCost.progresiva
                : blinkayCost.simple);
        final isNight = toArtParts(widget.nowMs).hour >= 20 ||
            toArtParts(widget.nowMs).hour < 6;

        final alertsToShow = _expanded
            ? contextAlerts
            : contextAlerts.take(2).toList(growable: false);
        final hiddenAlerts = contextAlerts.length - alertsToShow.length;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              title: ladoTitle,
              subtitle: veredaSubtitle,
              copyAddressText: veredaSubtitle,
              accent: accent,
              expanded: _expanded,
              onToggleExpand: _toggleExpanded,
              onClose: widget.onClose,
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: accent.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    localizeParkingText(ev.headline, widget.lang),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    localizeParkingText(ev.detail, widget.lang),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (isMetered && mibaDist != null) ...[
              const SizedBox(height: 6),
              Container(
                key: const ValueKey('resident-miba-vereda-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: (mibaDist <= 300
                          ? const Color(0xFF10B981)
                          : const Color(0xFF64748B))
                      .withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: (mibaDist <= 300
                            ? const Color(0xFF10B981)
                            : const Color(0xFF64748B))
                        .withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  mibaDist <= 300
                      ? tr.s('residentMibaInsideBadge', {
                          'meters': mibaDist.round(),
                        })
                      : tr.s('residentMibaOutsideBadge', {
                          'meters': mibaDist.round(),
                        }),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: mibaDist <= 300
                        ? const Color(0xFF059669)
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            if (widget.applyVehicleProfileToMap &&
                widget.vehicleProfile == VehicleProfile.moto) ...[
              const SizedBox(height: 6),
              Text(
                tr.s('vehicleMotoTip'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: const Color(0xFF4F46E5),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ] else if (widget.applyVehicleProfileToMap &&
                widget.vehicleProfile == VehicleProfile.utility) ...[
              const SizedBox(height: 6),
              Text(
                tr.s('vehicleUtilityTip'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: const Color(0xFF0284C7),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (isMetered &&
                widget.preferFreeOverMetered &&
                ev.paidMins > 0 &&
                !isMibaFree) ...[
              const SizedBox(height: 6),
              Text(
                '💡 ${tr.s('preferFreeSub')}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: const Color(0xFF0284C7),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (isMetered &&
                widget.blinkayBudgetAlertEnabled &&
                !isMibaFree &&
                estCostArs > widget.blinkayMaxBudgetArs) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  '⚠ ${tr.s('blinkayBudgetExceededWarn', {'max': widget.blinkayMaxBudgetArs})}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: const Color(0xFFD97706),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            if (widget.avoidNightCrimeZones && isNight) ...[
              const SizedBox(height: 6),
              Text(
                '🌙 ${tr.s('avoidNightCrimeTitle')}: ${tr.s('avoidNightCrimeSub')}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: const Color(0xFFE11D48),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (blinkayAddr.isNotEmpty) ...[
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: widget.onOpenBlinkay != null
                    ? () => widget.onOpenBlinkay!(
                          blinkayAddr,
                          formattedAddr.isNotEmpty ? formattedAddr : props.calle,
                        )
                    : null,
                onLongPress: () =>
                    _copyWithFeedback(context, blinkayAddr, 'Dirección Blinkay'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Blinkay: $blinkayAddr',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (blinkayCost != null && ev.paidMins > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF3B82F6).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            props.rule == RuleCode.meteredProgressive
                                ? 'Est. \$${formatArsInt(blinkayCost.progresiva)}'
                                : 'Est. \$${formatArsInt(blinkayCost.simple)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: const Color(0xFF2563EB),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            if (widget.onParkHere != null ||
                (isMetered && widget.onOpenBlinkay != null)) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (widget.onParkHere != null)
                    FilledButton.icon(
                      key: const ValueKey('card-park-here-btn'),
                      onPressed: () => widget.onParkHere!(feature),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(
                        Icons.directions_car_filled_rounded,
                        size: 15,
                      ),
                      label: Text(tr.s('parkHere')),
                    ),
                  if (isMetered &&
                      blinkayAddr.isNotEmpty &&
                      widget.onOpenBlinkay != null)
                    OutlinedButton.icon(
                      key: const ValueKey('card-open-blinkay-btn'),
                      onPressed: () => widget.onOpenBlinkay!(
                        blinkayAddr,
                        formattedAddr.isNotEmpty ? formattedAddr : props.calle,
                      ),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.payments_outlined, size: 15),
                      label: Text(tr.s('openBlinkay')),
                    ),
                ],
              ),
            ],
            if (_expanded) ...[
              const SizedBox(height: 8),
              _MetaLine(
                label: tr.s('baseRuleLabel'),
                value: localizeRuleLabel(props.rule, widget.lang),
              ),
              if (props.alt.isEmpty)
                const _MetaLine(
                  label: 'Altura GCBA',
                  value:
                      'Sin numeración en esta acera (tramo frente a plaza, vía o puente)',
                ),
              if (props.tar != TarifaType.none)
                _MetaLine(
                  label: 'Tarifa',
                  value: props.tar == TarifaType.progresiva
                      ? 'Progresiva (+30%/h${blinkayCost != null && ev.paidMins > 0 ? ' · ${blinkayCost.progresivaSteps}' : ''})'
                      : 'Simple (\$1.000/h)',
                ),
              if (isMetered && blinkayCost != null && ev.paidMins > 0)
                _MetaLine(
                  label: 'Estimado (${fmtDuration(ev.paidMins)} pagos)',
                  value: props.rule == RuleCode.meteredProgressive
                      ? '\$${formatArsInt(blinkayCost.progresiva)} (Progresiva)'
                      : '\$${formatArsInt(blinkayCost.simple)} (Simple)',
                ),
              if (isMetered)
                const _MetaLine(
                  label: 'Residentes MiBA',
                  value:
                      'Empadronados estacionan gratis en radio de 300 m (no reserva lugar exclusivo).',
                ),
              if (props.bus > 0)
                const _MetaLine(
                  label: 'Parada en cuadra',
                  value: 'Sí — respetar ±10 m del poste/cajón',
                ),
              if (props.caj > 0)
                const _MetaLine(
                  label: 'Cajón especial',
                  value: 'Sí — verificar cartelería de carga/descarga o reserva',
                ),
              if (props.mcnf == 2)
                const _MetaLine(
                  label: 'Alerta Mapillary',
                  value:
                      'Se detectó cartel de prohibición en calle que puede diferir de la base GCBA. Verificá en el lugar.',
                ),
            ],
            if (alertsToShow.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final alert in alertsToShow)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    '⚠ $alert',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: const Color(0xFFEA580C),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (hiddenAlerts > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: InkWell(
                    onTap: _toggleExpanded,
                    child: Text(
                      '+ $hiddenAlerts alerta${hiddenAlerts == 1 ? '' : 's'} más (tocar para ampliar)',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ],
        );

      case SelectedBusZone(:final props):
        final busAddr = _joinNonEmpty([
          formatCabaAddress(props.calle, props.altura),
          formatCabaBarrio(props.barrio),
        ]);
        return _SimpleCardBody(
          title: 'Parada de colectivo (±10 m)',
          subtitle: busAddr,
          copyAddressText: busAddr,
          detail: props.lineas.isNotEmpty
              ? 'Líneas: ${props.lineas} — Prohibido estacionar 24 h (Art. 7.1.9).'
              : 'Prohibido estacionar 24 h en el cajón de parada (Art. 7.1.9).',
          accent: const Color(0xFFBE123C),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.verif != null && props.verif!.isNotEmpty)
              _MetaLine(label: 'Verificación', value: _busVerifLabel(props.verif!)),
            if (props.src != null && props.src!.isNotEmpty)
              _MetaLine(label: 'Fuente', value: props.src!),
          ],
        );

      case SelectedGarage(:final props):
        final garageTitle =
            formatGarageTitle(props.nombre, props.dir, props.tipo);
        final garageAddr = _joinNonEmpty([
          formatCabaAddress(props.dir),
          formatCabaBarrio(props.barrio),
        ]);
        return _SimpleCardBody(
          title: garageTitle,
          subtitle: garageAddr,
          copyAddressText: garageAddr.isNotEmpty ? garageAddr : garageTitle,
          detail: _joinNonEmpty([
            if (props.tipo.isNotEmpty &&
                props.tipo.replaceAll(RegExp(r'\bGarage\b', caseSensitive: false), 'Garaje').toLowerCase() !=
                    garageTitle.toLowerCase())
              props.tipo.replaceAll(RegExp(r'\bGarage\b', caseSensitive: false), 'Garaje'),
            if (props.horas.isNotEmpty) 'Horario: ${props.horas}',
            if (props.cap.isNotEmpty) 'Capacidad: ${props.cap}',
            if (props.horas.isEmpty && props.cap.isEmpty)
              'Estacionamiento pago fuera de la vía pública.',
          ]),
          accent: const Color(0xFF0284C7),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.pisos > 0)
              _MetaLine(label: 'Pisos', value: '${props.pisos}'),
            if (props.fee.isNotEmpty)
              _MetaLine(label: 'Tarifa', value: props.fee),
            if (props.src.isNotEmpty)
              _MetaLine(label: 'Fuente', value: props.src),
          ],
        );

      case SelectedCajon(:final props):
        final cajonAddr = _joinNonEmpty([
          resolveCajonAddress(props.label, props.calle),
          formatCabaBarrio(props.barrio),
        ]);
        return _SimpleCardBody(
          title: _cajonCardTitle(props.kind),
          subtitle: cajonAddr,
          copyAddressText: cajonAddr,
          detail: props.horario.isNotEmpty
              ? props.horario
              : 'Espacio reservado / carga y descarga.',
          accent: const Color(0xFF4F46E5),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            _MetaLine(label: 'Tipo', value: _cajonKindLabel(props.kind)),
            if (props.src.isNotEmpty)
              _MetaLine(label: 'Fuente', value: props.src),
          ],
        );

      case SelectedEntorno(:final props):
        final isPaso = props.kind == EntornoKind.pasoNivel;
        final entornoTitle = isPaso
            ? 'Paso ferroviario a nivel'
            : (props.nombre.isNotEmpty
                ? formatCabaPlaceName(props.nombre)
                : _entornoKindLabel(props.kind));
        final entornoAddr = _joinNonEmpty([
          formatCabaAddress(props.dir),
          formatCabaBarrio(props.barrio),
        ]);
        return _SimpleCardBody(
          title: entornoTitle,
          subtitle: entornoAddr,
          copyAddressText: entornoAddr.isNotEmpty ? entornoAddr : entornoTitle,
          detail: props.sub.isNotEmpty
              ? props.sub
              : 'Restricción especial en radio de ${props.rad.round()} m.',
          accent: const Color(0xFFD97706),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            _MetaLine(label: 'Categoría', value: _entornoKindLabel(props.kind)),
            if (props.sched.isNotEmpty)
              _MetaLine(
                label: 'Régimen horario',
                value: _schedLabel(props.sched),
              ),
            if (props.rad > 0)
              _MetaLine(label: 'Radio', value: '${props.rad.round()} m'),
            if (props.src != null && props.src!.isNotEmpty)
              _MetaLine(label: 'Fuente', value: props.src!),
          ],
        );

      case SelectedExtraUrbano(:final props):
        final isFeria = props.kind == ExtraUrbanoKind.feria;
        final extraAddr = _joinNonEmpty([
          formatCabaAddress(props.dir),
          formatCabaBarrio(props.barrio),
        ]);
        final formattedExtraName = formatCabaPlaceName(props.nombre);
        final extraTitle = isFeria
            ? (formattedExtraName.isEmpty
                ? 'Feria Barrial FIAB'
                : (formattedExtraName.toLowerCase().contains('feria')
                    ? formattedExtraName
                    : 'Feria Barrial · $formattedExtraName'))
            : (formattedExtraName.isNotEmpty
                ? formattedExtraName
                : _extraUrbanoKindLabel(props.kind));
        final feriaSched = isFeria
            ? formatFeriaWeeklySchedule(
                dow: props.dow,
                h0: props.h0,
                h1: props.h1,
                dia: props.dia,
                horario: props.horario,
                lang: widget.lang.code,
              )
            : props.horario;
        final feriaDayLabel = isFeria
            ? formatFeriaWeeklyDay(props.dow, props.dia, widget.lang.code)
            : (props.dia ?? '');
        return _SimpleCardBody(
          title: extraTitle,
          subtitle: extraAddr,
          copyAddressText: extraAddr.isNotEmpty ? extraAddr : extraTitle,
          detail: feriaSched.isNotEmpty
              ? feriaSched
              : 'Feria barrial / deck gastronómico / Ecobici.',
          accent: const Color(0xFFB45309),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            _MetaLine(label: 'Tipo', value: _extraUrbanoKindLabel(props.kind)),
            if (feriaDayLabel.isNotEmpty)
              _MetaLine(label: 'Frecuencia', value: feriaDayLabel),
            if (props.cap != null && props.cap!.isNotEmpty)
              _MetaLine(label: 'Capacidad', value: props.cap!),
            if (props.src != null && props.src!.isNotEmpty)
              _MetaLine(label: 'Fuente', value: props.src!),
          ],
        );

      case SelectedMapillarySign(:final props):
        final mlyAddr = _joinNonEmpty([
          formatCabaAddress(props.calle, props.altura),
          formatCabaBarrio(props.barrio),
        ]);
        final hasTimePlate =
            props.hasTimePlate || props.cat == MapillarySignCategory.noParkingTime;
        final hasTowPlate = props.hasTowPlate;
        final schedHint = switch (props.sh) {
          'ave_7_21' => tr.s('mlySchedHintAve'),
          'med_8_20' => tr.s('mlySchedHintMed'),
          'prohib_24h' => tr.s('mlySchedHint24h'),
          _ => hasTimePlate ? tr.s('mlySchedHintCheck') : '',
        };
        final detailParts = <String>[
          if (hasTimePlate) '⏱ ${tr.s('mlyTimePlateBadge')}',
          if (hasTowPlate) '🚨 ${tr.s('mlyTowPlateBadge')}',
          if (schedHint.isNotEmpty) schedHint,
          'Mapillary (CC BY-SA 4.0)${props.yr > 0 ? ' · ${props.yr}' : ''}',
        ];
        return _SimpleCardBody(
          title: hasTimePlate
              ? tr.s('mlyTimePlateTitle')
              : 'Cartel en calle · ${_mapillaryCatLabel(props.cat)}',
          subtitle: mlyAddr,
          copyAddressText: mlyAddr,
          detail: detailParts.join(' · '),
          accent: hasTimePlate
              ? const Color(0xFFD97706)
              : const Color(0xFFF97316),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.yr > 0) _MetaLine(label: 'Última detección', value: '${props.yr}'),
            if (props.ang >= 0)
              _MetaLine(
                label: 'Alineación con cuadra',
                value: '${props.ang.toStringAsFixed(0)}°',
              ),
            if (props.lado.isNotEmpty)
              _MetaLine(label: 'Mano', value: props.lado),
          ],
        );

      case SelectedViaRestringida(:final props):
        final via = resolveViaTitleAndSubtitle(
          props.kind.value,
          props.nombre,
          props.horario,
        );
        return _SimpleCardBody(
          title: via.title,
          subtitle: via.subtitle,
          copyAddressText: via.subtitle.isNotEmpty ? via.subtitle : via.title,
          detail: props.horario.isNotEmpty
              ? props.horario
              : 'Prohibición especial de estacionamiento.',
          accent: const Color(0xFFA855F7),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.ley.isNotEmpty)
              _MetaLine(label: 'Normativa', value: props.ley),
            if (props.sched.isNotEmpty)
              _MetaLine(label: 'Régimen', value: _schedLabel(props.sched)),
          ],
        );

      case SelectedZonaRestringida(:final props):
        final zonaParts = props.nombre
            .split(RegExp(r'\s*·\s*'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final zonaTitle = zonaParts.isNotEmpty ? zonaParts.first : 'Zona restringida';
        final zonaSub = zonaParts.length > 1 ? zonaParts.sublist(1).join(' · ') : props.ley;
        return _SimpleCardBody(
          title: zonaTitle,
          subtitle: zonaSub,
          copyAddressText: zonaSub.isNotEmpty ? zonaSub : zonaTitle,
          detail: props.horario,
          accent: const Color(0xFFE11D48),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.ley.isNotEmpty)
              _MetaLine(label: 'Normativa', value: props.ley),
            if (props.sched.isNotEmpty)
              _MetaLine(label: 'Régimen', value: _schedLabel(props.sched)),
          ],
        );

      case SelectedReport(:final report):
        final repAddr = _joinNonEmpty([
          formatCabaAddress(report.street, report.altura),
          formatCabaBarrio(report.barrio),
        ]);
        final isOwnReport = widget.currentUserUid != null &&
            widget.currentUserUid!.isNotEmpty &&
            widget.currentUserUid == report.ownerId;
        final votes = widget.reportVoteSummary;
        final isVotesLoading = votes?.loading == true;
        final confirmLbl = isVotesLoading ? '…' : '${votes?.confirm ?? 0}';
        final goneLbl = isVotesLoading ? '…' : '${votes?.gone ?? 0}';
        final schedLabel = localizeReportSchedule(report.schedule, widget.lang);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              title: report.category.label,
              subtitle: repAddr.isNotEmpty ? repAddr : 'Reporte comunitario CABA',
              copyAddressText: repAddr,
              accent: const Color(0xFFE11D48),
              expanded: _expanded,
              onToggleExpand: _toggleExpanded,
              onClose: widget.onClose,
            ),
            const SizedBox(height: 6),
            Text(
              'Reporte comunitario · por ${report.authorName.isNotEmpty ? report.authorName : 'Conductor'} · Horario: $schedLabel',
              style: theme.textTheme.labelSmall?.copyWith(
                color: const Color(0xFFE11D48),
                fontWeight: FontWeight.w700,
              ),
            ),
            if (report.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(report.note, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isOwnReport) ...[
                  Container(
                    key: const ValueKey('report-own-badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer.withValues(
                        alpha: 0.65,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      tr.s('yourReportBadge', {
                        'confirm': confirmLbl,
                        'gone': goneLbl,
                      }),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.onDeleteReport != null)
                    OutlinedButton.icon(
                      key: const ValueKey('report-delete-btn'),
                      onPressed: () => widget.onDeleteReport!(report),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: theme.colorScheme.error,
                        side: BorderSide(
                          color: theme.colorScheme.error.withValues(alpha: 0.6),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 15),
                      label: Text(tr.s('delete')),
                    ),
                ] else ...[
                  if (votes?.mine == SignReportVoteKind.confirm)
                    FilledButton.icon(
                      key: const ValueKey('report-vote-confirm-btn'),
                      onPressed: isVotesLoading || widget.onVoteReport == null
                          ? null
                          : () => widget.onVoteReport!(
                                report,
                                SignReportVoteKind.confirm,
                              ),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.thumb_up_rounded, size: 14),
                      label: Text(
                        tr.s('voteConfirmBtn', {'count': confirmLbl}),
                      ),
                    )
                  else
                    OutlinedButton.icon(
                      key: const ValueKey('report-vote-confirm-btn'),
                      onPressed: isVotesLoading || widget.onVoteReport == null
                          ? null
                          : () => widget.onVoteReport!(
                                report,
                                SignReportVoteKind.confirm,
                              ),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.thumb_up_outlined, size: 14),
                      label: Text(
                        tr.s('voteConfirmBtn', {'count': confirmLbl}),
                      ),
                    ),
                  if (votes?.mine == SignReportVoteKind.gone)
                    FilledButton.icon(
                      key: const ValueKey('report-vote-gone-btn'),
                      onPressed: isVotesLoading || widget.onVoteReport == null
                          ? null
                          : () => widget.onVoteReport!(
                                report,
                                SignReportVoteKind.gone,
                              ),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: theme.colorScheme.error,
                        foregroundColor: theme.colorScheme.onError,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.thumb_down_rounded, size: 14),
                      label: Text(tr.s('voteGoneBtn', {'count': goneLbl})),
                    )
                  else
                    OutlinedButton.icon(
                      key: const ValueKey('report-vote-gone-btn'),
                      onPressed: isVotesLoading || widget.onVoteReport == null
                          ? null
                          : () => widget.onVoteReport!(
                                report,
                                SignReportVoteKind.gone,
                              ),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: theme.colorScheme.error,
                        side: BorderSide(
                          color: theme.colorScheme.error.withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.thumb_down_outlined, size: 14),
                      label: Text(tr.s('voteGoneBtn', {'count': goneLbl})),
                    ),
                ],
              ],
            ),
            if (_expanded) ...[
              const SizedBox(height: 8),
              _MetaLine(
                label: tr.s('reportAuthorLabel'),
                value: report.authorName.isNotEmpty
                    ? report.authorName
                    : 'Conductor',
              ),
              _MetaLine(
                label: tr.s('reportScheduleLabel'),
                value: localizeReportSchedule(report.schedule, widget.lang),
              ),
              if (report.lado.isNotEmpty)
                _MetaLine(
                  label: tr.s('reportSideLabel'),
                  value: report.lado == 'I'
                      ? tr.s('sideLeft')
                      : tr.s('sideRight'),
                ),
              if (report.createdAtMs > 0)
                _MetaLine(
                  label: tr.s('reportPublishedLabel'),
                  value: fmtArtShort(
                    report.createdAtMs,
                    referenceMs: widget.referenceMs ?? widget.nowMs,
                    lang: widget.lang.code,
                  ),
                ),
            ],
            if (widget.isAdminUser &&
                widget.onValidateReportMapillary != null &&
                widget.onAdminDeleteReport != null &&
                widget.onOpenExternalUrl != null)
              MapillaryValidationCard(
                report: report,
                initialAdminKey: widget.initialAdminKey,
                onSaveAdminKey: widget.onSaveAdminKey,
                onValidate: widget.onValidateReportMapillary!,
                onAdminDelete: widget.onAdminDeleteReport!,
                onOpenExternalUrl: widget.onOpenExternalUrl!,
                lang: widget.lang,
              ),
          ],
        );

      case SelectedDelitoAutomotor(:final props):
        final artHour = toArtParts(widget.nowMs).hour;
        final isNight = artHour >= 20 || artHour < 6;
        final activeNiv = isNight
            ? (props.nivN > 0 ? props.nivN : props.niv)
            : (props.nivD > 0 ? props.nivD : props.niv);
        final nivLabel = activeNiv >= 4
            ? 'Incidencia muy alta'
            : activeNiv == 3
                ? 'Incidencia alta'
                : activeNiv == 2
                    ? 'Incidencia moderada'
                    : 'Incidencia baja';
        final accent = activeNiv >= 4
            ? const Color(0xFFB91C1C)
            : activeNiv == 3
                ? const Color(0xFFEA580C)
                : activeNiv == 2
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFF16A34A);
        final barrio = formatCabaBarrio(props.barrio);
        final sub = _joinNonEmpty([
          barrio,
          'Grilla 200 m (${props.per})',
        ]);
        return _SimpleCardBody(
          title: 'Zona de Robo / Hurto Automotor',
          subtitle: sub,
          copyAddressText: barrio.isNotEmpty ? barrio : 'CABA',
          detail:
              '$nivLabel (${isNight ? 'horario nocturno' : 'horario diurno'}) · ${props.tot} hechos totales (${props.dia} día · ${props.noc} noche). Fuente: Mapa del Delito GCBA.',
          accent: accent,
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            _MetaLine(
              label: 'Día (06–19 h) / Noche (20–05 h)',
              value: '${props.dia} día · ${props.noc} noche',
            ),
            _MetaLine(
              label: 'Modalidad',
              value: '${props.hurto} hurtos · ${props.robo} robos',
            ),
          ],
        );

      case SelectedRiesgoHidrico(:final props):
        final isCrit = props.kind == 'sector_critico';
        return _SimpleCardBody(
          title: props.nombre.isNotEmpty
              ? props.nombre
              : 'Zona de Riesgo Hídrico',
          subtitle: props.comuna.isNotEmpty
              ? 'Comuna ${props.comuna} · CABA'
              : 'Código Urbanístico GCBA',
          copyAddressText: props.nombre,
          detail: props.detalle.isNotEmpty
              ? props.detalle
              : 'Evitá estacionar en zonas bajas o bocacalles anegables ante pronóstico de lluvias intensas o tormenta.',
          accent: isCrit ? const Color(0xFF0369A1) : const Color(0xFF0284C7),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            _MetaLine(
              label: 'Clasificación',
              value: isCrit
                  ? 'Sector crítico de anegamiento'
                  : 'Cuenca / zona inundable',
            ),
            if (props.supM2 > 0)
              _MetaLine(
                label: 'Superficie',
                value: '${(props.supM2 / 10000).toStringAsFixed(1)} ha',
              ),
          ],
        );

      case SelectedCorteObra(:final props):
        final isLive = props.kind == 'corte_vivo';
        final cleanStreet = formatCabaAddress(props.nombre);
        return _SimpleCardBody(
          title: isLive
              ? 'Corte de Tránsito en Vivo'
              : 'Obra Vial / Tramo en Construcción',
          subtitle: cleanStreet.isNotEmpty ? cleanStreet : props.nombre,
          copyAddressText: cleanStreet.isNotEmpty ? cleanStreet : props.nombre,
          detail: _joinNonEmpty([props.detalle, props.horario]),
          accent: const Color(0xFFDC2626),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            _MetaLine(
              label: 'Fuente',
              value: isLive
                  ? 'API Transporte GCBA (en vivo)'
                  : 'OpenStreetMap (obras viales)',
            ),
          ],
        );

      case SelectedContenedor(:final props):
        final isVerde = props.kind == 'verde';
        final cleanAddr = formatCabaAddress(props.dir);
        final sub = _joinNonEmpty([cleanAddr, formatCabaBarrio(props.barrio)]);
        return _SimpleCardBody(
          title: isVerde
              ? 'Contenedor Verde (Reciclables)'
              : 'Contenedor de Residuos en Calzada',
          subtitle: sub,
          copyAddressText: cleanAddr.isNotEmpty ? cleanAddr : sub,
          detail:
              'Ocupa ~2–3 m de cordón. Dejá margen para la maniobra del camión recolector y evitar obstrucciones o roces.',
          accent: isVerde ? const Color(0xFF16A34A) : const Color(0xFF475569),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.eq.isNotEmpty)
              _MetaLine(label: 'Tipo de carga', value: props.eq),
            const _MetaLine(label: 'Fuente', value: 'GCBA Higiene Urbana'),
          ],
        );

      case SelectedPlayaPublica(:final props):
        final cleanAddr = formatCabaAddress(props.dir);
        final sub = _joinNonEmpty([cleanAddr, formatCabaBarrio(props.barrio)]);
        return _SimpleCardBody(
          title: props.nombre.isNotEmpty
              ? props.nombre
              : 'Playa Pública Concesionada',
          subtitle: sub,
          copyAddressText: cleanAddr.isNotEmpty ? cleanAddr : props.nombre,
          detail: props.tipo.isNotEmpty
              ? '${props.tipo} · Playa concesionada GCBA.'
              : 'Estacionamiento público concesionado GCBA (movilidad sustentable).',
          accent: const Color(0xFF0F766E),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.tipo.isNotEmpty)
              _MetaLine(label: 'Modalidad', value: props.tipo),
            const _MetaLine(label: 'Fuente', value: 'GCBA Datos Abiertos'),
          ],
        );

      case SelectedCamaraControl(:final props):
        final cleanAddr = formatCabaAddress(props.dir);
        return _SimpleCardBody(
          title: 'Cámara Fija de Control Vehicular',
          subtitle: cleanAddr.isNotEmpty ? cleanAddr : props.id,
          copyAddressText: cleanAddr.isNotEmpty ? cleanAddr : props.id,
          detail:
              '${props.tipo.isNotEmpty ? props.tipo : 'Fiscalización electrónica'} · Control oficial de tránsito y mal estacionamiento (GCBA).',
          accent: const Color(0xFFC026D3),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.tipo.isNotEmpty)
              _MetaLine(label: 'Tipo', value: props.tipo),
            if (props.id.isNotEmpty)
              _MetaLine(label: 'Equipo GCBA', value: props.id),
          ],
        );

      case SelectedCargadorEv(:final props):
        final cleanAddr = formatCabaAddress(props.dir);
        final sub = _joinNonEmpty([cleanAddr, formatCabaBarrio(props.barrio)]);
        return _SimpleCardBody(
          title: props.nombre.isNotEmpty
              ? props.nombre
              : 'Cargador Eléctrico (EV)',
          subtitle: sub.isNotEmpty ? sub : props.op,
          copyAddressText: cleanAddr.isNotEmpty ? cleanAddr : props.nombre,
          detail: _joinNonEmpty([
            if (props.op.isNotEmpty) 'Red: ${props.op}',
            props.conn,
            props.acceso,
          ]),
          accent: const Color(0xFF059669),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (props.conn.isNotEmpty)
              _MetaLine(label: 'Conectores', value: props.conn),
            if (props.acceso.isNotEmpty)
              _MetaLine(label: 'Acceso', value: props.acceso),
            if (props.horas.isNotEmpty)
              _MetaLine(label: 'Horario', value: props.horas),
            if (props.cap.isNotEmpty)
              _MetaLine(label: 'Puestos', value: props.cap),
          ],
        );

      case SelectedArboladoRiesgo(:final props):
        final nivLabel = switch (props.niv) {
          >= 5 => 'Nivel 5/5 · Arbolado extremo / gran porte',
          4 => 'Nivel 4/5 · Arbolado muy denso',
          3 => 'Nivel 3/5 · Arbolado denso',
          2 => 'Nivel 2/5 · Arbolado moderado',
          _ => 'Nivel 1/5 · Arbolado bajo',
        };
        final accent = switch (props.niv) {
          >= 5 => const Color(0xFF14532D),
          4 => const Color(0xFF15803D),
          3 => const Color(0xFF22C55E),
          2 => const Color(0xFF4ADE80),
          _ => const Color(0xFF86EFAC),
        };
        return _SimpleCardBody(
          title: 'Arbolado Lineal de Gran Porte',
          subtitle: _joinNonEmpty([
            if (props.com.isNotEmpty) 'Comuna ${props.com}',
            'Celda 140 m (árboles ≥ 12 m)',
          ]),
          copyAddressText: 'Arbolado ${props.esp}',
          detail:
              '$nivLabel · ${props.cnt} árboles grandes (hasta ${props.maxH} m, especie dominante: ${props.esp}). Útil para sombra y para evitar caída de ramas con viento fuerte o tormenta.',
          accent: accent,
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            _MetaLine(label: 'Ejemplares', value: '${props.cnt} árboles'),
            _MetaLine(label: 'Altura máx.', value: '${props.maxH} m'),
            if (props.esp.isNotEmpty)
              _MetaLine(label: 'Especie', value: props.esp),
          ],
        );

      case SelectedEstadioAcarreo(:final props):
        final isPlaya = props.kind == 'playa_acarreo';
        final cleanAddr = formatCabaAddress(props.dir);
        final sub = _joinNonEmpty([cleanAddr, formatCabaBarrio(props.barrio)]);
        return _SimpleCardBody(
          title: isPlaya
              ? props.nombre
              : props.kind == 'estadio_zona'
                  ? props.nombre
                  : 'Estadio / Eventos: ${props.nombre}',
          subtitle: sub,
          copyAddressText: cleanAddr.isNotEmpty ? cleanAddr : props.nombre,
          detail: isPlaya
              ? '${props.horario}. Llevá DNI, licencia, cédula y seguro al día. Consultá primero tu patente en "Dónde está mi auto" (buenosaires.gob.ar).'
              : props.horario.isNotEmpty
                  ? props.horario
                  : 'Operativos de corte, prohibición temporal y acarreo en días de partidos o recitales.',
          accent: isPlaya ? const Color(0xFFEA580C) : const Color(0xFF7C3AED),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            _MetaLine(
              label: 'Tipo',
              value: isPlaya
                  ? 'Playa Oficial de Acarreo GCBA (24 h)'
                  : 'Polo de eventos masivos (±320 m)',
            ),
            if (isPlaya)
              const _MetaLine(
                label: 'WhatsApp / Línea',
                value: '+54 11 4025-9298 · 147',
              ),
          ],
        );

      case SelectedOchava(:final props):
        final cleanCorner = formatCabaAddress(props.calles);
        return _SimpleCardBody(
          title: tr.s('ochavaTitle'),
          subtitle: cleanCorner.isNotEmpty ? cleanCorner : 'CABA',
          copyAddressText: cleanCorner.isNotEmpty ? cleanCorner : 'CABA',
          detail: '${tr.s('ochavaBadge')} · ${tr.s('ochavaDesc')}',
          accent: const Color(0xFFEF4444),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
        );

      case SelectedDriveway(:final props):
        final isMly = props.src == 'mly' || props.src == 'mapillary';
        final sub = isMly
            ? tr.s('drivewaySourceMly', {'year': props.yr > 0 ? '${props.yr}' : '—'})
            : tr.s('drivewaySourceOsm');
        return _SimpleCardBody(
          title: tr.s('drivewayTitle'),
          subtitle: sub,
          copyAddressText: props.nom.isNotEmpty ? props.nom : sub,
          detail: '${tr.s('drivewayBadge')} · ${tr.s('drivewayDesc')}',
          accent: const Color(0xFFD97706),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
        );

      case SelectedReserva5m(:final props):
        final isDisabled = props.kind == 'disabled_5m' || props.kind == 'disabled';
        final isMly = props.src == 'mly' || props.src == 'mapillary';
        final sub = isMly
            ? 'Mapillary (CC BY-SA 4.0)${props.yr > 0 ? ' · ${props.yr}' : ''}'
            : 'OpenStreetMap (ODbL)';
        return _SimpleCardBody(
          title: isDisabled
              ? tr.s('reserva5mDisabledTitle')
              : tr.s('reserva5mTitle'),
          subtitle: sub,
          copyAddressText: sub,
          detail: '${tr.s('reserva5mBadge')} · ${tr.s('reserva5mDesc')}',
          accent: const Color(0xFF0284C7),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
        );

      case SelectedPoint(:final label):
        final cleanLabel = label.trim();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              title: tr.s('inspectPointTitle'),
              subtitle: cleanLabel.isNotEmpty
                  ? cleanLabel
                  : tr.s('inspectPointSubtitle'),
              copyAddressText: cleanLabel,
              accent: const Color(0xFF0EA5E9),
              expanded: _expanded,
              onToggleExpand: _toggleExpanded,
              onClose: widget.onClose,
            ),
            const SizedBox(height: 6),
            Text(
              tr.s('inspectPointDesc'),
              style: theme.textTheme.bodySmall,
            ),
            if (widget.onParkAtPoint != null ||
                widget.onReportAtPoint != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (widget.onParkAtPoint != null)
                    FilledButton.tonalIcon(
                      key: const ValueKey('point-park-here-btn'),
                      onPressed: () => widget.onParkAtPoint!(feature),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(
                        Icons.directions_car_filled_rounded,
                        size: 15,
                      ),
                      label: const Text('Estacioné acá'),
                    ),
                  if (widget.onReportAtPoint != null)
                    OutlinedButton.icon(
                      key: const ValueKey('point-report-here-btn'),
                      onPressed: () => widget.onReportAtPoint!(feature),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.flag_outlined, size: 15),
                      label: const Text('Reportar cartel acá'),
                    ),
                ],
              ),
            ],
          ],
        );
    }
  }
}

void _copyWithFeedback(
  BuildContext context,
  String text,
  String label, {
  AppLang? lang,
}) {
  final clean = text.trim();
  if (clean.isEmpty) return;
  final effectiveLang = lang ??
      resolveAppLang(
        AppLanguagePreference.system,
        Localizations.maybeLocaleOf(context)?.languageCode,
      );
  final tr = ParkingStrings(effectiveLang);
  Clipboard.setData(ClipboardData(text: clean));
  HapticFeedback.mediumImpact();
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text(tr.s('copiedToast', {'label': label, 'value': clean})),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ),
  );
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.title,
    required this.subtitle,
    required this.copyAddressText,
    required this.accent,
    required this.expanded,
    required this.onToggleExpand,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final String copyAddressText;
  final Color accent;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final toCopy = copyAddressText.trim().isNotEmpty ? copyAddressText.trim() : title;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(top: 6, right: 8),
          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onToggleExpand,
            onLongPress: toCopy.isEmpty
                ? null
                : () => _copyWithFeedback(context, toCopy, 'Dirección'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: expanded ? null : 2,
                  overflow: expanded ? null : TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: expanded ? null : 2,
                    overflow: expanded ? null : TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          onPressed: onToggleExpand,
          icon: Icon(
            expanded
                ? Icons.close_fullscreen_rounded
                : Icons.open_in_full_rounded,
            size: 19,
          ),
          visualDensity: VisualDensity.compact,
          tooltip: expanded ? 'Contraer' : 'Ampliar',
        ),
        IconButton(
          onPressed: onClose,
          icon: const Icon(Icons.close_rounded, size: 20),
          visualDensity: VisualDensity.compact,
          tooltip: 'Cerrar',
        ),
      ],
    );
  }
}

class _SimpleCardBody extends StatelessWidget {
  const _SimpleCardBody({
    required this.title,
    required this.subtitle,
    required this.copyAddressText,
    required this.detail,
    required this.accent,
    required this.expanded,
    required this.onToggleExpand,
    required this.onClose,
    required this.lngLat,
    this.extraMeta = const [],
  });

  final String title;
  final String subtitle;
  final String copyAddressText;
  final String detail;
  final Color accent;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onClose;
  final LngLat lngLat;
  final List<Widget> extraMeta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HeaderRow(
          title: title,
          subtitle: subtitle,
          copyAddressText: copyAddressText,
          accent: accent,
          expanded: expanded,
          onToggleExpand: onToggleExpand,
          onClose: onClose,
        ),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(detail, style: theme.textTheme.bodySmall),
        ],
        if (expanded && extraMeta.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...extraMeta,
        ],
      ],
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            TextSpan(text: value, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _CoordsFooter extends StatelessWidget {
  const _CoordsFooter({
    required this.lngLat,
    this.lang = AppLang.es,
    this.coordinateFormat = CoordinateFormat.decimal,
  });

  final LngLat lngLat;
  final AppLang lang;
  final CoordinateFormat coordinateFormat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(lang);
    final coordsText = formatCoordinates(
      lngLat.lat,
      lngLat.lng,
      format: coordinateFormat,
    );
    final locLabel = tr.s('locationLabel');
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onLongPress: () => _copyWithFeedback(context, coordsText, locLabel),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.content_copy_rounded,
                size: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '$locLabel: $coordsText',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _inspectAddressFor(SelectedFeature feat) {
  return switch (feat) {
    SelectedVereda(:final props) => _joinNonEmpty([
      formatCabaAddress(props.calle, props.alt),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedBusZone(:final props) => _joinNonEmpty([
      formatCabaAddress(props.calle, props.altura),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedGarage(:final props) => _joinNonEmpty([
      formatCabaAddress(props.dir),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedCajon(:final props) => _joinNonEmpty([
      resolveCajonAddress(props.label, props.calle),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedEntorno(:final props) => _joinNonEmpty([
      formatCabaAddress(props.dir),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedExtraUrbano(:final props) => _joinNonEmpty([
      formatCabaAddress(props.dir),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedMapillarySign(:final props) => _joinNonEmpty([
      formatCabaAddress(props.calle, props.altura),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedViaRestringida(:final props) =>
      resolveViaTitleAndSubtitle(props.kind.value, props.nombre, props.horario)
          .subtitle,
    SelectedZonaRestringida(:final props) => props.nombre,
    SelectedReport(:final report) => _joinNonEmpty([
      formatCabaAddress(report.street, report.altura),
      formatCabaBarrio(report.barrio),
    ]),
    SelectedDelitoAutomotor(:final props) => formatCabaBarrio(props.barrio),
    SelectedRiesgoHidrico(:final props) => props.nombre,
    SelectedCorteObra(:final props) => formatCabaAddress(props.nombre),
    SelectedContenedor(:final props) => _joinNonEmpty([
      formatCabaAddress(props.dir),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedPlayaPublica(:final props) => _joinNonEmpty([
      formatCabaAddress(props.dir),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedCamaraControl(:final props) => formatCabaAddress(props.dir),
    SelectedCargadorEv(:final props) => _joinNonEmpty([
      formatCabaAddress(props.dir),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedArboladoRiesgo(:final props) =>
      props.esp.isNotEmpty ? 'Arbolado ${props.esp}' : 'CABA',
    SelectedEstadioAcarreo(:final props) => _joinNonEmpty([
      formatCabaAddress(props.dir),
      formatCabaBarrio(props.barrio),
    ]),
    SelectedOchava(:final props) => formatCabaAddress(props.calles),
    SelectedDriveway(:final props) => props.nom.trim(),
    SelectedReserva5m() => '',
    SelectedPoint(:final label) => label.trim(),
  };
}

String _routeDestinationLabel(SelectedFeature feat, AppLang lang) {
  final addr = _inspectAddressFor(feat);
  final name = switch (feat) {
    SelectedEntorno(:final props) => props.nombre.trim(),
    SelectedGarage(:final props) => props.nombre.trim(),
    SelectedExtraUrbano(:final props) => props.nombre.trim(),
    SelectedPlayaPublica(:final props) => props.nombre.trim(),
    SelectedCargadorEv(:final props) => props.nombre.trim(),
    SelectedEstadioAcarreo(:final props) => props.nombre.trim(),
    SelectedZonaRestringida(:final props) => props.nombre.trim(),
    SelectedViaRestringida(:final props) => props.nombre.trim(),
    SelectedRiesgoHidrico(:final props) => props.nombre.trim(),
    SelectedCorteObra(:final props) => props.nombre.trim(),
    _ => '',
  };
  if (name.isNotEmpty) return name;
  if (addr.isNotEmpty) return addr;
  return _shortLayerTag(feat, lang);
}

String _shortLayerTag(SelectedFeature feat, AppLang lang) {
  final tr = ParkingStrings(lang);
  return switch (feat) {
    SelectedVereda(:final props) => props.lado == 'I'
        ? tr.s('curbLeftShort')
        : (props.lado == 'D'
            ? tr.s('curbRightShort')
            : localizeLayerChipLabel(LayerChipKey.veredas, lang)),
    SelectedBusZone() => localizeLayerChipLabel(LayerChipKey.busZones, lang),
    SelectedGarage() => localizeLayerChipLabel(LayerChipKey.garages, lang),
    SelectedCajon() => localizeLayerChipLabel(LayerChipKey.cajones, lang),
    SelectedEntorno() => localizeLayerChipLabel(LayerChipKey.entornos, lang),
    SelectedExtraUrbano() =>
      localizeLayerChipLabel(LayerChipKey.extrasUrbanos, lang),
    SelectedMapillarySign() =>
      localizeLayerChipLabel(LayerChipKey.mapillary, lang),
    SelectedViaRestringida() =>
      localizeLayerChipLabel(LayerChipKey.zonasRestringidas, lang),
    SelectedZonaRestringida() =>
      localizeLayerChipLabel(LayerChipKey.zonasRestringidas, lang),
    SelectedReport() => localizeLayerChipLabel(LayerChipKey.community, lang),
    SelectedDelitoAutomotor() =>
      localizeLayerChipLabel(LayerChipKey.delitoAutomotor, lang),
    SelectedRiesgoHidrico() =>
      localizeLayerChipLabel(LayerChipKey.riesgoHidrico, lang),
    SelectedCorteObra() =>
      localizeLayerChipLabel(LayerChipKey.cortesTransito, lang),
    SelectedContenedor() =>
      localizeLayerChipLabel(LayerChipKey.contenedores, lang),
    SelectedPlayaPublica() =>
      localizeLayerChipLabel(LayerChipKey.playasPublicas, lang),
    SelectedCamaraControl() =>
      localizeLayerChipLabel(LayerChipKey.camarasControl, lang),
    SelectedCargadorEv() =>
      localizeLayerChipLabel(LayerChipKey.cargadoresEv, lang),
    SelectedArboladoRiesgo() =>
      localizeLayerChipLabel(LayerChipKey.arboladoRiesgo, lang),
    SelectedEstadioAcarreo() =>
      localizeLayerChipLabel(LayerChipKey.estadiosAcarreo, lang),
    SelectedOchava() => localizeLayerChipLabel(LayerChipKey.ochavas, lang),
    SelectedDriveway() => localizeLayerChipLabel(LayerChipKey.driveways, lang),
    SelectedReserva5m() =>
      localizeLayerChipLabel(LayerChipKey.reservas5m, lang),
    SelectedPoint() => tr.s('pointShortTag'),
  };
}

String _schedLabel(String sched) {
  return switch (sched.trim().toLowerCase()) {
    'school' => 'Horario escolar hábil (Lun–Vie 07:00–19:00 h · Art. 7.1.9)',
    'banco' => 'Horario bancario hábil (Lun–Vie 10:00–15:00 h)',
    'embajada' => 'Horario de atención hábil (Lun–Vie 09:00–17:00 h)',
    '24h' => 'Prohibido 24 h (todos los días)',
    '24h_ns' => 'Prohibido estacionar y detenerse 24 h',
    '24h_nc' => 'Prohibido 24 h (sin necesidad de cartel)',
    'ave' => 'Días hábiles 07:00–21:00 h',
    'centro' => 'Días hábiles 11:00–16:00 h (Ley 5.786 · REBAC suspendido)',
    _ => sched,
  };
}

String _entornoKindLabel(EntornoKind kind) {
  return switch (kind) {
    EntornoKind.escuela => 'Establecimiento educativo (±10 m / Sube y Baja)',
    EntornoKind.salud => 'Centro de salud / Hospital (±10 m)',
    EntornoKind.emergencia => 'Comisaría / Bomberos',
    EntornoKind.pasoNivel => 'Paso ferroviario a nivel (±50 m)',
    EntornoKind.subte => 'Boca de Subte',
    EntornoKind.banco => 'Entidad bancaria (±10 m)',
    EntornoKind.embajada => 'Embajada / Consulado',
  };
}

String _cajonCardTitle(CajonKind kind) {
  return switch (kind) {
    CajonKind.cargaDescarga => 'Cajón Azul (Carga y Descarga)',
    CajonKind.paradaTaxi => 'Parada de Taxis',
    CajonKind.cajonMotos => 'Cajón Exclusivo Motos',
  };
}

String _cajonKindLabel(CajonKind kind) {
  return switch (kind) {
    CajonKind.cargaDescarga => 'Carga y descarga',
    CajonKind.paradaTaxi => 'Parada de taxi',
    CajonKind.cajonMotos => 'Cajón exclusivo motos',
  };
}

String _extraUrbanoKindLabel(ExtraUrbanoKind kind) {
  return switch (kind) {
    ExtraUrbanoKind.feria => 'Feria Barrial FIAB',
    ExtraUrbanoKind.deck => 'Deck gastronómico en calzada',
    ExtraUrbanoKind.ecobici => 'Estación Ecobici en calzada',
  };
}

String _mapillaryCatLabel(MapillarySignCategory cat) {
  return switch (cat) {
    MapillarySignCategory.noParking => 'Prohibido estacionar',
    MapillarySignCategory.noParkingTime =>
      'Prohibido estacionar con placa horaria',
    MapillarySignCategory.noStopping => 'Prohibido estacionar y detenerse',
    MapillarySignCategory.cicloviaRemapped => 'Ciclovía',
    MapillarySignCategory.parkingInfo => 'Estacionamiento',
    MapillarySignCategory.disabledParking => 'Reservado discapacidad',
  };
}

String _busVerifLabel(String verif) {
  return switch (verif) {
    'mly_osm' || 'osm_mly' => 'Corroborada (Mapillary + OSM)',
    'mly' => 'Corroborada (Mapillary)',
    'osm' || 'osm_only' => 'Corroborada (OpenStreetMap)',
    'gcba_2019' => 'Base GCBA 2019 (sin corroboración reciente)',
    _ => verif,
  };
}

String _joinNonEmpty(List<String> parts) {
  return parts.where((p) => p.trim().isNotEmpty).join(' · ');
}

Color _parseHexColor(String hex) {
  final clean = hex.replaceFirst('#', '');
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return const Color(0xFF0EA5E9);
}
