import 'package:material_ui/material_ui.dart';

import '../../domain/models/parking_models.dart';

/// Compact horizontal scrollable bar of all 12 layer visibility chips
/// (including `⚠ Solo alertas`).
class LayerChipsBar extends StatelessWidget {
  const LayerChipsBar({
    super.key,
    required this.layers,
    required this.onToggle,
    this.visibleChips = LayerChipKey.values,
  });

  final LayerVisibility layers;
  final ValueChanged<LayerChipKey> onToggle;
  final List<LayerChipKey> visibleChips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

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
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active && !isAlertChip) ...[
                      Icon(Icons.check_rounded, size: 14, color: fgColor),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      chip.label,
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
