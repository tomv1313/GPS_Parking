import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../core/street_links.dart';
import '../../data/preferences_repository.dart';

/// Quick street-level & aerial inspection bar mirroring Web `StreetInspectBar.tsx`:
/// - Copyable localized Address and Coordinates (Decimal / DMS) chips
/// - Caption row + optional `Mapillary (CC BY-SA 4.0)` attribution
/// - Zero-cost external viewers: Street View, Mapillary, KartaView, Satellite, Mapa BA
///   (plus optional preferred external navigation app directions).
class StreetInspectBar extends StatelessWidget {
  const StreetInspectBar({
    super.key,
    required this.lat,
    required this.lng,
    required this.onOpenExternalUrl,
    this.address,
    this.caption,
    this.showMapillaryAttribution = false,
    this.showDirections = true,
    this.travelMode = 'driving',
    this.preferredNavApp = PreferredNavApp.ask,
    this.onCalculateRoute,
    this.routeLoading = false,
    this.onCopied,
    this.lang = AppLang.es,
    this.coordinateFormat = CoordinateFormat.decimal,
  });

  final double lat;
  final double lng;
  final String? address;
  final String? caption;
  final bool showMapillaryAttribution;
  final bool showDirections;
  final String travelMode;
  final PreferredNavApp preferredNavApp;
  final VoidCallback? onCalculateRoute;
  final bool routeLoading;
  final void Function(String url, String label) onOpenExternalUrl;
  final void Function(String label, String value)? onCopied;
  final AppLang lang;
  final CoordinateFormat coordinateFormat;

  void _copy(BuildContext context, ParkingStrings tr, String label, String value) {
    final clean = value.trim();
    if (clean.isEmpty) return;
    Clipboard.setData(ClipboardData(text: clean));
    HapticFeedback.mediumImpact();
    if (onCopied != null) {
      onCopied!(label, clean);
      return;
    }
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(lang);
    final links = buildStreetInspectLinks(lat, lng, langCode: lang.code);
    final coordsText = formatCoordinates(lat, lng, format: coordinateFormat);
    final cleanAddress = (address ?? '').trim();
    final effectiveCaption = caption ?? tr.s('streetInspectCaption');
    final addrLabel = tr.s('addressLabel');
    final locLabel = tr.s('locationLabel');

    return Container(
      key: const ValueKey('street-inspect-bar'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              if (cleanAddress.isNotEmpty)
                _CopyChip(
                  key: const ValueKey('street-inspect-copy-address'),
                  prefix: addrLabel,
                  value: cleanAddress,
                  tooltip: tr.s('copyHint', {'label': addrLabel.toLowerCase()}),
                  onCopy: () => _copy(context, tr, addrLabel, cleanAddress),
                ),
              _CopyChip(
                key: const ValueKey('street-inspect-copy-coords'),
                prefix: locLabel,
                value: coordsText,
                tooltip: tr.s('copyHint', {'label': locLabel.toLowerCase()}),
                onCopy: () => _copy(context, tr, locLabel, coordsText),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                Icons.visibility_outlined,
                size: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  effectiveCaption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (showMapillaryAttribution) ...[
                const SizedBox(width: 6),
                Text(
                  'Mapillary (CC BY-SA 4.0)',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (onCalculateRoute != null) ...[
                  _InspectLinkChip(
                    key: const ValueKey('street-inspect-route-in-app'),
                    icon: Icons.alt_route_rounded,
                    label: routeLoading
                        ? tr.s('routeCalculating')
                        : tr.s('routeOnMapBtn'),
                    highlighted: true,
                    showExternalIcon: false,
                    onTap: routeLoading ? () {} : onCalculateRoute!,
                  ),
                  const SizedBox(width: 6),
                ],
                if (showDirections) ...[
                  Builder(
                    builder: (_) {
                      final nav = buildPreferredNavLink(
                        lat,
                        lng,
                        preferredNavAppKey: preferredNavApp.key,
                        travelMode: travelMode,
                      );
                      return _InspectLinkChip(
                        key: const ValueKey('street-inspect-directions'),
                        icon: Icons.directions_rounded,
                        label: '${tr.s('directionsBtn')} · ${nav.label}',
                        highlighted: onCalculateRoute == null,
                        onTap: () => onOpenExternalUrl(nav.url, nav.label),
                      );
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                for (var i = 0; i < links.length; i += 1) ...[
                  if (i > 0) const SizedBox(width: 6),
                  _InspectLinkChip(
                    key: ValueKey('street-inspect-${links[i].id.value}'),
                    icon: switch (links[i].id) {
                      StreetInspectLinkId.streetview =>
                        Icons.streetview_rounded,
                      StreetInspectLinkId.mapillary =>
                        Icons.photo_camera_outlined,
                      StreetInspectLinkId.kartaview =>
                        Icons.panorama_horizontal_outlined,
                      StreetInspectLinkId.satellite =>
                        Icons.satellite_alt_rounded,
                      StreetInspectLinkId.mapaba => Icons.map_outlined,
                    },
                    label: links[i].id == StreetInspectLinkId.satellite
                        ? tr.s('satelliteBtn')
                        : links[i].label,
                    tooltip: links[i].title,
                    onTap: () => onOpenExternalUrl(
                      links[i].href,
                      links[i].id == StreetInspectLinkId.satellite
                          ? tr.s('satelliteBtn')
                          : links[i].label,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CopyChip extends StatelessWidget {
  const _CopyChip({
    super.key,
    required this.prefix,
    required this.value,
    required this.tooltip,
    required this.onCopy,
  });

  final String prefix;
  final String value;
  final String tooltip;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onCopy,
          onLongPress: onCopy,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.content_copy_rounded,
                  size: 11,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    '$prefix: $value',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InspectLinkChip extends StatelessWidget {
  const _InspectLinkChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tooltip,
    this.highlighted = false,
    this.showExternalIcon = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? tooltip;
  final bool highlighted;
  final bool showExternalIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = highlighted
        ? theme.colorScheme.primaryContainer
        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7);
    final fg = highlighted
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;
    final chip = Material(
      color: bg,
      shape: StadiumBorder(
        side: BorderSide(
          color: highlighted
              ? theme.colorScheme.primary.withValues(alpha: 0.45)
              : theme.colorScheme.outlineVariant,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (showExternalIcon) ...[
                const SizedBox(width: 3),
                Icon(
                  Icons.open_in_new_rounded,
                  size: 10.5,
                  color: fg.withValues(alpha: 0.75),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: chip);
    }
    return chip;
  }
}
