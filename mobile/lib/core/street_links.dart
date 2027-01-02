/// Zero-cost deep links to street-level imagery, aerial/official CABA viewers,
/// navigation, and Blinkay payment app/web fallback — backed by
/// `baquia_geo_services` ([BaquiaExternalNav]).
library;

import 'package:baquia_geo_services/baquia_geo_services.dart';

const String blinkayAndroidPackage = 'com.integrapark.iparkmerel';
const String blinkayWebUrl = 'https://webapp.blinkay.app/';
const String blinkayPlayStoreUrl =
    'https://play.google.com/store/apps/details?id=$blinkayAndroidPackage';

enum StreetInspectLinkId {
  streetview('streetview'),
  mapillary('mapillary'),
  kartaview('kartaview'),
  satellite('satellite'),
  mapaba('mapaba');

  const StreetInspectLinkId(this.value);
  final String value;
}

class StreetInspectLink {
  const StreetInspectLink({
    required this.id,
    required this.label,
    required this.title,
    required this.href,
  });

  final StreetInspectLinkId id;
  final String label;
  final String title;
  final String href;
}

StreetInspectLinkId _mapViewerId(BaquiaStreetViewerId id) => switch (id) {
      BaquiaStreetViewerId.streetview => StreetInspectLinkId.streetview,
      BaquiaStreetViewerId.mapillary => StreetInspectLinkId.mapillary,
      BaquiaStreetViewerId.kartaview => StreetInspectLinkId.kartaview,
      BaquiaStreetViewerId.satellite => StreetInspectLinkId.satellite,
      BaquiaStreetViewerId.mapaba => StreetInspectLinkId.mapaba,
    };

/// Build zero-cost deep links to street-level imagery and aerial/official CABA
/// viewers at the exact clicked/selected coordinate.
List<StreetInspectLink> buildStreetInspectLinks(double lat, double lng) {
  return BaquiaExternalNav.buildStreetInspectLinks(
    BaquiaCoord(lat, lng),
    includeMapaBa: true,
  )
      .map(
        (link) => StreetInspectLink(
          id: _mapViewerId(link.id),
          label: link.label,
          title: link.id == BaquiaStreetViewerId.satellite
              ? 'Ver vista aérea satelital en Google Maps (dársenas, plazas y entradas)'
              : link.title,
          href: link.href,
        ),
      )
      .toList(growable: false);
}

class BlinkayLinks {
  const BlinkayLinks({
    required this.androidPackage,
    required this.webUrl,
    required this.playStoreUrl,
    this.normalizedAddress,
  });

  final String androidPackage;
  final String webUrl;
  final String playStoreUrl;
  final String? normalizedAddress;
}

BlinkayLinks buildBlinkayLinks({String? normalizedAddress}) {
  final trimmed = normalizedAddress?.trim();
  return BlinkayLinks(
    androidPackage: blinkayAndroidPackage,
    webUrl: blinkayWebUrl,
    playStoreUrl: BaquiaExternalNav.playStoreWebUrl(blinkayAndroidPackage),
    normalizedAddress: (trimmed != null && trimmed.isNotEmpty) ? trimmed : null,
  );
}

String buildGoogleMapsDirectionsUrl(
  double lat,
  double lng, {
  String travelMode = 'walking',
}) {
  return BaquiaExternalNav.buildPreferredWebNavLink(
    point: BaquiaCoord(lat, lng),
    app: BaquiaExternalNavApp.googleMaps,
    travelMode: travelMode,
  ).url;
}

({String url, String label}) buildPreferredNavLink(
  double lat,
  double lng, {
  String preferredNavAppKey = 'ask',
  String travelMode = 'driving',
}) {
  return BaquiaExternalNav.buildPreferredWebNavLink(
    point: BaquiaCoord(lat, lng),
    app: BaquiaExternalNavApp.fromWire(preferredNavAppKey),
    label: 'Baquia',
    travelMode: travelMode,
  );
}
