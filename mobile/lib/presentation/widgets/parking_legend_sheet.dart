import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../domain/parking_rules.dart';
import '../map/parking_map_style.dart';

/// Dynamic map legend & quick visual options bottom sheet.
/// Mirrors the Web dynamic legend colors/items and lets the user toggle
/// selected-element map highlighting right away — 100% localized in ES / EN / PT.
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
    this.lang = AppLang.es,
  });

  final LayerVisibility layers;
  final ParkingRegimeSnapshot regimeSnapshot;
  final int nowMs;
  final bool darkMode;
  final bool highlightSelected;
  final ValueChanged<bool> onHighlightSelectedChanged;
  final bool colorblindFriendly;
  final AppLang lang;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(lang);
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
                            tr.s('legendTitle'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            tr.s('legendSubtitle', {
                              'when':
                                  '${fmtArtDayTag(nowMs, lang: lang.code)} ${fmtArtHM(nowMs)}',
                            }),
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
                        tr.s('highlightSelectedTitle'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        tr.s('highlightSelectedSub'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const Divider(height: 18),
                    _SectionTitle(
                      title: tr.s('legendSectionCurbs'),
                      inactive: !layers.veredas,
                      hiddenSuffix: tr.s('layerHiddenSuffix'),
                    ),
                    if (layers.onlyMapillaryAlerts)
                      _LegendItem(
                        swatch: const _LineSwatch(
                          color: Color(0xFFF97316),
                          dashed: true,
                        ),
                        label: tr.s('legendMapillaryOnlyTitle'),
                        detail: tr.s('legendMapillaryOnlySub'),
                      )
                    else ...[
                      _LegendItem(
                        swatch: _LineSwatch(color: _hex(colors.free24Color)),
                        label: tr.s('legendFree24Title'),
                        detail: tr.s('legendFree24Sub'),
                      ),
                      if (!aveWin.nowActive || !medWin.nowActive)
                        _LegendItem(
                          swatch: _LineSwatch(
                            color: _hex(colors.freeTempColor),
                            dashed: true,
                          ),
                          label: tr.s('legendFreeTempTitle'),
                          detail: tr.s('legendFreeTempSub'),
                        ),
                      if (aveWin.crossesIntoActive && aveWin.firstOnMs != null)
                        _LegendItem(
                          swatch: const _LineSwatch(
                            color: Color(0xFFF97316),
                            dashed: true,
                          ),
                          label: tr.s('legendAveFromTitle', {
                            'when': fmtArtShort(
                              aveWin.firstOnMs!,
                              referenceMs: nowMs,
                              lang: lang.code,
                            ),
                          }),
                          detail: tr.s('legendAveFromSub'),
                        )
                      else if (aveWin.nowActive)
                        _LegendItem(
                          swatch: _LineSwatch(color: _hex(colors.aveColor)),
                          label: tr.s('legendAveActiveTitle'),
                          detail: tr.s('legendAveActiveSub'),
                        ),
                      if (medWin.nowActive) ...[
                        _LegendItem(
                          swatch: const _LineSwatch(color: Color(0xFF3B82F6)),
                          label: tr.s('legendMeteredSimpleTitle'),
                          detail: tr.s('legendMeteredSimpleSub'),
                        ),
                        _LegendItem(
                          swatch: _LineSwatch(
                            color: colorblindFriendly
                                ? const Color(0xFFCC79A7)
                                : const Color(0xFF8B5CF6),
                          ),
                          label: tr.s('legendMeteredProgTitle'),
                          detail: tr.s('legendMeteredProgSub'),
                        ),
                      ] else if (medWin.crossesIntoActive &&
                          medWin.firstOnMs != null)
                        _LegendItem(
                          swatch: const _LineSwatch(
                            color: Color(0xFFC026D3),
                            dashed: true,
                          ),
                          label: tr.s('legendMeteredStartsTitle', {
                            'when': fmtArtShort(
                              medWin.firstOnMs!,
                              referenceMs: nowMs,
                              lang: lang.code,
                            ),
                          }),
                          detail: tr.s('legendMeteredStartsSub'),
                        ),
                      _LegendItem(
                        swatch: _LineSwatch(color: _hex(colors.prohib24Color)),
                        label: tr.s('legendProhib24Title'),
                        detail: tr.s('legendProhib24Sub'),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _SectionTitle(title: tr.s('legendSectionTransport')),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFFBE123C),
                        borderColor: Color(0xFFFDE047),
                      ),
                      label: tr.s('legendBusTitle'),
                      detail: tr.s('legendBusSub'),
                      dimmed: !layers.busZones,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFFB91C1C),
                        borderColor: Color(0xFFFACC15),
                        dashed: true,
                      ),
                      label: tr.s('legendRailTitle'),
                      detail: tr.s('legendRailSub'),
                      dimmed: !layers.entornos,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFF06B6D4),
                        dashed: true,
                      ),
                      label: tr.s('legendBikeTitle'),
                      detail: tr.s('legendBikeSub'),
                      dimmed: !layers.ciclovias,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(color: Color(0xFFF43F5E)),
                      label: tr.s('legendMetrobusTitle'),
                      detail: tr.s('legendMetrobusSub'),
                      dimmed: !layers.metrobus,
                    ),
                    _LegendItem(
                      swatch: _LineSwatch(
                        color: centroWin.nowActive
                            ? const Color(0xFFE11D48)
                            : const Color(0xFFA855F7),
                        dashed: true,
                      ),
                      label: tr.s('legendRestrictedTitle'),
                      detail: tr.s('legendRestrictedSub'),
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
                      label: tr.s('legendBaysTitle'),
                      detail: tr.s('legendBaysSub'),
                      dimmed: !layers.cajones,
                    ),
                    const SizedBox(height: 14),
                    _SectionTitle(title: tr.s('legendSectionPOIs')),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFFD97706),
                        borderColor: Color(0xFFFDE047),
                        letter: 'E',
                      ),
                      label: tr.s('legendEntornosTitle'),
                      detail: tr.s('legendEntornosSub'),
                      dimmed: !layers.entornos,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFFE11D48),
                        borderColor: Color(0xFFFEF08A),
                        dashed: true,
                      ),
                      label: tr.s('legendFairsTitle'),
                      detail: tr.s('legendFairsSub'),
                      dimmed: !layers.extrasUrbanos,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFFB45309),
                        letter: 'G',
                      ),
                      label: tr.s('legendDecksTitle'),
                      detail: tr.s('legendDecksSub'),
                      dimmed: !layers.extrasUrbanos,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFF0284C7),
                        letter: 'P',
                      ),
                      label: tr.s('legendGaragesTitle'),
                      detail: tr.s('legendGaragesSub'),
                      dimmed: !layers.garages,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(color: Color(0xFFF97316)),
                      label: tr.s('legendMapillaryTitle'),
                      detail: tr.s('legendMapillarySub'),
                      dimmed: !layers.mapillary,
                    ),
                    const SizedBox(height: 14),
                    _SectionTitle(title: tr.s('legendSectionUrbanContext')),
                    _LegendItem(
                      swatch: const _LineSwatch(color: Color(0xFFDC2626)),
                      label: tr.s('legendCrimeTitle', {
                        'window': regimeSnapshot.isNightTime
                            ? tr.s('nightWindowLabel')
                            : tr.s('dayWindowLabel'),
                      }),
                      detail: tr.s('legendCrimeSub'),
                      dimmed: !layers.delitoAutomotor,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFF0284C7),
                        dashed: true,
                      ),
                      label: tr.s('legendFloodTitle'),
                      detail: tr.s('legendFloodSub'),
                      dimmed: !layers.riesgoHidrico,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(
                        color: Color(0xFFDC2626),
                        dashed: true,
                      ),
                      label: tr.s('legendRoadworksTitle'),
                      detail: tr.s('legendRoadworksSub'),
                      dimmed: !layers.cortesTransito,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(color: Color(0xFF475569)),
                      label: tr.s('legendBinsTitle'),
                      detail: tr.s('legendBinsSub'),
                      dimmed: !layers.contenedores,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFF0F766E),
                        borderColor: Color(0xFFCCFBF1),
                        letter: 'P',
                      ),
                      label: tr.s('legendPublicLotsTitle'),
                      detail: tr.s('legendPublicLotsSub'),
                      dimmed: !layers.playasPublicas,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(color: Color(0xFFC026D3)),
                      label: tr.s('legendCamerasTitle'),
                      detail: tr.s('legendCamerasSub'),
                      dimmed: !layers.camarasControl,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFF059669),
                        borderColor: Color(0xFFFEF08A),
                        letter: '⚡',
                      ),
                      label: tr.s('legendEvTitle'),
                      detail: tr.s('legendEvSub'),
                      dimmed: !layers.cargadoresEv,
                    ),
                    _LegendItem(
                      swatch: const _LineSwatch(color: Color(0xFF15803D)),
                      label: tr.s('legendTreesTitle'),
                      detail: tr.s('legendTreesSub'),
                      dimmed: !layers.arboladoRiesgo,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFFEA580C),
                        borderColor: Color(0xFFFEF08A),
                        letter: 'G',
                      ),
                      label: tr.s('legendStadiumsTitle'),
                      detail: tr.s('legendStadiumsSub'),
                      dimmed: !layers.estadiosAcarreo,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFFEF4444),
                        borderColor: Color(0xFFFDE047),
                        letter: '5',
                      ),
                      label: tr.s('legendOchavasTitle'),
                      detail: tr.s('legendOchavasSub'),
                      dimmed: !layers.ochavas,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFFD97706),
                        letter: 'G',
                      ),
                      label: tr.s('legendDrivewaysTitle'),
                      detail: tr.s('legendDrivewaysSub'),
                      dimmed: !layers.driveways,
                    ),
                    _LegendItem(
                      swatch: const _DotSwatch(
                        color: Color(0xFF0284C7),
                        borderColor: Color(0xFFBAE6FD),
                        letter: 'R',
                      ),
                      label: tr.s('legendReservas5mTitle'),
                      detail: tr.s('legendReservas5mSub'),
                      dimmed: !layers.reservas5m,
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
  const _SectionTitle({
    required this.title,
    this.inactive = false,
    this.hiddenSuffix = '',
  });

  final String title;
  final bool inactive;
  final String hiddenSuffix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        inactive ? '$title$hiddenSuffix' : title,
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
