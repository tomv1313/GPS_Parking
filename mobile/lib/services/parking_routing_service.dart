import 'dart:convert';
import 'dart:math' as math;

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

class _CachedRoute {
  const _CachedRoute(this.result, this.savedAtMs);
  final ParkingRouteResult result;
  final int savedAtMs;
}

/// Free OSM-backed in-app routing service for Baquía Estacionar (OSRM -> Valhalla
/// cascade with instant offline straight-line fallback).
class ParkingRoutingService {
  ParkingRoutingService({
    http.Client? httpClient,
    this.osrmBaseUrl = 'https://router.project-osrm.org',
    this.valhallaBaseUrl = 'https://valhalla1.openstreetmap.de',
    this.timeout = const Duration(seconds: 8),
    int Function()? nowMsProvider,
  })  : _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _nowMs = nowMsProvider ?? (() => DateTime.now().millisecondsSinceEpoch);

  final http.Client _client;
  final bool _ownsClient;
  final String osrmBaseUrl;
  final String valhallaBaseUrl;
  final Duration timeout;
  final int Function() _nowMs;

  static const int _cacheTtlMs = 3 * 60 * 1000;
  static const int _maxCacheEntries = 24;
  final Map<String, _CachedRoute> _cache = {};

  static const Map<String, String> _headers = {
    'Accept': 'application/json',
    'User-Agent': 'BaquiaEstacionar/1.0 (https://github.com/tomv1313/GPS_Parking)',
  };

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Future<ParkingRouteResult> calculateRoute({
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    bool offlineMode = false,
    bool isToParkedCar = false,
  }) async {
    final key = _cacheKey(origin, destination, mode);
    final now = _nowMs();
    final cached = _cache[key];
    if (cached != null && now - cached.savedAtMs < _cacheTtlMs) {
      return ParkingRouteResult(
        origin: origin,
        destination: destination,
        destinationLabel: destinationLabel,
        mode: mode,
        points: cached.result.points,
        distanceMeters: cached.result.distanceMeters,
        durationSeconds: cached.result.durationSeconds,
        provider: cached.result.provider,
        isStraightLineFallback: cached.result.isStraightLineFallback,
        isToParkedCar: isToParkedCar,
      );
    }

    if (!offlineMode) {
      final osrm = await _tryOsrm(
        origin: origin,
        destination: destination,
        destinationLabel: destinationLabel,
        mode: mode,
        isToParkedCar: isToParkedCar,
      );
      if (osrm != null) {
        _putCache(key, osrm, now);
        return osrm;
      }

      final valhalla = await _tryValhalla(
        origin: origin,
        destination: destination,
        destinationLabel: destinationLabel,
        mode: mode,
        isToParkedCar: isToParkedCar,
      );
      if (valhalla != null) {
        _putCache(key, valhalla, now);
        return valhalla;
      }
    }

    return buildStraightLineFallback(
      origin: origin,
      destination: destination,
      destinationLabel: destinationLabel,
      mode: mode,
      isToParkedCar: isToParkedCar,
    );
  }

  Future<ParkingRouteResult?> _tryOsrm({
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    required bool isToParkedCar,
  }) async {
    final profile = mode == ParkingRouteMode.walking ? 'foot' : 'driving';
    final coords =
        '${origin.lng.toStringAsFixed(5)},${origin.lat.toStringAsFixed(5)};${destination.lng.toStringAsFixed(5)},${destination.lat.toStringAsFixed(5)}';
    final uri = Uri.parse(
      '$osrmBaseUrl/route/v1/$profile/$coords?overview=full&geometries=geojson&steps=false&alternatives=false',
    );
    try {
      final resp = await _client.get(uri, headers: _headers).timeout(timeout);
      if (resp.statusCode != 200) return null;
      return parseOsrmGeoJson(
        resp.body,
        origin: origin,
        destination: destination,
        destinationLabel: destinationLabel,
        mode: mode,
        isToParkedCar: isToParkedCar,
      );
    } catch (_) {
      return null;
    }
  }

