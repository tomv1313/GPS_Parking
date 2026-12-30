/// Zero-cost deep links to street-level imagery, aerial/official CABA viewers,
/// navigation, and Blinkay payment app/web fallback.
library;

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

/// Build zero-cost deep links to street-level imagery and aerial/official CABA
/// viewers at the exact clicked/selected coordinate.
List<StreetInspectLink> buildStreetInspectLinks(double lat, double lng) {
  final latStr = lat.toStringAsFixed(6);
  final lngStr = lng.toStringAsFixed(6);

  return [
    StreetInspectLink(
      id: StreetInspectLinkId.streetview,
      label: 'Street View',
      title: 'Abrir panorama 360° en Google Street View',
      href:
          'https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=$latStr,$lngStr',
    ),
    StreetInspectLink(
      id: StreetInspectLinkId.mapillary,
      label: 'Mapillary',
      title: 'Ver fotos callejeras abiertas en Mapillary (CC BY-SA 4.0)',
      href:
          'https://www.mapillary.com/app/?lat=$latStr&lng=$lngStr&z=19&focus=photo',
    ),
    StreetInspectLink(
      id: StreetInspectLinkId.kartaview,
      label: 'KartaView',
      title: 'Ver fotos callejeras en KartaView (CC BY-SA)',
      href: 'https://kartaview.org/map/@$latStr,$lngStr,18z',
    ),
    StreetInspectLink(
      id: StreetInspectLinkId.satellite,
      label: 'Satélite',
      title:
          'Ver vista aérea satelital en Google Maps (dársenas, plazas y entradas)',
      href: 'https://www.google.com/maps/@$latStr,$lngStr,19z/data=!3m1!1e3',
    ),
    StreetInspectLink(
      id: StreetInspectLinkId.mapaba,
      label: 'Mapa BA',
      title: 'Abrir ubicación en Mapa Interactivo de Buenos Aires (GCBA)',
      href:
          'https://mapa.buenosaires.gob.ar/mapas/?lat=$latStr&lng=$lngStr&zl=18&modo=transporte',
    ),
  ];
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
    playStoreUrl: blinkayPlayStoreUrl,
    normalizedAddress: (trimmed != null && trimmed.isNotEmpty) ? trimmed : null,
  );
}

String buildGoogleMapsDirectionsUrl(
  double lat,
  double lng, {
  String travelMode = 'walking',
}) {
  final latStr = lat.toStringAsFixed(6);
  final lngStr = lng.toStringAsFixed(6);
  return 'https://www.google.com/maps/dir/?api=1&destination=$latStr,$lngStr&travelmode=$travelMode';
}

({String url, String label}) buildPreferredNavLink(
  double lat,
  double lng, {
  String preferredNavAppKey = 'ask',
  String travelMode = 'driving',
}) {
  final latStr = lat.toStringAsFixed(6);
  final lngStr = lng.toStringAsFixed(6);
  return switch (preferredNavAppKey) {
    'waze' => (
        url: 'https://waze.com/ul?ll=$latStr,$lngStr&navigate=yes',
        label: 'Waze',
      ),
    'organic_maps' => (
        url: 'https://omaps.app/?v=1&ll=$latStr,$lngStr&n=Baquia',
        label: 'Organic Maps',
      ),
    'osmand' => (
        url: 'https://osmand.net/map?pin=$latStr,$lngStr#17/$latStr/$lngStr',
        label: 'OsmAnd',
      ),
    'google_maps' => (
        url: buildGoogleMapsDirectionsUrl(lat, lng, travelMode: travelMode),
        label: 'Google Maps',
      ),
    _ => (
        url: 'geo:$latStr,$lngStr?q=$latStr,$lngStr',
        label: 'Maps',
      ),
  };
}

