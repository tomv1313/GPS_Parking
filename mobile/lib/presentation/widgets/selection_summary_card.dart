import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/parking_rules.dart';

/// Expandable/maximizable floating card shown when a map feature is tapped.
/// Supports switching between overlapping features at the tapped point and
/// expanding up to ~68% of the viewport so long descriptions are always fully
/// readable.
class SelectionSummaryCard extends StatefulWidget {
  const SelectionSummaryCard({
    super.key,
    required this.feature,
    required this.nowMs,
    required this.stayHours,
    required this.holidays,
    required this.onClose,
    this.overlappingFeatures = const [],
    this.selectedIndex = 0,
    this.onSelectIndex,
    this.onExpandedChanged,
  });

  final SelectedFeature feature;
  final int nowMs;
  final num stayHours;
  final Map<String, String> holidays;
  final VoidCallback onClose;
  final List<SelectedFeature> overlappingFeatures;
  final int selectedIndex;
  final ValueChanged<int>? onSelectIndex;
  final ValueChanged<bool>? onExpandedChanged;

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
        ? math.max(300.0, screenHeight * 0.68)
        : math.min(260.0, screenHeight * 0.36);

    final hasMultiple = widget.overlappingFeatures.length > 1;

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
                          _shortLayerTag(f),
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
                child: _buildContent(context, theme),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, ThemeData theme) {
    final feature = widget.feature;
    switch (feature) {
      case SelectedVereda(:final props, :final contextAlerts):
        final ev = evaluateVeredaWindow(
          props.rule,
          widget.nowMs,
          widget.stayHours,
          widget.holidays,
          referenceMs: widget.nowMs,
          conv: props.conv,
        );
        final accent = _parseHexColor(ev.color);
        final ladoTitle = props.lado == 'I'
            ? 'Vereda · Mano izq.'
            : (props.lado == 'D' ? 'Vereda · Mano der.' : 'Vereda CABA');
        final formattedAddr = formatCabaAddress(props.calle, props.alt);
        final niceBarrio = formatCabaBarrio(props.barrio);
        final veredaSubtitle = _joinNonEmpty([
          formattedAddr.isNotEmpty ? formattedAddr : 'Cuadra CABA',
          niceBarrio,
        ]);
        final isMetered = props.rule == RuleCode.meteredSimple ||
            props.rule == RuleCode.meteredProgressive;
        final blinkayAddr = isMetered
            ? normalizeStreetForBlinkay(props.calle, props.alt)
            : '';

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
                    ev.headline,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(ev.detail, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            if (blinkayAddr.isNotEmpty) ...[
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onLongPress: () =>
                    _copyWithFeedback(context, blinkayAddr, 'Dirección Blinkay'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    'Blinkay: $blinkayAddr',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
            if (_expanded) ...[
              const SizedBox(height: 8),
              _MetaLine(label: 'Regla base', value: props.rule.label),
              if (props.alt.isEmpty)
                const _MetaLine(
                  label: 'Altura GCBA',
                  value: 'Sin numeración en esta acera (tramo frente a plaza, vía o puente)',
                ),
              if (props.tar != TarifaType.none)
                _MetaLine(
                  label: 'Tarifa',
                  value: props.tar == TarifaType.progresiva
                      ? 'Progresiva (+30%/h)'
                      : 'Simple (\$1.000/h)',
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
            _CoordsFooter(lngLat: feature.lngLat),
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
              )
            : props.horario;
        final feriaDayLabel = isFeria
            ? formatFeriaWeeklyDay(props.dow, props.dia)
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
        return _SimpleCardBody(
          title: 'Cartel en calle · ${_mapillaryCatLabel(props.cat)}',
          subtitle: mlyAddr,
          copyAddressText: mlyAddr,
          detail:
              'Relevamiento automático${props.yr > 0 ? ' (${props.yr})' : ''} · Fuente: Mapillary (CC BY-SA 4.0). Verificá la señal física al estacionar.',
          accent: const Color(0xFFF97316),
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
        return _SimpleCardBody(
          title: report.category.label,
          subtitle: repAddr,
          copyAddressText: repAddr,
          detail: report.note.isNotEmpty
              ? report.note
              : 'Reporte comunitario (${report.authorName}).',
          accent: const Color(0xFFE11D48),
          expanded: _expanded,
          onToggleExpand: _toggleExpanded,
          onClose: widget.onClose,
          lngLat: feature.lngLat,
          extraMeta: [
            if (report.authorName.isNotEmpty)
              _MetaLine(label: 'Autor', value: report.authorName),
          ],
        );
    }
  }
}

void _copyWithFeedback(BuildContext context, String text, String label) {
  final clean = text.trim();
  if (clean.isEmpty) return;
  Clipboard.setData(ClipboardData(text: clean));
  HapticFeedback.mediumImpact();
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text('$label copiada: $clean'),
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
        _CoordsFooter(lngLat: lngLat),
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
  const _CoordsFooter({required this.lngLat});

  final LngLat lngLat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final coordsText =
        '${lngLat.lat.toStringAsFixed(5)}, ${lngLat.lng.toStringAsFixed(5)}';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onLongPress: () => _copyWithFeedback(context, coordsText, 'Ubicación'),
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
                  'Ubicación: $coordsText · Mantené para copiar',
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

String _shortLayerTag(SelectedFeature feat) {
  return switch (feat) {
    SelectedVereda(:final props) => props.lado == 'I'
        ? 'Vereda izq.'
        : (props.lado == 'D' ? 'Vereda der.' : 'Vereda'),
    SelectedBusZone() => 'Parada ±10m',
    SelectedGarage() => 'Garaje (P)',
    SelectedCajon() => 'Cajón',
    SelectedEntorno() => 'Entorno',
    SelectedExtraUrbano() => 'Feria/Deck',
    SelectedMapillarySign() => 'Cartel calle',
    SelectedViaRestringida() => 'Vía restr.',
    SelectedZonaRestringida() => 'Zona restr.',
    SelectedReport() => 'Comunidad',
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
