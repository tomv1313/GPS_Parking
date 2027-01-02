import 'dart:async';
import 'dart:convert';

import 'package:baquia_core/baquia_core.dart';
import 'package:baquia_geo_services/baquia_geo_services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n/parking_strings.dart';
import '../domain/models/parking_models.dart';

const String geocodeCacheKey = 'baquia_geocode_cache_v1';
const int geocodeCacheTtlMs = 14 * 24 * 3600 * 1000;
const int geocodeCacheMaxEntries = 50;

class ParkingSearchAnchor {
  const ParkingSearchAnchor({
    required this.lng,
    required this.lat,
    required this.label,
    this.isBarrio = false,
  });

  final double lng;
  final double lat;
  final String label;
  final bool isBarrio;

  LngLat get lngLat => LngLat(lng, lat);

  @override
  bool operator ==(Object other) =>
      other is ParkingSearchAnchor &&
      other.lng == lng &&
      other.lat == lat &&
      other.label == label &&
      other.isBarrio == isBarrio;

  @override
  int get hashCode => Object.hash(lng, lat, label, isBarrio);
}

enum GeocodeStatus {
  barrioMatch,
  cachedAddress,
  onlineAddress,
  tooShort,
  offlineUnavailable,
  rateLimited,
  notFound,
  networkError,
}

class GeocodeResult {
  const GeocodeResult({
    required this.status,
    this.anchor,
    this.message,
  });

  final GeocodeStatus status;
  final ParkingSearchAnchor? anchor;
  final String? message;

  bool get hasAnchor => anchor != null;
}

/// Accent/diacritic-insensitive lowercase normalizer backed by `baquia_core`.
String normalizeSearchText(String raw) => normalizeBaquiaText(raw);

/// Instant local autocomplete against `barrios_index.json`, ranking prefix
/// matches ahead of substring matches.
List<BarrioIndexItem> filterBarrios(
  List<BarrioIndexItem> barrios,
  String query, {
  int limit = 6,
}) {
  final qNorm = normalizeSearchText(query);
  if (qNorm.isEmpty) {
    return barrios.take(limit).toList(growable: false);
  }
  final prefix = <BarrioIndexItem>[];
  final contains = <BarrioIndexItem>[];
  for (final b in barrios) {
    final norm = normalizeSearchText(b.name);
    if (norm.startsWith(qNorm)) {
      prefix.add(b);
    } else if (norm.contains(qNorm)) {
      contains.add(b);
    }
  }
  return [...prefix, ...contains].take(limit).toList(growable: false);
}

class _CachedGeocodeEntry {
  const _CachedGeocodeEntry({
    required this.lng,
    required this.lat,
    required this.ts,
  });

  final double lng;
  final double lat;
  final int ts;

  Map<String, dynamic> toJson() => {'lng': lng, 'lat': lat, 'ts': ts};

  static _CachedGeocodeEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final lng = raw['lng'];
    final lat = raw['lat'];
    final ts = raw['ts'];
    if (lng is! num || lat is! num || ts is! num) return null;
    final dLng = lng.toDouble();
    final dLat = lat.toDouble();
    if (!dLng.isFinite || !dLat.isFinite) return null;
    return _CachedGeocodeEntry(lng: dLng, lat: dLat, ts: ts.toInt());
  }
}

