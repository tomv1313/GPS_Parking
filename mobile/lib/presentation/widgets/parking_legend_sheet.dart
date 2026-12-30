import 'package:material_ui/material_ui.dart';

import '../../domain/parking_rules.dart';
import '../map/parking_map_style.dart';

/// Dynamic map legend & quick visual options bottom sheet.
/// Mirrors the Web dynamic legend colors/items and lets the user toggle
/// selected-element map highlighting right away.
class ParkingLegendSheet extends StatelessWidget {
  const ParkingLegendSheet({
    super.key,
    required this.layers,
    required this.regimeSnapshot,
    required this.nowMs,
    required this.darkMode,
    required this.highlightSelected,
    required this.onHighlightSelectedChanged,
    this.colorblindFriendly = false,
  });

  final LayerVisibility layers;
  final ParkingRegimeSnapshot regimeSnapshot;
  final int nowMs;
  final bool darkMode;
  final bool highlightSelected;
  final ValueChanged<bool> onHighlightSelectedChanged;
  final bool colorblindFriendly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = computeDynamicColors(
      regimeSnapshot,
      colorblindFriendly: colorblindFriendly,
    );
    final aveWin = regimeSnapshot.aveWindow;
    final medWin = regimeSnapshot.medWindow;
    final cajWin = regimeSnapshot.cajWindow;
    final centroWin = regimeSnapshot.centroWindow;

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        minChildSize: 0.35,
        maxChildSize: 0.88,
        builder: (context, scrollController) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: darkMode
                        ? const Color(0xFF475569)
                        : const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.legend_toggle_rounded,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Referencias del mapa',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Colores dinámicos según ${fmtArtDayTag(nowMs)} ${fmtArtHM(nowMs)} ART',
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
                      tooltip: 'Cerrar',
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: highlightSelected,
                      onChanged: onHighlightSelectedChanged,
                      title: Text(
                        'Resaltar elemento seleccionado',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        'Reborde oscuro (tema claro) o blanco (tema oscuro) sobre el elemento del popup.',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const Divider(height: 18),
                    _SectionTitle(
                      title: 'Veredas (estacionamiento en calle)',
                      inactive: !layers.veredas,
                    ),
                    if (layers.onlyMapillaryAlerts)
                      const _LegendItem(
                        swatch: _LineSwatch(color: Color(0xFFF97316), dashed: true),
                        label: 'Cuadra con cartel Mapillary',
                        detail: 'Solo veredas con señal de prohibición detectada en calle',
                      )
                    else ...[
                      _LegendItem(
                        swatch: _LineSwatch(color: _hex(colors.free24Color)),
                        label: 'Libre 24 h',
                        detail: 'Estacionamiento permitido todo el día (gratis)',
                      ),
                      if (!aveWin.nowActive || !medWin.nowActive)
                        _LegendItem(
                          swatch: _LineSwatch(
                            color: _hex(colors.freeTempColor),
                            dashed: true,
                          ),
                          label: 'Libre temporal',
                          detail: 'Habilitado ahora, con restricción o tarifa en otro horario',
                        ),
                      if (aveWin.crossesIntoActive && aveWin.firstOnMs != null)
                        _LegendItem(
                          swatch: const _LineSwatch(
                            color: Color(0xFFF97316),
                            dashed: true,
                          ),
                          label:
                              'Av. prohibida desde ${fmtArtShort(aveWin.firstOnMs!, referenceMs: nowMs)}',
                          detail: 'Tu estadía cruza el inicio de la restricción en avenidas',
                        )
                      else if (aveWin.nowActive)
                        _LegendItem(
                          swatch: _LineSwatch(color: _hex(colors.aveColor)),
                          label: 'Avenida · Prohibido 7–21 h',
                          detail: 'Días hábiles 07:00–21:00 h (libre noches, sáb., dom. y feriados)',
                        ),
                      if (medWin.nowActive) ...[
                        const _LegendItem(
                          swatch: _LineSwatch(color: Color(0xFF3B82F6)),
                          label: 'Medido · Tarifa Simple (Blinkay)',
                          detail: 'Lun–Vie 08–20 h · Sáb 08–13 h',
                        ),
                        _LegendItem(
                          swatch: _LineSwatch(
                            color: colorblindFriendly
                                ? const Color(0xFFCC79A7)
                                : const Color(0xFF8B5CF6),
                          ),
                          label: 'Medido · Tarifa Progresiva (Blinkay)',
                          detail: 'Aumenta +30 % por hora adicional',
                        ),
                      ] else if (medWin.crossesIntoActive && medWin.firstOnMs != null)
                        _LegendItem(
                          swatch: const _LineSwatch(
                            color: Color(0xFFC026D3),
                            dashed: true,
                          ),
                          label:
                              'Medido arranca ${fmtArtShort(medWin.firstOnMs!, referenceMs: nowMs)}',
                          detail: 'Tu estadía cruza el inicio del horario tarifado',
                        ),
                      _LegendItem(
                        swatch: _LineSwatch(color: _hex(colors.prohib24Color)),
                        label: 'Prohibido 24 h',
                        detail: 'Prohibido estacionar todos los días y horarios',
                      ),
                    ],
                    const SizedBox(height: 14),
                    const _SectionTitle(title: 'Transporte y restricciones viales'),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFFBE123C),
                        borderColor: Color(0xFFFDE047),
                      ),
                      label: 'Parada de colectivo (±10 m)',
                      detail: 'Prohibido estacionar 24 h (Art. 7.1.9)',
                      dimmed: !layers.busZones,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFFB91C1C),
                        borderColor: Color(0xFFFACC15),
                        dashed: true,
                      ),
                      label: 'Paso ferroviario a nivel (±50 m)',
                      detail: 'Prohibido estacionar a ambos lados (Art. 7.1.9 b)',
                      dimmed: !layers.entornos,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFF06B6D4),
                        dashed: true,
                      ),
                      label: 'Ciclovía',
                      detail: 'Prohibido estacionar junto a la bicisenda',
                      dimmed: !layers.ciclovias,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(color: Color(0xFFF43F5E)),
                      label: 'Metrobus',
                      detail: 'Corredor exclusivo (CABA)',
                      dimmed: !layers.metrobus,
                    ),
                    _LegendItem(
                      swatch: _LineSwatch(
                        color: centroWin.nowActive
                            ? const Color(0xFFE11D48)
                            : const Color(0xFFA855F7),
                        dashed: true,
                      ),
                      label: 'Centro / Peatonales / Convivencia',
                      detail: 'Área Ambiental Ley 5.786, convivencia (solo dársenas) y carriles',
                      dimmed: !layers.zonasRestringidas,
                    ),
                    _LegendItem(
                      swatch: _DotSwatch(
                        color: cajWin.nowActive
                            ? const Color(0xFF4F46E5)
                            : cajWin.crossesIntoActive
                                ? const Color(0xFFF97316)
                                : _hex(colors.freeTempColor),
                      ),
                      label: 'Cajón Azul / Taxis / Motos',
                      detail: 'Carga y descarga, paradas de taxi y reservas',
                      dimmed: !layers.cajones,
                    ),
                    const SizedBox(height: 14),
                    const _SectionTitle(title: 'Entornos, ferias, garajes y carteles'),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFFD97706),
                        borderColor: Color(0xFFFDE047),
                        letter: 'E',
                      ),
                      label: 'Entornos (E / + / ! / X / S / \$ / D)',
                      detail:
                          'E Escuela · + Salud · ! Comisaría/Bomberos · X Paso a nivel · S Subte · \$ Banco · D Embajada',
                      dimmed: !layers.entornos,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFFE11D48),
                        borderColor: Color(0xFFFEF08A),
                        dashed: true,
                      ),
                      label: 'Ferias Barriales FIAB (cuadra)',
                      detail: 'Rojo: activa · Naranja: inicia en tu estadía · Gris: otro día',
                      dimmed: !layers.extrasUrbanos,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFFB45309),
                        letter: 'G',
                      ),
                      label: 'Decks gastronómicos (G) y Ecobici (B)',
                      detail: 'Calzada ocupada permanentemente por deck o estación',
                      dimmed: !layers.extrasUrbanos,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFF0284C7),
                        letter: 'P',
                      ),
                      label: 'Garaje comercial (P)',
                      detail: 'Estacionamientos pagos off-street',
                      dimmed: !layers.garages,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(color: Color(0xFFF97316)),
                      label: 'Cartel en calle (Mapillary)',
                      detail: 'Señales relevadas automáticamente (CC BY-SA 4.0)',
                      dimmed: !layers.mapillary,
                    ),
                    const SizedBox(height: 14),
                    const _SectionTitle(title: 'Capas de contexto urbano y seguridad'),
                    _LegendItem(
                      swatch: const _LineSwatch(color: Color(0xFFDC2626)),
                      label:
                          'Delito automotor (${regimeSnapshot.isNightTime ? 'noche 20–05 h' : 'día 06–19 h'})',
                      detail:
                          'Grilla 200 m de robo/hurto automotor (GCBA 2024–2025) con color dinámico día/noche',
                      dimmed: !layers.delitoAutomotor,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFF0284C7),
                        dashed: true,
                      ),
                      label: 'Zonas inundables / riesgo hídrico',
                      detail:
                          'Plano 7.2.8.3.1 GCBA y sectores críticos de anegamiento por precipitación',
                      dimmed: !layers.riesgoHidrico,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFFDC2626),
                        dashed: true,
                      ),
                      label: 'Cortes y obras viales',
                      detail: 'Tramos en obra registrados en OSM (verificá vallado y desvíos)',
                      dimmed: !layers.cortesTransito,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(color: Color(0xFF475569)),
                      label: 'Contenedores en calzada (zoom ≥ 15)',
                      detail: 'Gris: residuos húmedos · Verde: reciclables (dejar margen para camión)',
                      dimmed: !layers.contenedores,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFF0F766E),
                        borderColor: Color(0xFFCCFBF1),
                        letter: 'P',
                      ),
                      label: 'Playas públicas concesionadas (P)',
                      detail: 'Estacionamientos concesionados de movilidad sustentable GCBA',
                      dimmed: !layers.playasPublicas,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(color: Color(0xFFC026D3)),
                      label: 'Cámaras fijas de control vehicular',
                      detail: 'Fiscalización electrónica (analítica de video, cinemómetros y pesados)',
                      dimmed: !layers.camarasControl,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFF059669),
                        borderColor: Color(0xFFFEF08A),
                        letter: '⚡',
                      ),
                      label: 'Cargadores eléctricos (EV)',
                      detail: 'Catálogo EV Baquía extendido (OSM + YPF, Chargebox, Shell y garajes EV)',
                      dimmed: !layers.cargadoresEv,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(color: Color(0xFF15803D)),
                      label: 'Arbolado de gran porte',
                      detail: 'Celdas 140 m con árboles ≥ 12 m o DAP ≥ 45 cm (sombra / riesgo de ramas)',
                      dimmed: !layers.arboladoRiesgo,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFFEA580C),
                        borderColor: Color(0xFFFEF08A),
                        letter: 'G',
                      ),
                      label: 'Estadios (±320 m) y Playas de acarreo (G)',
                      detail: 'Polos de eventos masivos (★) y playas oficiales de retiro de grúa 24 h (G)',
                      dimmed: !layers.estadiosAcarreo,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.inactive = false});

  final String title;
  final bool inactive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        inactive ? '$title (capa oculta)' : title,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.swatch,
    required this.label,
    required this.detail,
    this.dimmed = false,
  });

  final Widget swatch;
  final String label;
  final String detail;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Opacity(
      opacity: dimmed ? 0.45 : 1.0,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: SizedBox(width: 28, child: Center(child: swatch)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    detail,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineSwatch extends StatelessWidget {
  const _LineSwatch({
    required this.color,
    this.borderColor,
    this.dashed = false,
  });

  final Color color;
  final Color? borderColor;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    if (dashed) {
      return Container(
        width: 24,
        height: 7,
        padding: const EdgeInsets.symmetric(horizontal: 1),
        decoration: borderColor != null
            ? BoxDecoration(
                color: borderColor,
                borderRadius: BorderRadius.circular(3),
              )
            : null,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 6,
                height: 4,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      );
    }
    return Container(
      width: 24,
      height: borderColor != null ? 7 : 5,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
        border: borderColor != null
            ? Border.all(color: borderColor!, width: 1.4)
            : null,
      ),
    );
  }
}

class _DotSwatch extends StatelessWidget {
  const _DotSwatch({
    required this.color,
    this.borderColor = Colors.white,
    this.letter,
  });

  final Color color;
  final Color borderColor;
  final String? letter;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 1.5),
      ),
      alignment: Alignment.center,
      child: letter != null
          ? Text(
              letter!,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            )
          : null,
    );
  }
}

Color _hex(String hex) {
  final clean = hex.replaceFirst('#', '');
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return const Color(0xFF0EA5E9);
}