  Future<ParkingRouteResult?> _tryValhalla({
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    required bool isToParkedCar,
  }) async {
    final costing = mode == ParkingRouteMode.walking ? 'pedestrian' : 'auto';
    final uri = Uri.parse('$valhallaBaseUrl/route');
    final body = jsonEncode({
      'locations': [
        {
          'lat': double.parse(origin.lat.toStringAsFixed(5)),
          'lon': double.parse(origin.lng.toStringAsFixed(5)),
        },
        {
          'lat': double.parse(destination.lat.toStringAsFixed(5)),
          'lon': double.parse(destination.lng.toStringAsFixed(5)),
        },
      ],
      'costing': costing,
      'directions_options': const {
        'units': 'kilometers',
        'directions_type': 'none',
      },
    });
    try {
      final resp = await _client
          .post(
            uri,
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(timeout);
      if (resp.statusCode != 200) return null;
      return parseValhallaJson(
        resp.body,
        origin: origin,
        destination: destination,
        destinationLabel: destinationLabel,
        mode: mode,
        isToParkedCar: isToParkedCar,
      );
    } catch (_) {
      return null;
    }
  }

  static ParkingRouteResult? parseOsrmGeoJson(
    String raw, {
    required LngLat origin,
    required LngLat destination,
    required String destinationLabel,
    required ParkingRouteMode mode,
    bool isToParkedCar = false,
  }) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    final routes = decoded['routes'];
    if (routes is! List || routes.isEmpty) return null;
    final first = routes.first;
    if (first is! Map<String, dynamic>) return null;
    final geom = first['geometry'];
    if (geom is! Map<String, dynamic>) return null;
    final coords = geom['coordinates'];
    if (coords is! List || coords.length < 2) return null;

    final pts = <LngLat>[];
    for (final c in coords) {
      if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
        pts.add(LngLat((c[0] as num).toDouble(), (c[1] as num).toDouble()));
      }
    }
    if (pts.length < 2) return null;

    final dist = (first['distance'] as num?)?.toDouble() ??
        haversineRouteMeters(origin, destination);
    final dur = (first['duration'] as num?)?.toDouble() ??
        estimateDurationSeconds(dist, mode);

    return ParkingRouteResult(
      origin: origin,
      destination: destination,
      destinationLabel: destinationLabel,
      mode: mode,
      points: pts,
      distanceMeters: dist,
      durationSeconds: dur,
      provider: 'osrm',
      isStraightLineFallback: false,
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
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    final trip = decoded['trip'];
    if (trip is! Map<String, dynamic>) return null;
    final summary = trip['summary'] as Map<String, dynamic>? ?? const {};
    final legs = trip['legs'] as List<dynamic>? ?? const [];

    final pts = <LngLat>[];
    for (final leg in legs) {
      if (leg is! Map<String, dynamic>) continue;
      final shape = leg['shape'];
      if (shape is! String || shape.isEmpty) continue;
      final legPts = decodePolyline6(shape);
      if (pts.isNotEmpty && legPts.isNotEmpty) {
        pts.addAll(legPts.skip(1));
      } else {
        pts.addAll(legPts);
      }
    }
    if (pts.length < 2) return null;

    final lengthKm = (summary['length'] as num?)?.toDouble() ?? 0.0;
    final dist =
        lengthKm > 0 ? lengthKm * 1000.0 : haversineRouteMeters(origin, destination);
    final dur = (summary['time'] as num?)?.toDouble() ??
        estimateDurationSeconds(dist, mode);

    return ParkingRouteResult(
      origin: origin,
      destination: destination,
      destinationLabel: destinationLabel,
      mode: mode,
      points: pts,
      distanceMeters: dist,
      durationSeconds: dur,
      provider: 'valhalla',
      isStraightLineFallback: false,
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
    const r = 6371000.0;
    final dLat = (b.lat - a.lat) * math.pi / 180.0;
    final dLng = (b.lng - a.lng) * math.pi / 180.0;
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(a.lat * math.pi / 180.0) *
            math.cos(b.lat * math.pi / 180.0) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  }

  static double estimateDurationSeconds(double meters, ParkingRouteMode mode) {
    final speedMps = mode == ParkingRouteMode.walking ? 1.33 : 6.1;
    return math.max(30.0, meters / speedMps);
  }

  static List<LngLat> decodePolyline6(String encoded) {
    final pts = <LngLat>[];
    var index = 0;
    var lat = 0;
    var lng = 0;
    while (index < encoded.length) {
      var shift = 0;
      var result = 0;
      int b;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final dLat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dLat;

      shift = 0;
      result = 0;
      if (index >= encoded.length) break;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final dLng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dLng;

      pts.add(LngLat(lng / 1e6, lat / 1e6));
    }
    return pts;
  }

  void _putCache(String key, ParkingRouteResult res, int now) {
    _cache.remove(key);
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = _CachedRoute(res, now);
  }

  static String _cacheKey(LngLat a, LngLat b, ParkingRouteMode mode) {
    String q4(LngLat p) => '${p.lat.toStringAsFixed(4)},${p.lng.toStringAsFixed(4)}';
    return '${mode.value}|${q4(a)}>${q4(b)}';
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
