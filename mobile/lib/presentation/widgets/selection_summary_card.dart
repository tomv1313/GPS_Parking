import 'package:material_ui/material_ui.dart';

import '../../domain/parking_rules.dart';

/// Compact floating summary card shown when a map feature is tapped in Phase 2
/// (expanded into the full interactive bottom sheet with Blinkay/AlarmManager in Phase 3).
class SelectionSummaryCard extends StatelessWidget {
  const SelectionSummaryCard({
    super.key,
    required this.feature,
    required this.nowMs,
    required this.stayHours,
    required this.holidays,
    required this.onClose,
  });

  final SelectedFeature feature;
  final int nowMs;
  final num stayHours;
  final Map<String, String> holidays;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      elevation: 6,
      color: isDark ? const Color(0xF50F172A) : const Color(0xFAFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: _buildContent(context, theme),
      ),
    );
  }

  Widget _buildContent(BuildContext context, ThemeData theme) {
    switch (feature) {
      case SelectedVereda(:final props, :final contextAlerts):
        final ev = evaluateVeredaWindow(
          props.rule,
          nowMs,
          stayHours,
          holidays,
          referenceMs: nowMs,
          conv: props.conv,
        );
        final accent = _parseHexColor(ev.color);
        final ladoLabel = props.lado == 'I'
            ? 'Mano izq.'
            : (props.lado == 'D' ? 'Mano der.' : '');
        final subtitleParts = [
          if (props.alt.isNotEmpty) props.alt,
          if (ladoLabel.isNotEmpty) ladoLabel,
          if (props.barrio.isNotEmpty) props.barrio,
        ];
        final isMetered = props.rule == RuleCode.meteredSimple ||
            props.rule == RuleCode.meteredProgressive;
        final blinkayAddr = isMetered
            ? normalizeStreetForBlinkay(props.calle, props.alt)
            : '';

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderRow(
              title: props.calle.isNotEmpty ? props.calle : 'Vereda CABA',
              subtitle: subtitleParts.join(' · '),
              accent: accent,
              onClose: onClose,
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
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
                  const SizedBox(height: 2),
                  Text(ev.detail, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            if (blinkayAddr.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Blinkay: $blinkayAddr',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (contextAlerts.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final alert in contextAlerts.take(2))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '⚠ $alert',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: const Color(0xFFEA580C),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ],
        );

      case SelectedBusZone(:final props):
        return _SimpleCardBody(
          title: 'Parada de colectivo (±10 m)',
          subtitle: '${props.calle} ${props.altura} · ${props.barrio}'.trim(),
          detail: props.lineas.isNotEmpty
              ? 'Líneas: ${props.lineas} — Prohibido estacionar 24 h (Art. 7.1.9).'
              : 'Prohibido estacionar 24 h en el cajón de parada (Art. 7.1.9).',
          accent: const Color(0xFFBE123C),
          onClose: onClose,
        );

      case SelectedGarage(:final props):
        return _SimpleCardBody(
          title: props.nombre.isNotEmpty ? props.nombre : 'Garaje comercial',
          subtitle: '${props.dir} · ${props.barrio}'.trim(),
          detail: [
            if (props.tipo.isNotEmpty) props.tipo,
            if (props.horas.isNotEmpty) 'Horario: ${props.horas}',
            if (props.cap.isNotEmpty) 'Capacidad: ${props.cap}',
          ].join(' · '),
          accent: const Color(0xFF0284C7),
          onClose: onClose,
        );

      case SelectedCajon(:final props):
        return _SimpleCardBody(
          title: props.label.isNotEmpty ? props.label : 'Cajón especial',
          subtitle: '${props.calle} · ${props.barrio}'.trim(),
          detail: props.horario.isNotEmpty
              ? props.horario
              : 'Espacio reservado / carga y descarga.',
          accent: const Color(0xFF4F46E5),
          onClose: onClose,
        );

      case SelectedEntorno(:final props):
        return _SimpleCardBody(
          title: props.nombre.isNotEmpty ? props.nombre : 'Entorno sensible',
          subtitle: '${props.dir} · ${props.barrio}'.trim(),
          detail: props.sub.isNotEmpty
              ? props.sub
              : 'Restricción especial en radio de ${props.rad.round()} m.',
          accent: const Color(0xFFD97706),
          onClose: onClose,
        );

      case SelectedExtraUrbano(:final props):
        return _SimpleCardBody(
          title: props.nombre.isNotEmpty ? props.nombre : 'Extra urbano',
          subtitle: '${props.dir} · ${props.barrio}'.trim(),
          detail: props.horario.isNotEmpty
              ? props.horario
              : 'Feria barrial / deck gastronómico / Ecobici.',
          accent: const Color(0xFFB45309),
          onClose: onClose,
        );

      case SelectedMapillarySign(:final props):
        return _SimpleCardBody(
          title: 'Cartel detectado en calle (${props.cat.value})',
          subtitle: '${props.calle} ${props.altura} · ${props.barrio}'.trim(),
          detail:
              'Relevamiento automático ${props.yr > 0 ? props.yr : ''} · Mapillary (CC BY-SA 4.0).',
          accent: const Color(0xFFF97316),
          onClose: onClose,
        );

      case SelectedViaRestringida(:final props):
        return _SimpleCardBody(
          title: props.nombre.isNotEmpty ? props.nombre : 'Vía restringida',
          subtitle: props.ley,
          detail: props.horario.isNotEmpty
              ? props.horario
              : 'Prohibición especial de estacionamiento.',
          accent: const Color(0xFFA855F7),
          onClose: onClose,
        );

      case SelectedZonaRestringida(:final props):
        return _SimpleCardBody(
          title: props.nombre.isNotEmpty ? props.nombre : 'Zona restringida',
          subtitle: props.ley,
          detail: props.horario,
          accent: const Color(0xFFE11D48),
          onClose: onClose,
        );

      case SelectedReport(:final report):
        return _SimpleCardBody(
          title: report.category.label,
          subtitle: '${report.street} ${report.altura} · ${report.barrio}'.trim(),
          detail: report.note.isNotEmpty
              ? report.note
              : 'Reporte comunitario (${report.authorName}).',
          accent: const Color(0xFFE11D48),
          onClose: onClose,
        );
    }
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(top: 5, right: 8),
          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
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
    required this.detail,
    required this.accent,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final String detail;
  final Color accent;
  final VoidCallback onClose;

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
          accent: accent,
          onClose: onClose,
        ),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(detail, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}

Color _parseHexColor(String hex) {
  final clean = hex.replaceFirst('#', '');
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return const Color(0xFF0EA5E9);
}
