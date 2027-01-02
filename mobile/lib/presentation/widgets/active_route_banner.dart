import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../core/street_links.dart';
import '../../data/preferences_repository.dart';
import '../../services/parking_routing_service.dart';

/// Compact floating route summary card displayed over the map when an in-app
/// route (driving or walking to a selected element, or walking back to the
/// parked car) is active.
class ActiveRouteBanner extends StatelessWidget {
  const ActiveRouteBanner({
    super.key,
    required this.route,
    required this.onChangeMode,
    required this.onClose,
    this.onOpenExternalNav,
    this.loading = false,
    this.preferredNavApp = PreferredNavApp.ask,
    this.unitSystem = UnitSystem.metric,
    this.lang = AppLang.es,
  });

  final ParkingRouteResult route;
  final ValueChanged<ParkingRouteMode> onChangeMode;
  final VoidCallback onClose;
  final void Function(String url, String label)? onOpenExternalNav;
  final bool loading;
  final PreferredNavApp preferredNavApp;
  final UnitSystem unitSystem;
  final AppLang lang;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tr = ParkingStrings(lang);

    final isWalk = route.mode == ParkingRouteMode.walking;
    final accent = route.isToParkedCar
        ? const Color(0xFFFF0080)
        : (isWalk ? const Color(0xFF059669) : const Color(0xFF2563EB));

    final title = route.isToParkedCar
        ? tr.s('routeToParkedCarTitle')
        : tr.s('routeToSelectedTitle', {'dest': route.destinationLabel});
    final distText =
        formatRouteDistance(route.distanceMeters, unitSystem: unitSystem);
    final durText = formatRouteDuration(route.durationSeconds);

    final nav = buildPreferredNavLink(
      route.destination.lat,
      route.destination.lng,
      preferredNavAppKey: preferredNavApp.key,
      travelMode: route.mode.value,
    );

    return Card(
      key: const ValueKey('active-route-banner'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      elevation: 6,
      color: isDark ? const Color(0xF50F172A) : const Color(0xFAFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accent, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isWalk
                        ? Icons.directions_walk_rounded
                        : Icons.directions_car_rounded,
                    size: 16,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '$distText · $durText',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (route.isStraightLineFallback)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                tr.s('routeOfflineStraightLine'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      theme.colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                IconButton(
                  key: const ValueKey('active-route-close-btn'),
                  tooltip: tr.s('routeClearTooltip'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    key: const ValueKey('active-route-mode-drive'),
                    avatar: const Icon(Icons.directions_car_rounded, size: 15),
                    label: Text(tr.s('routeDriveMode')),
                    selected: !isWalk,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) {
                      if (isWalk && !loading) {
                        onChangeMode(ParkingRouteMode.driving);
                      }
                    },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    key: const ValueKey('active-route-mode-walk'),
                    avatar: const Icon(Icons.directions_walk_rounded, size: 15),
                    label: Text(tr.s('routeWalkMode')),
                    selected: isWalk,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) {
                      if (!isWalk && !loading) {
                        onChangeMode(ParkingRouteMode.walking);
                      }
                    },
                  ),
                  if (onOpenExternalNav != null) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('active-route-external-nav-btn'),
                      onPressed: () => onOpenExternalNav!(nav.url, nav.label),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 14),
                      label: Text(
                        tr.s('routeExternalNavBtn', {'app': nav.label}),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
