import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../domain/models/parking_models.dart';
import '../map/parking_map_style.dart';

/// Compact horizontal scrollable bar of all layer visibility chips
/// (including `⚠ Solo alertas`), respecting custom order and ES/EN/PT labels.
class LayerChipsBar extends StatelessWidget {
  const LayerChipsBar({
    super.key,
    required this.layers,
    required this.onToggle,
    this.regimeSnapshot,
    this.colorblindFriendly = false,
    this.visibleChips = LayerChipKey.values,
    this.lang = AppLang.es,
  });

  final LayerVisibility layers;
  final ValueChanged<LayerChipKey> onToggle;
  final ParkingRegimeSnapshot? regimeSnapshot;
  final bool colorblindFriendly;
  final List<LayerChipKey> visibleChips;
  final AppLang lang;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = regimeSnapshot != null
        ? computeDynamicColors(
            regimeSnapshot!,
            colorblindFriendly: colorblindFriendly,
          )
        : null;

    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: visibleChips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final chip = visibleChips[index];
          final active = layers.isVisible(chip);
          final isAlertChip = chip == LayerChipKey.onlyMapillaryAlerts;

          final Color bgColor;
          final Color fgColor;
          final Color borderColor;

          if (active) {
            if (isAlertChip) {
              bgColor = const Color(0xFFEA580C);
              fgColor = Colors.white;
              borderColor = const Color(0xFFF97316);
            } else {
              bgColor = theme.colorScheme.primary;
              fgColor = theme.colorScheme.onPrimary;
              borderColor = theme.colorScheme.primary;
            }
          } else {
            bgColor = isDark
                ? const Color(0xE61E293B)
                : const Color(0xF0FFFFFF);
            fgColor = isDark
                ? const Color(0xFFE2E8F0)
                : const Color(0xFF1E293B);
            borderColor = isDark
                ? const Color(0xFF334155)
                : const Color(0xFFCBD5E1);
          }

          final swatch = _LayerChipSwatch(
            chip: chip,
            layers: layers,
            regimeSnapshot: regimeSnapshot,
            colors: colors,
            colorblindFriendly: colorblindFriendly,
          );

          return Material(
            color: bgColor,
            shape: StadiumBorder(
              side: BorderSide(color: borderColor, width: 1),
            ),
            elevation: active ? 2 : 1,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => onToggle(chip),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active && !isAlertChip) ...[
                      Icon(Icons.check_rounded, size: 13, color: fgColor),
                      const SizedBox(width: 4),
                    ],
                    Container(
                      key: ValueKey('layer-swatch-${chip.key}'),
                      padding: active
                          ? const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 3,
                            )
                          : EdgeInsets.zero,
                      decoration: active
                          ? BoxDecoration(
                              color: isDark
                                  ? const Color(0xE00F172A)
                                  : const Color(0xF2FFFFFF),
                              borderRadius: BorderRadius.circular(999),
                            )
                          : null,
                      child: swatch,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      localizeLayerChipLabel(chip, lang),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: fgColor,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LayerChipSwatch extends StatelessWidget {
  const _LayerChipSwatch({
    required this.chip,
    required this.layers,
    required this.regimeSnapshot,
    required this.colors,
    required this.colorblindFriendly,
  });

  final LayerChipKey chip;
  final LayerVisibility layers;
  final ParkingRegimeSnapshot? regimeSnapshot;
  final DynamicMapPalette? colors;
  final bool colorblindFriendly;

  @override
  Widget build(BuildContext context) {
    final free24 = _hex(
      colors?.free24Color ?? (colorblindFriendly ? '#0072b2' : '#10b981'),
    );
    final freeTemp = _hex(
      colors?.freeTempColor ?? (colorblindFriendly ? '#56b4e9' : '#84cc16'),
    );
    final prohib24 = _hex(
      colors?.prohib24Color ?? (colorblindFriendly ? '#d55e00' : '#ef4444'),
    );
    final aveCol = _hex(
      colors?.aveColor ?? (colorblindFriendly ? '#e69f00' : '#f59e0b'),
    );
    final medActive = regimeSnapshot?.medWindow.nowActive ?? false;
    final aveActive = regimeSnapshot?.aveWindow.nowActive ?? true;
    final midVeredaCol = medActive
        ? const Color(0xFF3B82F6)
        : (aveActive ? aveCol : freeTemp);

    switch (chip) {
      case LayerChipKey.veredas:
        if (layers.onlyMapillaryAlerts) {
          return const _MiniDashedBar(color: Color(0xFFF97316));
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _miniSegment(free24),
            const SizedBox(width: 1.5),
            _miniSegment(midVeredaCol),
            const SizedBox(width: 1.5),
            _miniSegment(prohib24),
          ],
        );

      case LayerChipKey.busZones:
        return Container(
          width: 15,
          height: 6,
          decoration: BoxDecoration(
            color: const Color(0xFFBE123C),
            borderRadius: BorderRadius.circular(2.5),
            border: Border.all(color: const Color(0xFFFDE047), width: 1.2),
          ),
        );

      case LayerChipKey.garages:
        return const _MiniBadgeDot(
          color: Color(0xFF0284C7),
          borderColor: Colors.white,
          letter: 'P',
        );

      case LayerChipKey.cajones:
        final cajWin = regimeSnapshot?.cajWindow;
        final cajColor = cajWin == null
            ? const Color(0xFF4F46E5)
            : (cajWin.nowActive
                ? const Color(0xFF4F46E5)
                : (cajWin.crossesIntoActive
                    ? const Color(0xFFF97316)
                    : freeTemp));
        return _MiniBadgeDot(color: cajColor, borderColor: Colors.white);

      case LayerChipKey.entornos:
        return const _MiniBadgeDot(
          color: Color(0xFFD97706),
          borderColor: Color(0xFFFDE047),
          letter: 'E',
        );

      case LayerChipKey.zonasRestringidas:
        final centroActive = regimeSnapshot?.centroWindow.nowActive ?? false;
        return _MiniDashedBar(
          color: centroActive
              ? const Color(0xFFE11D48)
              : const Color(0xFFA855F7),
        );

      case LayerChipKey.extrasUrbanos:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MiniDashedBar(
              color: Color(0xFFE11D48),
              backingColor: Color(0xFFFEF08A),
              width: 12,
            ),
            SizedBox(width: 2.5),
            _MiniBadgeDot(
              color: Color(0xFFB45309),
              borderColor: Colors.white,
              size: 9,
            ),
          ],
        );

