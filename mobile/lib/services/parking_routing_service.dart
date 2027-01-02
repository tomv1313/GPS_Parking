import 'dart:math' as math;

import 'package:baquia_geo_services/baquia_geo_services.dart';
import 'package:http/http.dart' as http;

import '../data/preferences_repository.dart';
import '../domain/models/parking_models.dart';

enum ParkingRouteMode {
  driving('driving'),
  walking('walking');

  const ParkingRouteMode(this.value);
  final String value;
}

class ParkingRouteResult {
  const ParkingRouteResult({
    required this.origin,
    required this.destination,
    required this.destinationLabel,
    required this.mode,
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.provider,
    this.isStraightLineFallback = false,
    this.isToParkedCar = false,
  });

  final LngLat origin;
  final LngLat destination;
  final String destinationLabel;
  final ParkingRouteMode mode;
  final List<LngLat> points;
  final double distanceMeters;
  final double durationSeconds;
  final String provider;
  final bool isStraightLineFallback;
  final bool isToParkedCar;

  ({double west, double south, double east, double north}) get bounds {
    var west = origin.lng;
    var east = origin.lng;
    var south = origin.lat;
    var north = origin.lat;
    for (final p in [...points, origin, destination]) {
      if (p.lng < west) west = p.lng;
      if (p.lng > east) east = p.lng;
      if (p.lat < south) south = p.lat;
      if (p.lat > north) north = p.lat;
    }
    const minPad = 0.0012;
    final lngPad = math.max(minPad, (east - west) * 0.16);
    final latPad = math.max(minPad, (north - south) * 0.18);
    return (
      west: west - lngPad,
      south: south - latPad,
      east: east + lngPad,
      north: north + latPad,
    );
  }
}

/// Free OSM-backed in-app routing service for Baquía Estacionar, delegating
/// OSRM -> Valhalla cascade, quantized LRU cache, in-flight coalescing,
/// HTTP 429/5xx circuit breaker, and offline fallback to [BaquiaRoutingEngine].
class ParkingRoutingService {
  ParkingRoutingService({
    http.Client? httpClient,
    this.osrmBaseUrl = 'https://router.project-osrm.org',
    this.valhallaBaseUrl = 'https://valhalla1.openstreetmap.de',
    this.timeout = const Duration(seconds: 8),
    int Function()? nowMsProvider,
  }) : _engine = BaquiaRoutingEngine(
          httpClient: httpClient,
          osrmBaseUrl: osrmBaseUrl,
          valhallaBaseUrl: valhallaBaseUrl,
          timeout: timeout,
          userAgent:
              'BaquiaEstacionar/1.0 (https://github.com/tomv1313/GPS_Parking)',
          cacheTtl: const Duration(minutes: 3),
          maxCacheEntries: 24,
          clock: nowMsProvider == null
              ? null
              : () => DateTime.fromMillisecondsSinceEpoch(
                    nowMsProvider(),
                    isUtc: true,
                  ),
        );

  final BaquiaRoutingEngine _engine;
  final String osrmBaseUrl;
  final String valhallaBaseUrl;
  final Duration timeout;

  void dispose() {
    _engine.dispose();
  }

  static BaquiaRouteProfile _toProfile(ParkingRouteMode mode) =>
      mode == ParkingRouteMode.walking
          ? BaquiaRouteProfile.walking
          : BaquiaRouteProfile.driving;

  static ParkingRouteResult _fromBaquiaRoute(
    BaquiaRouteResult route, {
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    required bool isToParkedCar,
  }) {
    return ParkingRouteResult(
      origin: origin,
      destination: destination,
      destinationLabel: destinationLabel,
      mode: mode,
      points: route.points
          .map((c) => LngLat(c.lng, c.lat))
          .toList(growable: false),
      distanceMeters: route.distanceMeters,
      durationSeconds: route.durationSeconds,
      provider: route.provider,
      isStraightLineFallback: route.isStraightLineFallback,
      isToParkedCar: isToParkedCar,
    );
  }