/// Local barrio + direct coordinates + bounded CABA Nominatim geocoding service
/// with persistent 14-day / max-50 cache, 1 req/s client throttle, and
/// `baquia_geo_services` [BaquiaCircuitBreaker] 429/5xx backoff.
class GeocodeService {
  GeocodeService({
    http.Client? httpClient,
    int Function()? nowMsProvider,
    Future<SharedPreferences> Function()? prefsProvider,
    this.enableRateLimitDelay = true,
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _nowMs = nowMsProvider ?? (() => DateTime.now().millisecondsSinceEpoch),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance {
    _nominatimBreaker = BaquiaCircuitBreaker(
      clock: () => DateTime.fromMillisecondsSinceEpoch(_nowMs(), isUtc: true),
      baseErrorSeconds: 15,
      baseRateLimitSeconds: 60,
      maxBackoffSeconds: 300,
    );
  }

  final http.Client _httpClient;
  final bool _ownsClient;
  final int Function() _nowMs;
  final Future<SharedPreferences> Function() _prefsProvider;
  final bool enableRateLimitDelay;

  int _lastNominatimAtMs = 0;
  late final BaquiaCircuitBreaker _nominatimBreaker;

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  Future<GeocodeResult> search({
    required String query,
    required List<BarrioIndexItem> barrios,
    required bool offlineMode,
    AppLang lang = AppLang.es,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const GeocodeResult(status: GeocodeStatus.tooShort);
    }

    // Instant offline match for direct lat,lng coordinates or pasted map URLs
    final directCoord = BaquiaCoordParser.parse(trimmed);
    if (directCoord != null &&
        directCoord.lat >= -34.72 &&
        directCoord.lat <= -34.51 &&
        directCoord.lng >= -58.55 &&
        directCoord.lng <= -58.32) {
      return GeocodeResult(
        status: GeocodeStatus.cachedAddress,
        anchor: ParkingSearchAnchor(
          lng: directCoord.lng,
          lat: directCoord.lat,
          label:
              '${directCoord.lat.toStringAsFixed(5)}, ${directCoord.lng.toStringAsFixed(5)}',
        ),
      );
    }

    final qNorm = normalizeSearchText(trimmed);
    final hasDigit = RegExp(r'\d').hasMatch(trimmed);
    final barrioMatch = _findBestBarrioMatch(barrios, qNorm);

    // Instant local barrio match when query has no house number
    if (barrioMatch != null && !hasDigit) {
      return GeocodeResult(
        status: GeocodeStatus.barrioMatch,
        anchor: ParkingSearchAnchor(
          lng: barrioMatch.center.lng,
          lat: barrioMatch.center.lat,
          label: barrioMatch.name,
          isBarrio: true,
        ),
      );
    }

    if (qNorm.length < 3) {
      return GeocodeResult(
        status: GeocodeStatus.tooShort,
        message: switch (lang) {
          AppLang.en => 'Type at least 3 letters or choose a neighborhood.',
          AppLang.pt => 'Digite pelo menos 3 letras ou escolha um bairro.',
          AppLang.es => 'Escribí al menos 3 letras o elegí un barrio.',
        },
      );
    }

    // Check persistent 14-day local cache first (works even offline)
    final cache = await _readCache();
    final hit = cache[qNorm];
    final now = _nowMs();
    if (hit != null && now - hit.ts < geocodeCacheTtlMs) {
      return GeocodeResult(
        status: GeocodeStatus.cachedAddress,
        anchor: ParkingSearchAnchor(lng: hit.lng, lat: hit.lat, label: trimmed),
      );
    }

    if (offlineMode) {
      if (barrioMatch != null) {
        return GeocodeResult(
          status: GeocodeStatus.barrioMatch,
          anchor: ParkingSearchAnchor(
            lng: barrioMatch.center.lng,
            lat: barrioMatch.center.lat,
            label: barrioMatch.name,
            isBarrio: true,
          ),
        );
      }
      return GeocodeResult(
        status: GeocodeStatus.offlineUnavailable,
        message: switch (lang) {
          AppLang.en =>
            'Offline mode is active: search by local neighborhood or disable it in Settings to geocode streets.',
          AppLang.pt =>
            'Modo offline ativo: pesquise por bairro local ou desative-o em Ajustes para geocodificar ruas.',
          AppLang.es =>
            'Modo sin conexión activo: buscá por barrio local o desactivalo en Ajustes para geocodificar calles.',
        },
      );
    }

    if (_nominatimBreaker.isOpen('nominatim')) {
      if (barrioMatch != null) {
        return GeocodeResult(
          status: GeocodeStatus.barrioMatch,
          anchor: ParkingSearchAnchor(
            lng: barrioMatch.center.lng,
            lat: barrioMatch.center.lat,
            label: barrioMatch.name,
            isBarrio: true,
          ),
        );
      }
      return GeocodeResult(
        status: GeocodeStatus.rateLimited,
        message: switch (lang) {
          AppLang.en => 'Search temporarily rate-limited. Wait a few seconds.',
          AppLang.pt => 'Busca temporariamente limitada. Aguarde alguns segundos.',
          AppLang.es => 'Buscador temporalmente limitado. Esperá unos segundos.',
        },
      );
    }

    try {
      if (enableRateLimitDelay && _lastNominatimAtMs > 0) {
        final waitMs = 1100 - (_nowMs() - _lastNominatimAtMs);
        if (waitMs > 0) {
          await Future<void>.delayed(Duration(milliseconds: waitMs));
        }
      }
      _lastNominatimAtMs = _nowMs();

      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'format': 'json',
        'limit': '1',
        'bounded': '1',
        'viewbox': '-58.532,-34.526,-58.334,-34.706',
        'q': '$trimmed, Ciudad Autónoma de Buenos Aires, Argentina',
      });

      final res = await _httpClient.get(
        uri,
        headers: const {
          'Accept': 'application/json',
          'User-Agent': 'BaquiaEstacionar/1.0 (Android; CABA Parking)',
        },
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode == 429 || res.statusCode == 403 || res.statusCode >= 500) {
        final retryAfter = parseRetryAfterHeader(res.headers['retry-after']);
        _nominatimBreaker.recordFailure(
          'nominatim',
          isRateLimited: res.statusCode == 429,
          retryAfter: retryAfter,
        );
        if (barrioMatch != null) {
          return GeocodeResult(
            status: GeocodeStatus.barrioMatch,
            anchor: ParkingSearchAnchor(
              lng: barrioMatch.center.lng,
              lat: barrioMatch.center.lat,
              label: barrioMatch.name,
              isBarrio: true,
            ),
          );
        }
        return GeocodeResult(
          status: GeocodeStatus.rateLimited,
          message: switch (lang) {
            AppLang.en => 'Address search is busy right now. Try again in a few seconds.',
            AppLang.pt => 'A busca de endereços está ocupada. Tente novamente em alguns segundos.',
            AppLang.es => 'El buscador de direcciones está ocupado. Probá en unos segundos.',
          },
        );
      }

      if (res.statusCode == 200) {
        _nominatimBreaker.recordSuccess('nominatim');
        final decoded = jsonDecode(res.body);
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
          final first = decoded.first as Map;
          final lng = double.tryParse((first['lon'] ?? '').toString());
          final lat = double.tryParse((first['lat'] ?? '').toString());
          if (lng != null && lat != null && lng.isFinite && lat.isFinite) {
            await _writeCache(qNorm, lng, lat);
            return GeocodeResult(
              status: GeocodeStatus.onlineAddress,
              anchor: ParkingSearchAnchor(lng: lng, lat: lat, label: trimmed),
            );
          }
        }
      }

      if (barrioMatch != null) {
        return GeocodeResult(
          status: GeocodeStatus.barrioMatch,
          anchor: ParkingSearchAnchor(
            lng: barrioMatch.center.lng,
            lat: barrioMatch.center.lat,
            label: barrioMatch.name,
            isBarrio: true,
          ),
        );
      }
      return GeocodeResult(
        status: GeocodeStatus.notFound,
        message: switch (lang) {
          AppLang.en => 'Could not find "$trimmed" inside Buenos Aires City.',
          AppLang.pt => 'Não encontramos "$trimmed" na Cidade de Buenos Aires.',
          AppLang.es => 'No encontramos "$trimmed" dentro de la Ciudad de Buenos Aires.',
        },
      );
    } catch (_) {
      if (barrioMatch != null) {
        return GeocodeResult(
          status: GeocodeStatus.barrioMatch,
          anchor: ParkingSearchAnchor(
            lng: barrioMatch.center.lng,
            lat: barrioMatch.center.lat,
            label: barrioMatch.name,
            isBarrio: true,
          ),
        );
      }
      return GeocodeResult(
        status: GeocodeStatus.networkError,
        message: switch (lang) {
          AppLang.en => 'Could not search right now. Check your connection or try a neighborhood.',
          AppLang.pt => 'Não foi possível buscar agora. Verifique sua conexão ou tente por bairro.',
          AppLang.es => 'No se pudo buscar ahora. Revisá tu conexión o probá por barrio.',
        },
      );
    }
  }

  BarrioIndexItem? _findBestBarrioMatch(
    List<BarrioIndexItem> barrios,
    String qNorm,
  ) {
    BarrioIndexItem? exact;
    BarrioIndexItem? prefix;
    BarrioIndexItem? substring;
    for (final b in barrios) {
      final norm = normalizeSearchText(b.name);
      if (norm == qNorm) {
        exact = b;
        break;
      }
      if (prefix == null && norm.startsWith(qNorm)) {
        prefix = b;
      } else if (substring == null && norm.contains(qNorm)) {
        substring = b;
      }
    }
    return exact ?? prefix ?? substring;
  }

  Future<Map<String, _CachedGeocodeEntry>> _readCache() async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(geocodeCacheKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, _CachedGeocodeEntry>{};
      for (final entry in decoded.entries) {
        final parsed = _CachedGeocodeEntry.tryFromJson(entry.value);
        if (parsed != null) {
          out[entry.key.toString()] = parsed;
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeCache(String key, double lng, double lat) async {
    try {
      final prefs = await _prefsProvider();
      final map = await _readCache();
      map[key] = _CachedGeocodeEntry(lng: lng, lat: lat, ts: _nowMs());
      if (map.length > geocodeCacheMaxEntries) {
        final sortedKeys = map.keys.toList()
          ..sort((a, b) => map[a]!.ts.compareTo(map[b]!.ts));
        final removeCount = map.length - geocodeCacheMaxEntries;
        for (var i = 0; i < removeCount; i++) {
          map.remove(sortedKeys[i]);
        }
      }
      final serialized = {
        for (final entry in map.entries) entry.key: entry.value.toJson(),
      };
      await prefs.setString(geocodeCacheKey, jsonEncode(serialized));
    } catch (_) {
      // Ignore storage write failures gracefully.
    }
  }
}
