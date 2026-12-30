import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models/parking_models.dart';

/// Local preference persistence (theme, stay duration, reminder lead minutes,
/// nearby radius filter, accessibility, visible layer chips, offline mode, and
/// last CABA map viewport), ported with full parity from `src/core/preferences.ts`.

class MapViewport {
  const MapViewport({
    required this.lng,
    required this.lat,
    required this.zoom,
  });

  final double lng;
  final double lat;
  final double zoom;

  Map<String, dynamic> toJson() => {
        'lng': lng,
        'lat': lat,
        'zoom': zoom,
      };

  @override
  bool operator ==(Object other) =>
      other is MapViewport &&
      other.lng == lng &&
      other.lat == lat &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(lng, lat, zoom);

  @override
  String toString() => 'MapViewport(lng: $lng, lat: $lat, zoom: $zoom)';
}

enum UiScale {
  normal('normal'),
  large('large'),
  xlarge('xlarge');

  const UiScale(this.value);
  final String value;

  static UiScale? tryFromString(String? raw) {
    for (final v in UiScale.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum NearbyAnchorMode {
  auto('auto'),
  gps('gps'),
  search('search'),
  center('center');

  const NearbyAnchorMode(this.value);
  final String value;

  static NearbyAnchorMode? tryFromString(String? raw) {
    for (final v in NearbyAnchorMode.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

class StoredPreferences {
  const StoredPreferences({
    this.darkMode,
    this.stayHours,
    this.remEnabled,
    this.remLeadMin,
    this.mapView,
    this.nearbyEnabled,
    this.nearbyRadiusMeters,
    this.nearbyAnchor,
    this.visibleLayerChips,
    this.layerChipsVersion,
    this.uiScale,
    this.highContrast,
    this.colorblindFriendly,
    this.highlightSelectedElement,
    this.reducedMotion,
    this.hapticAlerts,
    this.soundAlerts,
    this.offlineMode,
  });

  final bool? darkMode;
  final int? stayHours;
  final bool? remEnabled;
  final int? remLeadMin;
  final MapViewport? mapView;
  final bool? nearbyEnabled;
  final int? nearbyRadiusMeters;
  final NearbyAnchorMode? nearbyAnchor;
  final List<LayerChipKey>? visibleLayerChips;
  final int? layerChipsVersion;
  final UiScale? uiScale;
  final bool? highContrast;
  final bool? colorblindFriendly;
  final bool? highlightSelectedElement;
  final bool? reducedMotion;
  final bool? hapticAlerts;
  final bool? soundAlerts;
  final bool? offlineMode;

  bool get isEmpty => toJson().isEmpty;

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{};
    if (darkMode != null) out['darkMode'] = darkMode;
    if (stayHours != null) out['stayHours'] = stayHours;
    if (remEnabled != null) out['remEnabled'] = remEnabled;
    if (remLeadMin != null) out['remLeadMin'] = remLeadMin;
    if (mapView != null) out['mapView'] = mapView!.toJson();
    if (nearbyEnabled != null) out['nearbyEnabled'] = nearbyEnabled;
    if (nearbyRadiusMeters != null) {
      out['nearbyRadiusMeters'] = nearbyRadiusMeters;
    }
    if (nearbyAnchor != null) out['nearbyAnchor'] = nearbyAnchor!.value;
    if (visibleLayerChips != null) {
      out['visibleLayerChips'] =
          visibleLayerChips!.map((k) => k.key).toList(growable: false);
    }
    if (layerChipsVersion != null) {
      out['layerChipsVersion'] = layerChipsVersion;
    }
    if (uiScale != null) out['uiScale'] = uiScale!.value;
    if (highContrast != null) out['highContrast'] = highContrast;
    if (colorblindFriendly != null) {
      out['colorblindFriendly'] = colorblindFriendly;
    }
    if (highlightSelectedElement != null) {
      out['highlightSelectedElement'] = highlightSelectedElement;
    }
    if (reducedMotion != null) out['reducedMotion'] = reducedMotion;
    if (hapticAlerts != null) out['hapticAlerts'] = hapticAlerts;
    if (soundAlerts != null) out['soundAlerts'] = soundAlerts;
    if (offlineMode != null) out['offlineMode'] = offlineMode;
    return out;
  }

  StoredPreferences merge(StoredPreferences patch) {
    final mergedMap = <String, dynamic>{
      ...toJson(),
      ...patch.toJson(),
    };
    if (patch.visibleLayerChips != null) {
      mergedMap['layerChipsVersion'] = currentChipsVersion;
    }
    return sanitizePreferences(mergedMap);
  }
}

const String prefsStorageKey = 'baquia_prefs_v1';
const int currentChipsVersion = 3;
const List<LayerChipKey> _v2NewChips = [
  LayerChipKey.entornos,
  LayerChipKey.zonasRestringidas,
  LayerChipKey.extrasUrbanos,
];
const List<LayerChipKey> _v3NewChips = [
  LayerChipKey.delitoAutomotor,
  LayerChipKey.riesgoHidrico,
  LayerChipKey.cortesTransito,
  LayerChipKey.contenedores,
  LayerChipKey.playasPublicas,
  LayerChipKey.camarasControl,
  LayerChipKey.cargadoresEv,
  LayerChipKey.arboladoRiesgo,
  LayerChipKey.estadiosAcarreo,
];

const MapViewport defaultCabaView = MapViewport(
  lng: -58.4027,
  lat: -34.5917,
  zoom: 15,
);

MapViewport? _clampViewport(Object? raw) {
  if (raw is! Map) return null;
  final lng = _toFiniteDouble(raw['lng']);
  final lat = _toFiniteDouble(raw['lat']);
  final zoom = _toFiniteDouble(raw['zoom']);
  if (lng == null || lat == null || zoom == null) return null;
  if (lat < -34.72 || lat > -34.51 || lng < -58.55 || lng > -58.32) {
    return null;
  }
  return MapViewport(
    lng: double.parse(lng.toStringAsFixed(5)),
    lat: double.parse(lat.toStringAsFixed(5)),
    zoom: math.max(11.0, math.min(18.5, double.parse(zoom.toStringAsFixed(2)))),
  );
}

double? _toFiniteDouble(Object? raw) {
  if (raw is num) {
    final d = raw.toDouble();
    return d.isFinite ? d : null;
  }
  if (raw is String) {
    final d = double.tryParse(raw);
    return (d != null && d.isFinite) ? d : null;
  }
  return null;
}

StoredPreferences sanitizePreferences(Object? raw) {
  if (raw is! Map) return const StoredPreferences();

  final darkMode = raw['darkMode'] is bool ? raw['darkMode'] as bool : null;

  int? stayHours;
  final rawStay = raw['stayHours'];
  if (rawStay is num && rawStay.isFinite && rawStay >= 1 && rawStay <= 24) {
    stayHours = rawStay.round();
  }

  final remEnabled =
      raw['remEnabled'] is bool ? raw['remEnabled'] as bool : null;

  int? remLeadMin;
  final rawLead = raw['remLeadMin'];
  if (rawLead is num && rawLead.isFinite && rawLead >= 5 && rawLead <= 720) {
    remLeadMin = rawLead.round();
  }

  final mapView = _clampViewport(raw['mapView']);

  final nearbyEnabled =
      raw['nearbyEnabled'] is bool ? raw['nearbyEnabled'] as bool : null;

  int? nearbyRadiusMeters;
  final rawRadius = raw['nearbyRadiusMeters'];
  if (rawRadius is num && rawRadius.isFinite) {
    final snapped = (rawRadius / 50).round() * 50;
    nearbyRadiusMeters = math.max(100, math.min(3000, snapped));
  }

  final nearbyAnchor = raw['nearbyAnchor'] is String
      ? NearbyAnchorMode.tryFromString(raw['nearbyAnchor'] as String)
      : null;

  final savedVer =
      raw['layerChipsVersion'] is num ? (raw['layerChipsVersion'] as num).toInt() : 1;

  List<LayerChipKey>? visibleLayerChips;
  int? layerChipsVersion;
  if (raw['visibleLayerChips'] is List) {
    final seen = <LayerChipKey>{};
    for (final item in raw['visibleLayerChips'] as List) {
      if (item is String) {
        final chip = LayerChipKey.tryFromKey(item);
        if (chip != null) seen.add(chip);
      }
    }
    if (savedVer < 2) {
      seen.addAll(_v2NewChips);
    }
    if (savedVer < 3) {
      seen.addAll(_v3NewChips);
    }
    visibleLayerChips =
        LayerChipKey.values.where(seen.contains).toList(growable: false);
    layerChipsVersion = currentChipsVersion;
  }

  final uiScale = raw['uiScale'] is String
      ? UiScale.tryFromString(raw['uiScale'] as String)
      : null;

  final highContrast =
      raw['highContrast'] is bool ? raw['highContrast'] as bool : null;
  final colorblindFriendly = raw['colorblindFriendly'] is bool
      ? raw['colorblindFriendly'] as bool
      : null;
  final highlightSelectedElement = raw['highlightSelectedElement'] is bool
      ? raw['highlightSelectedElement'] as bool
      : null;
  final reducedMotion =
      raw['reducedMotion'] is bool ? raw['reducedMotion'] as bool : null;
  final hapticAlerts =
      raw['hapticAlerts'] is bool ? raw['hapticAlerts'] as bool : null;
  final soundAlerts =
      raw['soundAlerts'] is bool ? raw['soundAlerts'] as bool : null;
  final offlineMode =
      raw['offlineMode'] is bool ? raw['offlineMode'] as bool : null;

  return StoredPreferences(
    darkMode: darkMode,
    stayHours: stayHours,
    remEnabled: remEnabled,
    remLeadMin: remLeadMin,
    mapView: mapView,
    nearbyEnabled: nearbyEnabled,
    nearbyRadiusMeters: nearbyRadiusMeters,
    nearbyAnchor: nearbyAnchor,
    visibleLayerChips: visibleLayerChips,
    layerChipsVersion: layerChipsVersion,
    uiScale: uiScale,
    highContrast: highContrast,
    colorblindFriendly: colorblindFriendly,
    highlightSelectedElement: highlightSelectedElement,
    reducedMotion: reducedMotion,
    hapticAlerts: hapticAlerts,
    soundAlerts: soundAlerts,
    offlineMode: offlineMode,
  );
}

String exportPreferencesJson(
  StoredPreferences prefs, {
  DateTime? exportedAt,
}) {
  final sanitized = sanitizePreferences(prefs.toJson());
  final payload = {
    'app': 'baquia-estacionar',
    'version': 1,
    'exportedAt': (exportedAt ?? DateTime.now().toUtc()).toIso8601String(),
    'preferences': sanitized.toJson(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

StoredPreferences parseImportedPreferencesJson(String text) {
  final dynamic parsed = jsonDecode(text);
  if (parsed is! Map) {
    throw const FormatException('Archivo de configuración inválido.');
  }
  final source = parsed['preferences'] is Map ? parsed['preferences'] : parsed;
  final sanitized = sanitizePreferences(source);
  if (sanitized.isEmpty) {
    throw const FormatException(
      'El archivo no contiene preferencias válidas de Baquía Estacionar.',
    );
  }
  return sanitized;
}

class PreferencesRepository {
  PreferencesRepository(this._prefs);

  final SharedPreferences _prefs;

  static Future<PreferencesRepository> open() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferencesRepository(prefs);
  }

  StoredPreferences load() {
    try {
      final raw = _prefs.getString(prefsStorageKey);
      if (raw == null || raw.isEmpty) return const StoredPreferences();
      return sanitizePreferences(jsonDecode(raw));
    } catch (_) {
      return const StoredPreferences();
    }
  }

  Future<StoredPreferences> savePatch(StoredPreferences patch) async {
    final current = load();
    final merged = current.merge(patch);
    try {
      await _prefs.setString(prefsStorageKey, jsonEncode(merged.toJson()));
    } catch (_) {
      // Ignore storage write failures gracefully.
    }
    return merged;
  }

  Future<void> clear() async {
    await _prefs.remove(prefsStorageKey);
  }
}