  Future<ParkingRouteResult> calculateRoute({
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    bool offlineMode = false,
    bool isToParkedCar = false,
  }) async {
    final route = await _engine.calculateRoute(
      origin: BaquiaCoord(origin.lat, origin.lng),
      destination: BaquiaCoord(destination.lat, destination.lng),
      profile: _toProfile(mode),
      offlineMode: offlineMode,
      allowStraightLineFallback: false,
    );
    if (route == null || route.isStraightLineFallback) {
      return buildStraightLineFallback(
        origin: origin,
        destination: destination,
        destinationLabel: destinationLabel,
        mode: mode,
        isToParkedCar: isToParkedCar,
      );
    }
    return _fromBaquiaRoute(
      route,
      origin: origin,
      destination: destination,
      destinationLabel: destinationLabel,
      mode: mode,
      isToParkedCar: isToParkedCar,
    );
  }

  static ParkingRouteResult? parseOsrmGeoJson(
    String raw, {
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    bool isToParkedCar = false,
  }) {
    final parsed = BaquiaRouteParsers.parseOsrmResponse(
      raw,
      profile: _toProfile(mode),
    );
    if (parsed == null) return null;
    return _fromBaquiaRoute(
      parsed,
      origin: origin,
      destination: destination,
      destinationLabel: destinationLabel,
      mode: mode,
      isToParkedCar: isToParkedCar,
    );
  }

  static ParkingRouteResult? parseValhallaJson(
    String raw, {
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    bool isToParkedCar = false,
  }) {
    final parsed = BaquiaRouteParsers.parseValhallaResponse(
      raw,
      profile: _toProfile(mode),
    );
    if (parsed == null) return null;
    return _fromBaquiaRoute(
      parsed,
      origin: origin,
      destination: destination,
      destinationLabel: destinationLabel,
      mode: mode,
      isToParkedCar: isToParkedCar,
    );
  }

  static ParkingRouteResult buildStraightLineFallback({
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    bool isToParkedCar = false,
  }) {
    final dist = haversineRouteMeters(origin, destination);
    return ParkingRouteResult(
      origin: origin,
      destination: destination,
      destinationLabel: destinationLabel,
      mode: mode,
      points: [origin, destination],
      distanceMeters: dist,
      durationSeconds: estimateDurationSeconds(dist, mode),
      provider: 'straight_line',
      isStraightLineFallback: true,
      isToParkedCar: isToParkedCar,
    );
  }

  static double haversineRouteMeters(LngLat a, LngLat b) {
    return baquiaHaversineMeters(
      BaquiaCoord(a.lat, a.lng),
      BaquiaCoord(b.lat, b.lng),
    );
  }

  static double estimateDurationSeconds(double meters, ParkingRouteMode mode) {
    final speedMps = mode == ParkingRouteMode.walking ? 1.33 : 6.1;
    return math.max(30.0, meters / speedMps);
  }

  static List<LngLat> decodePolyline6(String encoded) {
    return BaquiaRouteParsers.decodePolyline(encoded, precision: 6)
        .map((c) => LngLat(c.lng, c.lat))
        .toList(growable: false);
  }
}

String formatRouteDistance(
  double meters, {
  UnitSystem unitSystem = UnitSystem.metric,
}) {
  if (unitSystem == UnitSystem.imperial) {
    final miles = meters / 1609.344;
    if (miles < 0.1) {
      final feet = meters * 3.28084;
      return '${math.max(30, (feet / 10).round() * 10)} ft';
    }
    return '${miles.toStringAsFixed(1)} mi';
  }
  if (meters < 1000) {
    return '${math.max(10, (meters / 10).round() * 10)} m';
  }
  return '${(meters / 1000).toStringAsFixed(1)} km';
}

String formatRouteDuration(double seconds) {
  final mins = math.max(1, (seconds / 60).round());
  if (mins < 60) return '$mins min';
  final h = mins ~/ 60;
  final rem = mins % 60;
  return rem == 0 ? '$h h' : '$h h $rem min';
}