      case LayerChipKey.mapillary:
        return const _MiniBadgeDot(
          color: Color(0xFFF97316),
          borderColor: Colors.white,
        );

      case LayerChipKey.ciclovias:
        return const _MiniDashedBar(color: Color(0xFF06B6D4));

      case LayerChipKey.metrobus:
        return Container(
          width: 15,
          height: 4.5,
          decoration: BoxDecoration(
            color: const Color(0xFFF43F5E),
            borderRadius: BorderRadius.circular(2.5),
          ),
        );

      case LayerChipKey.community:
        return const _MiniBadgeDot(
          color: Color(0xFFE11D48),
          borderColor: Color(0xFFFEF08A),
        );

      case LayerChipKey.onlyMapillaryAlerts:
        return const _MiniDashedBar(color: Color(0xFFF97316));

      case LayerChipKey.delitoAutomotor:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _miniSegment(const Color(0xFFFBBF24)),
            const SizedBox(width: 1),
            _miniSegment(const Color(0xFFF97316)),
            const SizedBox(width: 1),
            _miniSegment(const Color(0xFFDC2626)),
          ],
        );

      case LayerChipKey.riesgoHidrico:
        return Container(
          width: 15,
          height: 8,
          decoration: BoxDecoration(
            color: const Color(0x730EA5E9),
            border: Border.all(color: const Color(0xFF0284C7), width: 1.4),
            borderRadius: BorderRadius.circular(2.5),
          ),
        );

      case LayerChipKey.cortesTransito:
        return const _MiniDashedBar(color: Color(0xFFDC2626));

      case LayerChipKey.contenedores:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MiniBadgeDot(
              color: Color(0xFF475569),
              borderColor: Colors.white,
              size: 8.5,
            ),
            SizedBox(width: 2),
            _MiniBadgeDot(
              color: Color(0xFF16A34A),
              borderColor: Colors.white,
              size: 8.5,
            ),
          ],
        );

      case LayerChipKey.playasPublicas:
        return const _MiniBadgeDot(
          color: Color(0xFF0F766E),
          borderColor: Color(0xFFCCFBF1),
          letter: 'P',
        );

      case LayerChipKey.camarasControl:
        return const _MiniBadgeDot(
          color: Color(0xFFC026D3),
          borderColor: Colors.white,
        );

      case LayerChipKey.cargadoresEv:
        return const _MiniBadgeDot(
          color: Color(0xFF059669),
          borderColor: Color(0xFFFEF08A),
          letter: '⚡',
        );

      case LayerChipKey.arboladoRiesgo:
        return Container(
          width: 15,
          height: 8,
          decoration: BoxDecoration(
            color: const Color(0x7316A34A),
            border: Border.all(color: const Color(0xFF15803D), width: 1.4),
            borderRadius: BorderRadius.circular(2.5),
          ),
        );

      case LayerChipKey.estadiosAcarreo:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MiniBadgeDot(
              color: Color(0xFF7C3AED),
              borderColor: Colors.white,
              size: 8.5,
            ),
            SizedBox(width: 2),
            _MiniBadgeDot(
              color: Color(0xFFEA580C),
              borderColor: Color(0xFFFEF08A),
              size: 8.5,
            ),
          ],
        );

      case LayerChipKey.ochavas:
        return const _MiniBadgeDot(
          color: Color(0xFFEF4444),
          borderColor: Color(0xFFFDE047),
          letter: '5',
        );

      case LayerChipKey.driveways:
        return const _MiniBadgeDot(
          color: Color(0xFFD97706),
          borderColor: Colors.white,
          letter: 'G',
        );

      case LayerChipKey.reservas5m:
        return const _MiniBadgeDot(
          color: Color(0xFF0284C7),
          borderColor: Color(0xFFBAE6FD),
          letter: 'R',
        );
    }
  }

  Widget _miniSegment(Color color) {
    return Container(
      width: 4.5,
      height: 4.5,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(1.5),
      ),
    );
  }
}

class _MiniDashedBar extends StatelessWidget {
  const _MiniDashedBar({
    required this.color,
    this.backingColor,
    this.width = 15,
  });

  final Color color;
  final Color? backingColor;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: backingColor != null ? 6 : 4,
      padding: backingColor != null
          ? const EdgeInsets.symmetric(horizontal: 1)
          : EdgeInsets.zero,
      decoration: backingColor != null
          ? BoxDecoration(
              color: backingColor,
              borderRadius: BorderRadius.circular(2.5),
            )
          : null,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: backingColor != null ? 2.8 : 3.8,
              height: 3.2,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniBadgeDot extends StatelessWidget {
  const _MiniBadgeDot({
    required this.color,
    required this.borderColor,
    this.letter,
    this.size,
  });

  final Color color;
  final Color borderColor;
  final String? letter;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final dim = size ?? (letter != null ? 13.5 : 10.0);
    return Container(
      width: dim,
      height: dim,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 1.3),
      ),
      alignment: Alignment.center,
      child: letter != null
          ? Text(
              letter!,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 8,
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
