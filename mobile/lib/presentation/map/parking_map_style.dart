/// MapLibre style definitions, dynamic regime color calculations, all 13
/// PMTiles source-layer specs, visibility mapping, and tap feature resolution
/// for Baquía Estacionar, ported with full parity from `src/components/ParkingMap.tsx`.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:maplibre/maplibre.dart';

import '../../domain/parking_rules.dart';
import '../../services/parking_routing_service.dart';

const String styleUrlLight = 'https://tiles.openfreemap.org/styles/positron';
const String styleUrlDark = 'https://tiles.openfreemap.org/styles/dark';

const String cabaParkingSourceId = 'caba_parking';
const double cabaParkingMinZoom = 10.0;
const double cabaParkingMaxZoom = 15.0;
const List<double> cabaParkingBounds = [-58.5352, -34.7055, -58.3374, -34.5156];

const String communityReportsSourceId = 'community-reports';
const String parkedCarSourceId = 'parked-car';
const String selectedPointSourceId = 'selected-point';
const String userGpsSourceId = 'user-gps';
const String searchAnchorSourceId = 'search-anchor';
const String nearbyRadiusSourceId = 'nearby-radius';
const String residentMibaSourceId = 'resident-miba-radius';
const String activeRouteSourceId = 'active-route';

/// Bounding box around CABA + Gran Buenos Aires margin matching web `maxBounds`.
const GeoBox cabaMaxBounds = GeoBox(
  west: -58.72,
  south: -34.84,
  east: -58.18,
  north: -34.40,
);

/// All 25 `source-layer` names inside `caba_estacionamiento.pmtiles`.
const List<String> allPmtilesSourceLayers = [
  'zonas_tarifadas',
  'zonas_restringidas',
  'metrobus',
  'ciclovias',
  'vias_restringidas',
  'veredas',
  'paradas_colectivo_zonas',
  'pasos_nivel_zonas',
  'cajones_especiales',
  'garajes',
  'entornos_restriccion',
  'extras_urbanos',
  'mapillary_signs',
  'delito_automotor',
  'riesgo_hidrico',
  'cortes_obras',
  'contenedores',
  'playas_concesionadas',
  'camaras_control',
  'cargadores_ev',
  'arbolado_riesgo',
  'estadios_acarreo',
  'ochavas',
  'driveways',
  'reservas_5m',
];

/// Priority-ordered interactive style layers for tap detection (highest first).
const List<String> interactiveLayerIds = [
  'community-reports-circle',
  'estadios-acarreo-circle',
  'cargadores-ev-circle',
  'playas-concesionadas-circle',
  'camaras-control-circle',
  'cortes-obras-line',
  'entornos-circle',
  'extras-urbanos-circle',
  'ferias-line',
  'reservas-5m-circle',
  'mapillary-signs-circle',
  'driveways-circle',
  'ochavas-circle',
  'contenedores-circle',
  'garajes-circle',
  'cajones-circle',
  'paradas-zonas-line',
  'pasos-nivel-zonas-line',
  'veredas-solid',
  'veredas-dashed',
  'vias-restringidas-line',
  'estadios-acarreo-fill',
  'riesgo-hidrico-critico-fill',
  'riesgo-hidrico-monitoreo-fill',
  'riesgo-hidrico-cuenca-fill',
  'delito-automotor-fill',
  'arbolado-riesgo-fill',
  'zonas-restringidas-fill',
];

/// Polygon fill layers queried with exact tap point (instead of wide tap box)
/// to avoid selecting adjacent hexes or background polygons unintentionally.
const Set<String> polygonInteractiveLayerIds = {
  'estadios-acarreo-fill',
  'riesgo-hidrico-critico-fill',
  'riesgo-hidrico-monitoreo-fill',
  'riesgo-hidrico-cuenca-fill',
  'delito-automotor-fill',
  'arbolado-riesgo-fill',
  'zonas-restringidas-fill',
};

/// Layers queried in a wider box around a tapped vereda to collect nearby alerts.
const List<String> contextCheckLayerIds = [
  'entornos-circle',
  'pasos-nivel-zonas-line',
  'extras-urbanos-circle',
  'ferias-line',
  'vias-restringidas-line',
  'zonas-restringidas-fill',
];

class ParkingRegimeSnapshot {
  const ParkingRegimeSnapshot({
    required this.startMs,
    required this.stayHours,
    required this.aveWindow,
    required this.medWindow,
    required this.cajWindow,
    required this.centroWindow,
    required this.schoolWindow,
    required this.bancoWindow,
    required this.embajadaWindow,
    required this.feriaActiveDows,
    required this.feriaCrossingDows,
  });

  /// True during night hours in ART (20:00–05:59), used for day/night delito heatmap.
  bool get isNightTime {
    final h = toArtParts(startMs).hour;
    return h >= 20 || h < 6;
  }

  factory ParkingRegimeSnapshot.evaluate({
    required int startMs,
    required num stayHours,
    required Map<String, String> holidays,
  }) {
    final feriaStates = computeFeriaDowStates(startMs, stayHours);
    return ParkingRegimeSnapshot(
      startMs: startMs,
      stayHours: stayHours,
      aveWindow: evalRegimeWindow(RegimeType.ave, startMs, stayHours, holidays),
      medWindow: evalRegimeWindow(RegimeType.med, startMs, stayHours, holidays),
      cajWindow: evalRegimeWindow(RegimeType.caj, startMs, stayHours, holidays),
      centroWindow:
          evalRegimeWindow(RegimeType.centro, startMs, stayHours, holidays),
      schoolWindow:
          evalRegimeWindow(RegimeType.school, startMs, stayHours, holidays),
      bancoWindow:
          evalRegimeWindow(RegimeType.banco, startMs, stayHours, holidays),
      embajadaWindow:
          evalRegimeWindow(RegimeType.embajada, startMs, stayHours, holidays),
      feriaActiveDows: feriaStates.activeNowDows,
      feriaCrossingDows: feriaStates.crossingDows,
    );
  }

  final int startMs;
  final num stayHours;
  final RegimeWindowResult aveWindow;
  final RegimeWindowResult medWindow;
  final RegimeWindowResult cajWindow;
  final RegimeWindowResult centroWindow;
  final RegimeWindowResult schoolWindow;
  final RegimeWindowResult bancoWindow;
  final RegimeWindowResult embajadaWindow;
  final List<int> feriaActiveDows;
  final List<int> feriaCrossingDows;

  /// Compact key representing all visual regime flags so style updates only run
  /// when at least one regime state actually changed.
  String styleKey({
    required bool onlyMapillaryAlerts,
    required bool colorblindFriendly,
  }) {
    return [
      aveWindow.nowActive,
      aveWindow.crossesIntoActive,
      medWindow.nowActive,
      medWindow.crossesIntoActive,
      cajWindow.nowActive,
      cajWindow.crossesIntoActive,
      centroWindow.nowActive,
      centroWindow.crossesIntoActive,
      schoolWindow.nowActive,
      schoolWindow.crossesIntoActive,
      bancoWindow.nowActive,
      bancoWindow.crossesIntoActive,
      embajadaWindow.nowActive,
      embajadaWindow.crossesIntoActive,
      feriaActiveDows.join(','),
      feriaCrossingDows.join(','),
      onlyMapillaryAlerts,
      colorblindFriendly,
    ].join('|');
  }
}

class DynamicMapPalette {
  const DynamicMapPalette({
    required this.free24Color,
    required this.free45Color,
    required this.freeTempColor,
    required this.prohib24Color,
    required this.aveColor,
    required this.aveDashed,
    required this.medSimpleColor,
    required this.medProgColor,
    required this.medDashed,
    required this.cajAzulColor,
    required this.cajAzulStroke,
    required this.zoneFillSimple,
    required this.zoneFillProg,
    required this.zoneLineSimple,
    required this.zoneLineProg,
    required this.centroFill,
    required this.centroLine,
    required this.schoolColor,
    required this.bancoColor,
    required this.embajadaColor,
  });

  final String free24Color;
  final String free45Color;
  final String freeTempColor;
  final String prohib24Color;
  final String aveColor;
  final bool aveDashed;
  final String medSimpleColor;
  final String medProgColor;
  final bool medDashed;
  final String cajAzulColor;
  final String cajAzulStroke;
  final String zoneFillSimple;
  final String zoneFillProg;
  final String zoneLineSimple;
  final String zoneLineProg;
  final String centroFill;
  final String centroLine;
  final String schoolColor;
  final String bancoColor;
  final String embajadaColor;

  List<int> get solidRules => [
        0,
        2,
        4,
        if (!aveDashed) ...[1, 3],
        if (!medDashed) ...[5, 6],
      ];

  List<int> get dashedRules => [
        if (aveDashed) ...[1, 3],
        if (medDashed) ...[5, 6],
      ];
}

DynamicMapPalette computeDynamicColors(
  ParkingRegimeSnapshot snap, {
  bool colorblindFriendly = false,
}) {
  final free24Color = colorblindFriendly ? '#0072b2' : '#10b981';
  final free45Color = colorblindFriendly ? '#56b4e9' : '#14b8a6';
  final prohib24Color = colorblindFriendly ? '#d55e00' : '#ef4444';
  final tempFreeColor = colorblindFriendly ? '#56b4e9' : '#84cc16';

  final aveW = snap.aveWindow;
  final medW = snap.medWindow;
  final cajW = snap.cajWindow;
  final centroW = snap.centroWindow;
  final schoolW = snap.schoolWindow;
  final bancoW = snap.bancoWindow;
  final embajadaW = snap.embajadaWindow;

  final aveColor = aveW.nowActive
      ? (colorblindFriendly ? '#e69f00' : '#f59e0b')
      : aveW.crossesIntoActive
          ? '#f97316'
          : tempFreeColor;
  final aveDashed = !aveW.nowActive;

  final medSimpleColor = medW.nowActive
      ? '#3b82f6'
      : medW.crossesIntoActive
          ? '#0ea5e9'
          : tempFreeColor;
  final medProgColor = medW.nowActive
      ? (colorblindFriendly ? '#cc79a7' : '#8b5cf6')
      : medW.crossesIntoActive
          ? '#c026d3'
          : tempFreeColor;
  final medDashed = !medW.nowActive;

  final cajAzulColor = cajW.nowActive
      ? '#4f46e5'
      : cajW.crossesIntoActive
          ? '#f97316'
          : tempFreeColor;
  final cajAzulStroke = cajW.crossesIntoActive ? prohib24Color : '#ffffff';

  final zoneFillSimple = medW.nowActive
      ? 'rgba(59, 130, 246, 0.22)'
      : medW.crossesIntoActive
          ? 'rgba(14, 165, 233, 0.20)'
          : 'rgba(132, 204, 22, 0.14)';
  final zoneFillProg = medW.nowActive
      ? 'rgba(139, 92, 246, 0.22)'
      : medW.crossesIntoActive
          ? 'rgba(192, 38, 211, 0.20)'
          : 'rgba(132, 204, 22, 0.14)';
  final zoneLineSimple = medW.nowActive
      ? '#2563eb'
      : medW.crossesIntoActive
          ? '#0284c7'
          : '#65a30d';
  final zoneLineProg = medW.nowActive
      ? '#7c3aed'
      : medW.crossesIntoActive
          ? '#a21caf'
          : '#65a30d';

  final centroFill = centroW.nowActive
      ? 'rgba(225, 29, 72, 0.17)'
      : centroW.crossesIntoActive
          ? 'rgba(249, 115, 22, 0.15)'
          : 'rgba(100, 116, 139, 0.08)';
  final centroLine = centroW.nowActive
      ? '#e11d48'
      : centroW.crossesIntoActive
          ? '#ea580c'
          : '#64748b';

  final schoolColor = schoolW.nowActive
      ? '#d97706'
      : schoolW.crossesIntoActive
          ? '#f97316'
          : '#64748b';
  final bancoColor = bancoW.nowActive
      ? '#7c3aed'
      : bancoW.crossesIntoActive
          ? '#f97316'
          : '#64748b';
  final embajadaColor = embajadaW.nowActive
      ? '#0f766e'
      : embajadaW.crossesIntoActive
          ? '#f97316'
          : '#64748b';

  return DynamicMapPalette(
    free24Color: free24Color,
    free45Color: free45Color,
    freeTempColor: tempFreeColor,
    prohib24Color: prohib24Color,
    aveColor: aveColor,
    aveDashed: aveDashed,
    medSimpleColor: medSimpleColor,
    medProgColor: medProgColor,
    medDashed: medDashed,
    cajAzulColor: cajAzulColor,
    cajAzulStroke: cajAzulStroke,
    zoneFillSimple: zoneFillSimple,
    zoneFillProg: zoneFillProg,
    zoneLineSimple: zoneLineSimple,
    zoneLineProg: zoneLineProg,
    centroFill: centroFill,
    centroLine: centroLine,
    schoolColor: schoolColor,
    bancoColor: bancoColor,
    embajadaColor: embajadaColor,
  );
}

/// Maps every toggleable MapLibre layer ID to its visibility flag from [LayerVisibility].
Map<String, bool> buildLayerVisibilityMap(LayerVisibility ly) {
  return {
    'veredas-solid': ly.veredas,
    'veredas-dashed': ly.veredas,
    'veredas-alert-casing': ly.veredas,
    'zonas-tarifadas-fill': ly.veredas,
    'zonas-tarifadas-line': ly.veredas,
    'zonas-restringidas-fill': ly.zonasRestringidas,
    'zonas-restringidas-line': ly.zonasRestringidas,
    'vias-restringidas-line': ly.zonasRestringidas,
    'cajones-circle': ly.cajones,
    'ciclovias-line': ly.ciclovias,
    'metrobus-line': ly.metrobus,
    'paradas-zonas-halo': ly.busZones,
    'paradas-zonas-line': ly.busZones,
    'pasos-nivel-zonas-halo': ly.entornos,
    'pasos-nivel-zonas-line': ly.entornos,
    'entornos-circle': ly.entornos,
    'entornos-label': ly.entornos,
    'ferias-line-halo': ly.extrasUrbanos,
    'ferias-line': ly.extrasUrbanos,
    'ferias-label': ly.extrasUrbanos,
    'extras-urbanos-circle': ly.extrasUrbanos,
    'extras-urbanos-label': ly.extrasUrbanos,
    'garajes-circle': ly.garages,
    'garajes-label': ly.garages,
    'mapillary-signs-circle': ly.mapillary,
    'community-reports-circle': ly.community,
    // 9 new CABA context layers
    'delito-automotor-fill': ly.delitoAutomotor,
    'delito-automotor-line': ly.delitoAutomotor,
    'riesgo-hidrico-cuenca-fill': ly.riesgoHidrico,
    'riesgo-hidrico-cuenca-line': ly.riesgoHidrico,
    'riesgo-hidrico-monitoreo-fill': ly.riesgoHidrico,
    'riesgo-hidrico-monitoreo-line': ly.riesgoHidrico,
    'riesgo-hidrico-critico-fill': ly.riesgoHidrico,
    'riesgo-hidrico-critico-line': ly.riesgoHidrico,
    'cortes-obras-line': ly.cortesTransito,
    'contenedores-circle': ly.contenedores,
    'playas-concesionadas-circle': ly.playasPublicas,
    'playas-concesionadas-label': ly.playasPublicas,
    'camaras-control-circle': ly.camarasControl,
    'cargadores-ev-circle': ly.cargadoresEv,
    'cargadores-ev-label': ly.cargadoresEv,
    'arbolado-riesgo-fill': ly.arboladoRiesgo,
    'arbolado-riesgo-line': ly.arboladoRiesgo,
    'estadios-acarreo-fill': ly.estadiosAcarreo,
    'estadios-acarreo-line': ly.estadiosAcarreo,
    'estadios-acarreo-circle': ly.estadiosAcarreo,
    'estadios-acarreo-label': ly.estadiosAcarreo,
    // 3 CABA curb micro-layers
    'ochavas-circle': ly.ochavas,
    'driveways-circle': ly.driveways,
    'reservas-5m-circle': ly.reservas5m,
    'reservas-5m-label': ly.reservas5m,
  };
}

/// Minimal MapLibre v8 JSON style used automatically if the online OpenFreeMap
/// basemap cannot be reached on a cold offline launch.
String buildOfflineFallbackStyleJson({required bool darkMode}) {
  return jsonEncode({
    'version': 8,
    'name': darkMode ? 'Baquía Offline Dark' : 'Baquía Offline Light',
    'sources': <String, Object?>{},
    'layers': [
      {
        'id': 'offline-background',
        'type': 'background',
        'paint': {
          'background-color': darkMode ? '#0f172a' : '#f1f5f9',
        },
      },
    ],
  });
}

/// High-contrast outline color for the selected map element:
/// dark slate on light basemaps, pure white on dark basemaps.
String selectionBorderHex(bool darkMode) => darkMode ? '#ffffff' : '#0f172a';

/// Builds all style layer JSON definitions for the 22 PMTiles source-layers
/// plus overlay layers (selection highlight, community reports, parked car, GPS).
List<Map<String, Object?>> buildParkingLayerJsonSpecs({
  bool includeTextLabels = true,
  bool darkMode = false,
}) {
  final selBorder = selectionBorderHex(darkMode);
  return [
    // 0. Thematic background polygon layers (opt-in, rendered underneath street veredas)
    // 0a. Mapa del Delito Automotor (GCBA 2024-2025 hex grid, dynamic day/night level)
    {
      'id': 'delito-automotor-fill',
      'type': 'fill',
      'source': cabaParkingSourceId,
      'source-layer': 'delito_automotor',
      'minzoom': 10.0,
      'paint': {
        'fill-color': [
          'match',
          ['get', 'niv_d'],
          4,
          'rgba(185, 28, 28, 0.56)',
          3,
          'rgba(234, 88, 12, 0.44)',
          2,
          'rgba(245, 158, 11, 0.30)',
          1,
          'rgba(253, 224, 71, 0.18)',
          'rgba(253, 224, 71, 0.08)',
        ],
        'fill-opacity': 0.85,
      },
    },
    {
      'id': 'delito-automotor-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'delito_automotor',
      'minzoom': 12.0,
      'paint': {
        'line-color': 'rgba(220, 38, 38, 0.38)',
        'line-width': 0.9,
      },
    },
    // 0b. Zonas de Riesgo Hídrico y Anegamiento apiladas por prioridad:
    //     cuenca general abajo -> sector a monitorear -> sector crítico ARRIBA (siempre seleccionable)
    {
      'id': 'riesgo-hidrico-cuenca-fill',
      'type': 'fill',
      'source': cabaParkingSourceId,
      'source-layer': 'riesgo_hidrico',
      'minzoom': 10.0,
      'filter': ['==', ['get', 'kind'], 'cuenca_hidrica'],
      'paint': {
        'fill-color': darkMode
            ? 'rgba(14, 165, 233, 0.22)'
            : 'rgba(14, 165, 233, 0.18)',
      },
    },
    {
      'id': 'riesgo-hidrico-cuenca-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'riesgo_hidrico',
      'minzoom': 10.0,
      'filter': ['==', ['get', 'kind'], 'cuenca_hidrica'],
      'paint': {
        'line-color': '#0284c7',
        'line-width': ['interpolate', ['linear'], ['zoom'], 10, 1.1, 15, 2.0],
        'line-dasharray': [3, 2],
        'line-opacity': 0.82,
      },
    },
    {
      'id': 'riesgo-hidrico-monitoreo-fill',
      'type': 'fill',
      'source': cabaParkingSourceId,
      'source-layer': 'riesgo_hidrico',
      'minzoom': 10.0,
      'filter': ['==', ['get', 'kind'], 'sector_monitoreo'],
      'paint': {
        'fill-color': darkMode
            ? 'rgba(56, 189, 248, 0.36)'
            : 'rgba(56, 189, 248, 0.30)',
      },
    },
    {
      'id': 'riesgo-hidrico-monitoreo-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'riesgo_hidrico',
      'minzoom': 10.0,
      'filter': ['==', ['get', 'kind'], 'sector_monitoreo'],
      'paint': {
        'line-color': '#38bdf8',
        'line-width': ['interpolate', ['linear'], ['zoom'], 10, 1.3, 15, 2.2],
        'line-dasharray': [2.5, 1.5],
        'line-opacity': 0.90,
      },
    },
    {
      'id': 'riesgo-hidrico-critico-fill',
      'type': 'fill',
      'source': cabaParkingSourceId,
      'source-layer': 'riesgo_hidrico',
      'minzoom': 10.0,
      'filter': ['==', ['get', 'kind'], 'sector_critico'],
      'paint': {
        'fill-color': darkMode
            ? 'rgba(37, 99, 235, 0.56)'
            : 'rgba(2, 132, 199, 0.48)',
      },
    },
    {
      'id': 'riesgo-hidrico-critico-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'riesgo_hidrico',
      'minzoom': 10.0,
      'filter': ['==', ['get', 'kind'], 'sector_critico'],
      'paint': {
        'line-color': darkMode ? '#60a5fa' : '#0369a1',
        'line-width': ['interpolate', ['linear'], ['zoom'], 10, 1.5, 15, 2.6],
        'line-opacity': 0.95,
      },
    },
    // 0c. Arbolado público lineal de gran porte (5 rangos por quintiles, paleta adaptada claro/oscuro)
    {
      'id': 'arbolado-riesgo-fill',
      'type': 'fill',
      'source': cabaParkingSourceId,
      'source-layer': 'arbolado_riesgo',
      'minzoom': 12.0,
      'paint': {
        'fill-color': darkMode
            ? [
                'match',
                ['get', 'niv'],
                5,
                'rgba(217, 249, 157, 0.76)',
                4,
                'rgba(163, 230, 53, 0.60)',
                3,
                'rgba(74, 222, 128, 0.46)',
                2,
                'rgba(22, 163, 74, 0.34)',
                'rgba(20, 83, 45, 0.24)',
              ]
            : [
                'match',
                ['get', 'niv'],
                5,
                'rgba(20, 83, 45, 0.70)',
                4,
                'rgba(21, 128, 61, 0.56)',
                3,
                'rgba(34, 197, 94, 0.44)',
                2,
                'rgba(134, 239, 172, 0.38)',
                'rgba(187, 247, 208, 0.30)',
              ],
      },
    },
    {
      'id': 'arbolado-riesgo-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'arbolado_riesgo',
      'minzoom': 13.5,
      'paint': {
        'line-color': darkMode
            ? 'rgba(134, 239, 172, 0.32)'
            : 'rgba(21, 128, 61, 0.38)',
        'line-width': 0.85,
      },
    },
    // 0d. Estadios y polos de eventos masivos (±320m)
    {
      'id': 'estadios-acarreo-fill',
      'type': 'fill',
      'source': cabaParkingSourceId,
      'source-layer': 'estadios_acarreo',
      'minzoom': 10.0,
      'filter': ['==', ['get', 'kind'], 'estadio_zona'],
      'paint': {
        'fill-color': 'rgba(124, 58, 237, 0.16)',
      },
    },
    {
      'id': 'estadios-acarreo-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'estadios_acarreo',
      'minzoom': 10.0,
      'filter': ['==', ['get', 'kind'], 'estadio_zona'],
      'paint': {
        'line-color': '#7c3aed',
        'line-width': 1.8,
        'line-dasharray': [4, 2.5],
        'line-opacity': 0.8,
      },
    },

    // 1. Metered zones polygon (overview z10..z14.5 fading out into veredas)
    {
      'id': 'zonas-tarifadas-fill',
      'type': 'fill',
      'source': cabaParkingSourceId,
      'source-layer': 'zonas_tarifadas',
      'maxzoom': 14.5,
      'paint': {
        'fill-color': 'rgba(139, 92, 246, 0.22)',
        'fill-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          12.8,
          1,
          14.4,
          0,
        ],
      },
    },
    {
      'id': 'zonas-tarifadas-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'zonas_tarifadas',
      'maxzoom': 15,
      'paint': {
        'line-color': '#7c3aed',
        'line-width': 2,
        'line-dasharray': [3, 2],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.5,
          0.9,
          14.9,
          0.15,
        ],
      },
    },

    // 1b. Ley 5.786 Área Ambiental Buenos Aires Centro
    {
      'id': 'zonas-restringidas-fill',
      'type': 'fill',
      'source': cabaParkingSourceId,
      'source-layer': 'zonas_restringidas',
      'minzoom': 10.5,
      'paint': {
        'fill-color': 'rgba(225, 29, 72, 0.14)',
        'fill-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          10.5,
          0.9,
          15.5,
          0.65,
        ],
      },
    },
    {
      'id': 'zonas-restringidas-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'zonas_restringidas',
      'minzoom': 10.5,
      'paint': {
        'line-color': '#e11d48',
        'line-width': ['interpolate', ['linear'], ['zoom'], 11, 1.8, 15, 3],
        'line-dasharray': [4, 2.5],
        'line-opacity': 0.88,
      },
    },

    // 2. Metrobus, Ciclovías & Vías Restringidas
    {
      'id': 'metrobus-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'metrobus',
      'paint': {
        'line-color': '#f43f5e',
        'line-opacity': 0.45,
        'line-width': ['interpolate', ['linear'], ['zoom'], 11, 2.5, 16, 10],
      },
    },
    {
      'id': 'ciclovias-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'ciclovias',
      'paint': {
        'line-color': '#06b6d4',
        'line-opacity': 0.55,
        'line-width': ['interpolate', ['linear'], ['zoom'], 11, 1.4, 16, 5],
        'line-dasharray': [2, 1.5],
      },
    },
    {
      'id': 'selected-via-outline',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'vias_restringidas',
      'minzoom': 13,
      'filter': ['==', ['to-string', ['get', 'nombre']], '__none__'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.98,
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 8.5, 16, 12.5],
      },
    },
    {
      'id': 'vias-restringidas-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'vias_restringidas',
      'minzoom': 13,
      'paint': {
        'line-color': '#a855f7',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 2, 16, 5.5],
        'line-dasharray': [3, 1.8],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          0.35,
          13.7,
          0.85,
        ],
      },
    },

    // 3. Veredas (selection casing + Mapillary alert glow + solid + dashed)
    {
      'id': 'vereda-selected-glow',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'veredas',
      'minzoom': 13,
      'filter': ['==', ['to-string', ['get', 'calle']], '__none__'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.98,
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 8.0, 15, 11.0, 17, 14.0],
      },
    },
    {
      'id': 'vereda-selected-geo-glow',
      'type': 'line',
      'source': selectedPointSourceId,
      'minzoom': 13,
      'filter': ['==', ['get', 'kind'], 'vereda'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.98,
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 8.0, 15, 11.0, 17, 14.0],
      },
    },
    {
      'id': 'veredas-alert-casing',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'veredas',
      'minzoom': 13,
      'filter': ['==', ['get', 'mcnf'], 2],
      'paint': {
        'line-color': '#f97316',
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          0.35,
          14,
          0.6,
        ],
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          3.5,
          14,
          5,
          17,
          9,
        ],
        'line-dasharray': [2, 2],
      },
    },
    {
      'id': 'veredas-solid',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'veredas',
      'minzoom': 13,
      'layout': {'line-cap': 'round'},
      'paint': {
        'line-color': '#10b981',
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          1.5,
          15,
          3.2,
          17,
          5.2,
        ],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          0.4,
          13.7,
          0.92,
        ],
      },
    },
    {
      'id': 'veredas-dashed',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'veredas',
      'minzoom': 13,
      'layout': {'line-cap': 'butt'},
      'paint': {
        'line-color': '#84cc16',
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          1.6,
          15,
          3.4,
          17,
          5.4,
        ],
        'line-dasharray': [2.5, 1.8],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          0.45,
          13.7,
          0.95,
        ],
      },
    },
    // 4. Bus stop 20m curb prohibition bays
    {
      'id': 'selected-bus-outline',
      'type': 'line',
      'source': selectedPointSourceId,
      'minzoom': 14,
      'filter': ['==', ['get', 'kind'], 'bus'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.98,
        'line-width': ['interpolate', ['linear'], ['zoom'], 14, 12.0, 17, 17.0],
      },
    },
    {
      'id': 'paradas-zonas-halo',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'paradas_colectivo_zonas',
      'minzoom': 14,
      'layout': {'line-cap': 'butt'},
      'paint': {
        'line-color': [
          'case',
          ['==', ['coalesce', ['get', 'verif'], 'gcba_2019'], 'gcba_2019'],
          '#cbd5e1',
          '#fde047',
        ],
        'line-width': ['interpolate', ['linear'], ['zoom'], 14, 5.5, 17, 10],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14,
          0.3,
          14.5,
          1,
        ],
      },
    },
    {
      'id': 'paradas-zonas-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'paradas_colectivo_zonas',
      'minzoom': 14,
      'layout': {'line-cap': 'butt'},
      'paint': {
        'line-color': '#be123c',
        'line-width': ['interpolate', ['linear'], ['zoom'], 14, 3.2, 17, 6.2],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14,
          0.3,
          14.5,
          1,
        ],
      },
    },

    // 4b. Pasos ferroviarios a nivel ±50m curb prohibition zones
    {
      'id': 'selected-paso-outline',
      'type': 'line',
      'source': selectedPointSourceId,
      'minzoom': 13.5,
      'filter': ['==', ['get', 'kind'], 'paso'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.98,
        'line-width': ['interpolate', ['linear'], ['zoom'], 13.5, 12.0, 17, 17.5],
      },
    },
    {
      'id': 'pasos-nivel-zonas-halo',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'pasos_nivel_zonas',
      'minzoom': 13.5,
      'layout': {'line-cap': 'butt'},
      'paint': {
        'line-color': '#facc15',
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.5,
          5.5,
          17,
          10.5,
        ],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.5,
          0.35,
          14.2,
          0.95,
        ],
      },
    },
    {
      'id': 'pasos-nivel-zonas-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'pasos_nivel_zonas',
      'minzoom': 13.5,
      'layout': {'line-cap': 'butt'},
      'paint': {
        'line-color': '#b91c1c',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13.5, 3, 17, 6],
        'line-dasharray': [2, 1.5],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.5,
          0.35,
          14.2,
          1,
        ],
      },
    },

    // 5. Cajones especiales (Carga y Descarga / Taxis / Motos)
    {
      'id': 'cajones-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'cajones_especiales',
      'minzoom': 14.2,
      'paint': {
        'circle-radius': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.2,
          3.5,
          17,
          6.5,
        ],
        'circle-color': '#4f46e5',
        'circle-stroke-width': 1.5,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.2,
          0.3,
          14.7,
          1,
        ],
        'circle-stroke-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.2,
          0.3,
          14.7,
          1,
        ],
      },
    },

    // 6. Paid Garages
    {
      'id': 'garajes-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'garajes',
      'minzoom': 13.5,
      'paint': {
        'circle-radius': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.5,
          4.5,
          16,
          8.5,
        ],
        'circle-color': [
          'case',
          ['in', 'Subter', ['coalesce', ['get', 'tipo'], '']],
          '#0f766e',
          '#0284c7',
        ],
        'circle-stroke-width': 1.5,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.5,
          0.3,
          14.2,
          1,
        ],
        'circle-stroke-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.5,
          0.3,
          14.2,
          1,
        ],
      },
    },
    if (includeTextLabels)
      {
        'id': 'garajes-label',
        'type': 'symbol',
        'source': cabaParkingSourceId,
        'source-layer': 'garajes',
        'minzoom': 14.5,
        'layout': {
          'text-field': 'P',
          'text-font': ['Noto Sans Regular'],
          'text-size': 10,
          'text-allow-overlap': true,
        },
        'paint': {
          'text-color': '#ffffff',
          'text-opacity': [
            'interpolate',
            ['linear'],
            ['zoom'],
            14.5,
            0.3,
            15,
            1,
          ],
        },
      },

    // 6b. Entornos sensibles
    {
      'id': 'entornos-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'entornos_restriccion',
      'minzoom': 14.3,
      'paint': {
        'circle-radius': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.3,
          4.5,
          16.5,
          8.5,
        ],
        'circle-color': '#d97706',
        'circle-stroke-width': 1.6,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.3,
          0.3,
          14.8,
          0.96,
        ],
        'circle-stroke-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.3,
          0.3,
          14.8,
          0.98,
        ],
      },
    },
    if (includeTextLabels)
      {
        'id': 'entornos-label',
        'type': 'symbol',
        'source': cabaParkingSourceId,
        'source-layer': 'entornos_restriccion',
        'minzoom': 15.2,
        'layout': {
          'text-field': [
            'match',
            ['get', 'kind'],
            'escuela',
            'E',
            'salud',
            '+',
            'emergencia',
            '!',
            'paso_nivel',
            'X',
            'subte',
            'S',
            'banco',
            '\$',
            'embajada',
            'D',
            '•',
          ],
          'text-font': ['Noto Sans Regular'],
          'text-size': 9.5,
          'text-allow-overlap': true,
        },
        'paint': {
          'text-color': '#ffffff',
          'text-opacity': [
            'interpolate',
            ['linear'],
            ['zoom'],
            15.2,
            0.35,
            15.6,
            1,
          ],
        },
      },

    // 6c. Extras urbanos (Ferias FIAB como línea de cuadra + Decks gastronómicos + Ecobici)
    {
      'id': 'selected-feria-outline',
      'type': 'line',
      'source': selectedPointSourceId,
      'minzoom': 13.8,
      'filter': ['==', ['get', 'kind'], 'feria'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.98,
        'line-width': ['interpolate', ['linear'], ['zoom'], 13.8, 12.0, 16.5, 17.0],
      },
    },
    {
      'id': 'ferias-line-halo',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'extras_urbanos',
      'minzoom': 13.8,
      'filter': [
        'all',
        ['==', ['get', 'kind'], 'feria'],
        ['==', ['geometry-type'], 'LineString'],
      ],
      'layout': {'line-cap': 'round'},
      'paint': {
        'line-color': '#fef08a',
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.8,
          5,
          16.5,
          10,
        ],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.8,
          0.3,
          14.4,
          0.85,
        ],
      },
    },
    {
      'id': 'ferias-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'extras_urbanos',
      'minzoom': 13.8,
      'filter': [
        'all',
        ['==', ['get', 'kind'], 'feria'],
        ['==', ['geometry-type'], 'LineString'],
      ],
      'layout': {'line-cap': 'butt'},
      'paint': {
        'line-color': '#e11d48',
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.8,
          2.8,
          16.5,
          6,
        ],
        'line-dasharray': [2.2, 1.4],
        'line-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13.8,
          0.4,
          14.4,
          0.96,
        ],
      },
    },
    if (includeTextLabels)
      {
        'id': 'ferias-label',
        'type': 'symbol',
        'source': cabaParkingSourceId,
        'source-layer': 'extras_urbanos',
        'minzoom': 15.0,
        'filter': [
          'all',
          ['==', ['get', 'kind'], 'feria'],
          ['==', ['geometry-type'], 'LineString'],
        ],
        'layout': {
          'symbol-placement': 'line-center',
          'text-field': 'FERIA',
          'text-font': ['Noto Sans Regular'],
          'text-size': 9.5,
          'text-allow-overlap': false,
        },
        'paint': {
          'text-color': '#ffffff',
          'text-halo-color': '#0f172a',
          'text-halo-width': 1.5,
          'text-opacity': [
            'interpolate',
            ['linear'],
            ['zoom'],
            15.0,
            0.4,
            15.5,
            1,
          ],
        },
      },
    {
      'id': 'extras-urbanos-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'extras_urbanos',
      'minzoom': 14.3,
      'filter': ['==', ['geometry-type'], 'Point'],
      'paint': {
        'circle-radius': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.3,
          4.5,
          16.5,
          8,
        ],
        'circle-color': '#b45309',
        'circle-stroke-width': 1.6,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.3,
          0.3,
          14.8,
          0.96,
        ],
        'circle-stroke-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.3,
          0.3,
          14.8,
          0.98,
        ],
      },
    },
    if (includeTextLabels)
      {
        'id': 'extras-urbanos-label',
        'type': 'symbol',
        'source': cabaParkingSourceId,
        'source-layer': 'extras_urbanos',
        'minzoom': 15.2,
        'filter': ['==', ['geometry-type'], 'Point'],
        'layout': {
          'text-field': [
            'match',
            ['get', 'kind'],
            'feria',
            'F',
            'deck',
            'G',
            'ecobici',
            'B',
            '•',
          ],
          'text-font': ['Noto Sans Regular'],
          'text-size': 9.5,
          'text-allow-overlap': true,
        },
        'paint': {
          'text-color': '#ffffff',
          'text-opacity': [
            'interpolate',
            ['linear'],
            ['zoom'],
            15.2,
            0.35,
            15.6,
            1,
          ],
        },
      },

    // 7. Mapillary v4 Signs (amber highlight ring when paired with complementary time plate)
    {
      'id': 'mapillary-signs-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'mapillary_signs',
      'minzoom': 14.5,
      'filter': ['==', ['get', 'recent'], 1],
      'paint': {
        'circle-radius': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.5,
          3.8,
          17,
          6.8,
        ],
        'circle-color': [
          'match',
          ['get', 'cat'],
          'no_stopping',
          '#dc2626',
          'no_parking_time',
          '#d97706',
          'ciclovia_remapped',
          '#06b6d4',
          'parking_info',
          '#3b82f6',
          'disabled_parking',
          '#0284c7',
          '#f97316',
        ],
        'circle-stroke-width': [
          'case',
          ['==', ['get', 'tp'], 1],
          2.2,
          1.5,
        ],
        'circle-stroke-color': [
          'case',
          ['==', ['get', 'tp'], 1],
          '#fde047',
          '#ffffff',
        ],
        'circle-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.5,
          0.3,
          15,
          1,
        ],
        'circle-stroke-opacity': [
          'interpolate',
          ['linear'],
          ['zoom'],
          14.5,
          0.3,
          15,
          1,
        ],
      },
    },

    // 7a-1. Ochavas / Esquinas (5 m Ley 2.148, zoom >= 15)
    {
      'id': 'ochavas-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'ochavas',
      'minzoom': 15.0,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 15, 4.2, 18, 9.5],
        'circle-color': 'rgba(239, 68, 68, 0.28)',
        'circle-stroke-width': 1.8,
        'circle-stroke-color': '#ef4444',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 15, 0.45, 15.8, 0.92],
      },
    },

    // 7a-2. Posibles entradas de garaje / rebajes de cordón (orientativo, zoom >= 16)
    {
      'id': 'driveways-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'driveways',
      'minzoom': 16.0,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 16, 4.0, 18.5, 7.2],
        'circle-color': '#d97706',
        'circle-stroke-width': 1.5,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 16, 0.45, 16.6, 0.95],
      },
    },

    // 7a-3. Reservas ~5 m / Discapacidad (orientativo, CERO patentes/PII, zoom >= 15)
    {
      'id': 'reservas-5m-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'reservas_5m',
      'minzoom': 15.0,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 15, 5.0, 18, 9.0],
        'circle-color': '#0284c7',
        'circle-stroke-width': 2.0,
        'circle-stroke-color': '#bae6fd',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 15, 0.55, 15.6, 0.96],
      },
    },
    if (includeTextLabels)
      {
        'id': 'reservas-5m-label',
        'type': 'symbol',
        'source': cabaParkingSourceId,
        'source-layer': 'reservas_5m',
        'minzoom': 16.0,
        'layout': {
          'text-field': [
            'match',
            ['get', 'kind'],
            'disabled_5m',
            '♿',
            'R',
          ],
          'text-font': ['Noto Sans Regular'],
          'text-size': 9.5,
          'text-allow-overlap': true,
        },
        'paint': {'text-color': '#ffffff'},
      },

    // 7b. Cortes y Obras viales (OSM)
    {
      'id': 'selected-extra-line-outline',
      'type': 'line',
      'source': selectedPointSourceId,
      'filter': ['==', ['get', 'kind'], 'extra_line'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.96,
        'line-width': ['interpolate', ['linear'], ['zoom'], 12, 9.0, 16, 13.5],
      },
    },
    {
      'id': 'cortes-obras-line',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'cortes_obras',
      'minzoom': 12.0,
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': '#dc2626',
        'line-width': ['interpolate', ['linear'], ['zoom'], 12, 3, 16, 6.5],
        'line-dasharray': [2.2, 1.5],
        'line-opacity': 0.92,
      },
    },

    // 7c. Contenedores de residuos en calzada (z15+)
    {
      'id': 'contenedores-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'contenedores',
      'minzoom': 15.0,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 15, 3.2, 17.5, 5.8],
        'circle-color': [
          'match',
          ['get', 'kind'],
          'verde',
          '#16a34a',
          '#475569',
        ],
        'circle-stroke-width': 1.2,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 15, 0.55, 15.6, 0.95],
      },
    },

    // 7d. Estacionamientos concesionados / playas públicas GCBA
    {
      'id': 'playas-concesionadas-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'playas_concesionadas',
      'minzoom': 11.0,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 11, 5.5, 16, 10],
        'circle-color': '#0f766e',
        'circle-stroke-width': 2,
        'circle-stroke-color': '#ccfbf1',
      },
    },
    if (includeTextLabels)
      {
        'id': 'playas-concesionadas-label',
        'type': 'symbol',
        'source': cabaParkingSourceId,
        'source-layer': 'playas_concesionadas',
        'minzoom': 12.5,
        'layout': {
          'text-field': 'P',
          'text-font': ['Noto Sans Regular'],
          'text-size': 10.5,
          'text-allow-overlap': true,
        },
        'paint': {'text-color': '#ffffff'},
      },

    // 7e. Cámaras fijas de control vehicular (fotomultas GCBA)
    {
      'id': 'camaras-control-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'camaras_control',
      'minzoom': 12.0,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 12, 4.2, 16, 7.8],
        'circle-color': [
          'match',
          ['get', 'tipo'],
          'Analítica de video',
          '#c026d3',
          'Control de pesados',
          '#7e22ce',
          '#e11d48',
        ],
        'circle-stroke-width': 1.8,
        'circle-stroke-color': '#ffffff',
      },
    },

    // 7f. Cargadores Eléctricos (EV) — extensión unificada Baquía (OSM + red CABA)
    {
      'id': 'cargadores-ev-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'cargadores_ev',
      'minzoom': 10.5,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 10.5, 5.5, 16, 10],
        'circle-color': '#059669',
        'circle-stroke-width': 2,
        'circle-stroke-color': '#fef08a',
      },
    },
    if (includeTextLabels)
      {
        'id': 'cargadores-ev-label',
        'type': 'symbol',
        'source': cabaParkingSourceId,
        'source-layer': 'cargadores_ev',
        'minzoom': 12.0,
        'layout': {
          'text-field': 'EV',
          'text-font': ['Noto Sans Regular'],
          'text-size': 8.5,
          'text-allow-overlap': true,
        },
        'paint': {'text-color': '#ffffff'},
      },

    // 7g. Estadios y Playas Oficiales de Acarreo GCBA (puntos)
    {
      'id': 'estadios-acarreo-circle',
      'type': 'circle',
      'source': cabaParkingSourceId,
      'source-layer': 'estadios_acarreo',
      'minzoom': 10.0,
      'filter': ['==', ['geometry-type'], 'Point'],
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 10, 6, 16, 10.5],
        'circle-color': [
          'match',
          ['get', 'kind'],
          'playa_acarreo',
          '#ea580c',
          '#7c3aed',
        ],
        'circle-stroke-width': 2.2,
        'circle-stroke-color': [
          'match',
          ['get', 'kind'],
          'playa_acarreo',
          '#fef08a',
          '#ffffff',
        ],
      },
    },
    if (includeTextLabels)
      {
        'id': 'estadios-acarreo-label',
        'type': 'symbol',
        'source': cabaParkingSourceId,
        'source-layer': 'estadios_acarreo',
        'minzoom': 11.5,
        'filter': ['==', ['geometry-type'], 'Point'],
        'layout': {
          'text-field': [
            'match',
            ['get', 'kind'],
            'playa_acarreo',
            'G',
            '★',
          ],
          'text-font': ['Noto Sans Regular'],
          'text-size': 10.0,
          'text-allow-overlap': true,
        },
        'paint': {'text-color': '#ffffff'},
      },

    // 8. Community Sign Reports (GeoJSON overlay)
    {
      'id': 'community-reports-circle',
      'type': 'circle',
      'source': communityReportsSourceId,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 11, 5, 15, 8.5],
        'circle-color': '#e11d48',
        'circle-stroke-width': 2.2,
        'circle-stroke-color': '#fef08a',
      },
    },

    // 9. High-contrast selection outline / rings for zona & point elements
    //    (linear casings sit directly beneath their target line layers above)
    {
      'id': 'selected-zona-outline',
      'type': 'line',
      'source': cabaParkingSourceId,
      'source-layer': 'zonas_restringidas',
      'minzoom': 10.5,
      'filter': ['==', ['to-string', ['get', 'nombre']], '__none__'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.96,
        'line-width': 4.2,
      },
    },
    {
      'id': 'selected-extra-poly-outline',
      'type': 'line',
      'source': selectedPointSourceId,
      'filter': ['==', ['get', 'kind'], 'extra_poly'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': selBorder,
        'line-opacity': 0.96,
        'line-width': 3.6,
      },
    },
    {
      'id': 'selected-point-ring-lg',
      'type': 'circle',
      'source': selectedPointSourceId,
      'filter': ['==', ['get', 'kind'], 'point_lg'],
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14, 8.8, 17, 13.4],
        'circle-color': 'rgba(0, 0, 0, 0)',
        'circle-stroke-width': 3.2,
        'circle-stroke-color': selBorder,
        'circle-stroke-opacity': 0.96,
      },
    },
    {
      'id': 'selected-point-ring-sm',
      'type': 'circle',
      'source': selectedPointSourceId,
      'filter': ['==', ['get', 'kind'], 'point_sm'],
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14, 7.6, 17, 11.6],
        'circle-color': 'rgba(0, 0, 0, 0)',
        'circle-stroke-width': 3.0,
        'circle-stroke-color': selBorder,
        'circle-stroke-opacity': 0.96,
      },
    },

    // 9b. Active In-App Route (driving solid blue, walking dashed emerald, walking-to-car dashed magenta)
    {
      'id': 'active-route-casing',
      'type': 'line',
      'source': activeRouteSourceId,
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': darkMode ? '#0f172a' : '#ffffff',
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          12,
          7.5,
          15,
          9.5,
          18,
          12.0,
        ],
        'line-opacity': 0.92,
      },
    },
    {
      'id': 'active-route-solid',
      'type': 'line',
      'source': activeRouteSourceId,
      'filter': ['==', ['get', 'mode'], 'driving'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': darkMode ? '#38bdf8' : '#2563eb',
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          12,
          4.2,
          15,
          5.6,
          18,
          7.2,
        ],
        'line-opacity': 0.95,
      },
    },
    {
      'id': 'active-route-dashed',
      'type': 'line',
      'source': activeRouteSourceId,
      'filter': ['==', ['get', 'mode'], 'walking'],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': [
          'case',
          ['==', ['get', 'isToParkedCar'], true],
          '#ff0080',
          darkMode ? '#34d399' : '#059669',
        ],
        'line-width': [
          'interpolate',
          ['linear'],
          ['zoom'],
          12,
          4.0,
          15,
          5.2,
          18,
          6.8,
        ],
        'line-dasharray': [1.8, 1.4],
        'line-opacity': 0.95,
      },
    },

    // 10. Active Parked Car marker (high-contrast electric magenta beacon, unused on map layers)
    {
      'id': 'parked-car-halo',
      'type': 'circle',
      'source': parkedCarSourceId,
      'paint': {
        'circle-radius': [
          'interpolate',
          ['linear'],
          ['zoom'],
          12,
          16,
          15,
          24,
          18,
          32,
        ],
        'circle-color': 'rgba(255, 0, 128, 0.24)',
        'circle-stroke-width': 2.5,
        'circle-stroke-color': '#ff0080',
        'circle-stroke-opacity': 0.85,
      },
    },
    {
      'id': 'parked-car-dot',
      'type': 'circle',
      'source': parkedCarSourceId,
      'paint': {
        'circle-radius': [
          'interpolate',
          ['linear'],
          ['zoom'],
          12,
          9,
          15,
          12,
          18,
          15,
        ],
        'circle-color': '#ff0080',
        'circle-stroke-width': 3.5,
        'circle-stroke-color': '#ffffff',
      },
    },
    {
      'id': 'parked-car-core',
      'type': 'circle',
      'source': parkedCarSourceId,
      'paint': {
        'circle-radius': [
          'interpolate',
          ['linear'],
          ['zoom'],
          12,
          3.2,
          15,
          4.2,
          18,
          5.2,
        ],
        'circle-color': '#ffffff',
        'circle-stroke-width': 1.5,
        'circle-stroke-color': '#111827',
      },
    },

    // 11. Foreground User GPS marker
    {
      'id': 'user-gps-halo',
      'type': 'circle',
      'source': userGpsSourceId,
      'paint': {
        'circle-radius': 18,
        'circle-color': 'rgba(37, 99, 235, 0.20)',
      },
    },
    {
      'id': 'user-gps-dot',
      'type': 'circle',
      'source': userGpsSourceId,
      'paint': {
        'circle-radius': 7,
        'circle-color': '#2563eb',
        'circle-stroke-width': 2.5,
        'circle-stroke-color': '#ffffff',
      },
    },

    // 12. Nearby radius reference ring
    {
      'id': 'nearby-radius-fill',
      'type': 'fill',
      'source': nearbyRadiusSourceId,
      'paint': {
        'fill-color': '#0ea5e9',
        'fill-opacity': 0.08,
      },
    },
    {
      'id': 'nearby-radius-line',
      'type': 'line',
      'source': nearbyRadiusSourceId,
      'paint': {
        'line-color': '#0284c7',
        'line-width': 2.0,
        'line-dasharray': [4, 3],
        'line-opacity': 0.85,
      },
    },

    // 12b. Resident MiBA 300 m free metered parking reference ring
    {
      'id': 'resident-miba-fill',
      'type': 'fill',
      'source': residentMibaSourceId,
      'paint': {
        'fill-color': '#10b981',
        'fill-opacity': 0.11,
      },
    },
    {
      'id': 'resident-miba-line',
      'type': 'line',
      'source': residentMibaSourceId,
      'paint': {
        'line-color': '#059669',
        'line-width': 2.4,
        'line-dasharray': [5, 3],
        'line-opacity': 0.9,
      },
    },

    // 13. Search destination pin (searchAnchor)
    {
      'id': 'search-anchor-halo',
      'type': 'circle',
      'source': searchAnchorSourceId,
      'paint': {
        'circle-radius': 16,
        'circle-color': 'rgba(249, 115, 22, 0.24)',
      },
    },
    {
      'id': 'search-anchor-dot',
      'type': 'circle',
      'source': searchAnchorSourceId,
      'paint': {
        'circle-radius': 7.5,
        'circle-color': '#f97316',
        'circle-stroke-width': 2.6,
        'circle-stroke-color': '#ffffff',
      },
    },
  ];
}

/// Applies dynamic regime colors and filters to all active layers inside
/// `style.batch(...)`.
void applyRegimeStyleUpdates({
  required StyleController style,
  required ParkingRegimeSnapshot regime,
  required LayerVisibility layers,
  required bool colorblindFriendly,
}) {
  final c = computeDynamicColors(regime, colorblindFriendly: colorblindFriendly);

  final colorExpr = Expression<Color>.raw([
    'match',
    ['get', 'rule'],
    0,
    c.free24Color,
    4,
    c.free45Color,
    2,
    c.prohib24Color,
    1,
    c.aveColor,
    3,
    c.aveColor,
    5,
    c.medSimpleColor,
    6,
    c.medProgColor,
    '#94a3b8',
  ]);

  final solidRules = c.solidRules;
  final dashedRules = c.dashedRules;

  final solidFilter = layers.onlyMapillaryAlerts
      ? Expression<bool>.raw([
          'all',
          [
            'in',
            ['get', 'rule'],
            ['literal', solidRules],
          ],
          [
            '==',
            ['get', 'mcnf'],
            2,
          ],
        ])
      : Expression<bool>.raw([
          'in',
          ['get', 'rule'],
          ['literal', solidRules],
        ]);

  final dashedFilter = layers.onlyMapillaryAlerts
      ? Expression<bool>.raw([
          'all',
          [
            'in',
            ['get', 'rule'],
            ['literal', dashedRules],
          ],
          [
            '==',
            ['get', 'mcnf'],
            2,
          ],
        ])
      : Expression<bool>.raw([
          'in',
          ['get', 'rule'],
          ['literal', dashedRules],
        ]);

  final veredasSolid = style.layers.get<LineStyleLayer>('veredas-solid');
  if (veredasSolid != null) {
    veredasSolid.filter = solidFilter;
    veredasSolid.color = colorExpr;
  }

  final veredasDashed = style.layers.get<LineStyleLayer>('veredas-dashed');
  if (veredasDashed != null) {
    veredasDashed.filter = dashedFilter;
    veredasDashed.color = colorExpr;
  }

  final ztFill = style.layers.get<FillStyleLayer>('zonas-tarifadas-fill');
  if (ztFill != null) {
    ztFill.color = Expression<Color>.raw([
      'match',
      ['get', 'tarifa'],
      'progresiva',
      c.zoneFillProg,
      c.zoneFillSimple,
    ]);
  }
  final ztLine = style.layers.get<LineStyleLayer>('zonas-tarifadas-line');
  if (ztLine != null) {
    ztLine.color = Expression<Color>.raw([
      'match',
      ['get', 'tarifa'],
      'progresiva',
      c.zoneLineProg,
      c.zoneLineSimple,
    ]);
  }

  final zrFill = style.layers.get<FillStyleLayer>('zonas-restringidas-fill');
  if (zrFill != null) {
    zrFill.color = Expression<Color>.raw(['literal', c.centroFill]);
  }
  final zrLine = style.layers.get<LineStyleLayer>('zonas-restringidas-line');
  if (zrLine != null) {
    zrLine.color = Expression<Color>.raw(['literal', c.centroLine]);
  }

  final viasLine = style.layers.get<LineStyleLayer>('vias-restringidas-line');
  if (viasLine != null) {
    viasLine.color = Expression<Color>.raw([
      'match',
      ['get', 'kind'],
      'convivencia',
      '#a855f7',
      'carril_exclusivo',
      c.aveColor,
      'puente_tunel',
      '#991b1b',
      '#94a3b8',
    ]);
  }

  final cajones = style.layers.get<CircleStyleLayer>('cajones-circle');
  if (cajones != null) {
    cajones.color = Expression<Color>.raw([
      'match',
      ['get', 'kind'],
      'carga_descarga',
      c.cajAzulColor,
      'parada_taxi',
      '#eab308',
      '#14b8a6',
    ]);
    cajones.strokeColor = Expression<Color>.raw([
      'match',
      ['get', 'kind'],
      'carga_descarga',
      c.cajAzulStroke,
      '#ffffff',
    ]);
  }

  final entornos = style.layers.get<CircleStyleLayer>('entornos-circle');
  if (entornos != null) {
    entornos.color = Expression<Color>.raw([
      'match',
      ['get', 'kind'],
      'escuela',
      c.schoolColor,
      'salud',
      '#dc2626',
      'emergencia',
      '#1d4ed8',
      'paso_nivel',
      '#b91c1c',
      'subte',
      '#0284c7',
      'banco',
      c.bancoColor,
      'embajada',
      c.embajadaColor,
      '#64748b',
    ]);
    entornos.strokeColor = Expression<Color>.raw([
      'case',
      [
        'all',
        [
          '==',
          ['get', 'kind'],
          'escuela',
        ],
        [
          '==',
          ['get', 'mly'],
          1,
        ],
      ],
      '#fde047',
      [
        'in',
        ['get', 'kind'],
        [
          'literal',
          ['emergencia', 'paso_nivel'],
        ],
      ],
      '#fde047',
      '#ffffff',
    ]);
  }

  final allActiveFeriaDows = [
    ...regime.feriaActiveDows,
    ...regime.feriaCrossingDows,
  ];
  final feriaColorExpr = <Object?>[
    'case',
    [
      'in',
      ['get', 'dow'],
      ['literal', regime.feriaActiveDows],
    ],
    '#e11d48',
    [
      'in',
      ['get', 'dow'],
      ['literal', regime.feriaCrossingDows],
    ],
    '#f97316',
    '#64748b',
  ];

  final feriasHalo = style.layers.get<LineStyleLayer>('ferias-line-halo');
  if (feriasHalo != null) {
    feriasHalo.color = Expression<Color>.raw([
      'case',
      [
        'in',
        ['get', 'dow'],
        ['literal', allActiveFeriaDows],
      ],
      '#fef08a',
      '#e2e8f0',
    ]);
  }
  final feriasLine = style.layers.get<LineStyleLayer>('ferias-line');
  if (feriasLine != null) {
    feriasLine.color = Expression<Color>.raw(feriaColorExpr);
  }

  final extras = style.layers.get<CircleStyleLayer>('extras-urbanos-circle');
  if (extras != null) {
    extras.color = Expression<Color>.raw([
      'case',
      [
        '==',
        ['get', 'kind'],
        'feria',
      ],
      feriaColorExpr,
      [
        '==',
        ['get', 'kind'],
        'deck',
      ],
      '#b45309',
      '#ea580c',
    ]);
    extras.strokeColor = Expression<Color>.raw([
      'case',
      [
        'all',
        [
          '==',
          ['get', 'kind'],
          'feria',
        ],
        [
          'in',
          ['get', 'dow'],
          ['literal', allActiveFeriaDows],
        ],
      ],
      '#fef08a',
      [
        '==',
        ['get', 'kind'],
        'ecobici',
      ],
      '#fef08a',
      '#ffffff',
    ]);
  }

  final mlySigns = style.layers.get<CircleStyleLayer>('mapillary-signs-circle');
  if (mlySigns != null) {
    mlySigns.filter = layers.onlyMapillaryAlerts
        ? Expression<bool>.raw([
            'all',
            [
              '==',
              ['get', 'recent'],
              1,
            ],
            [
              'in',
              ['get', 'cat'],
              [
                'literal',
                ['no_parking', 'no_stopping'],
              ],
            ],
          ])
        : Expression<bool>.raw([
            '==',
            ['get', 'recent'],
            1,
          ]);
  }

  final delitoFill = style.layers.get<FillStyleLayer>('delito-automotor-fill');
  if (delitoFill != null) {
    final nivField = regime.isNightTime ? 'niv_n' : 'niv_d';
    delitoFill.color = Expression<Color>.raw([
      'match',
      ['get', nivField],
      4,
      'rgba(185, 28, 28, 0.56)',
      3,
      'rgba(234, 88, 12, 0.44)',
      2,
      'rgba(245, 158, 11, 0.30)',
      1,
      'rgba(253, 224, 71, 0.18)',
      'rgba(253, 224, 71, 0.08)',
    ]);
  }
}

Expression<bool> buildVeredaSelectionFilter(SelectedFeature? selected) {
  if (selected is SelectedVereda) {
    final p = selected.props;
    if (p.id.isNotEmpty) {
      return Expression<bool>.raw([
        '==',
        [
          'to-string',
          ['get', 'id'],
        ],
        p.id,
      ]);
    }
    // Require non-empty `alt` for vector-tile attribute matching; segments
    // without house numbers (`alt == ''`) are highlighted via their exact
    // tapped geometry in `vereda-selected-geo-glow` so they never light up
    // the entire street.
    if (p.calle.isNotEmpty && p.alt.isNotEmpty) {
      return Expression<bool>.raw([
        'all',
        ['==', ['to-string', ['get', 'calle']], p.calle],
        ['==', ['to-string', ['get', 'alt']], p.alt],
        if (p.lado.isNotEmpty) ['==', ['to-string', ['get', 'lado']], p.lado],
        if (p.barrio.isNotEmpty)
          ['==', ['to-string', ['get', 'barrio']], p.barrio],
      ]);
    }
  }
  return Expression<bool>.raw([
    '==',
    [
      'to-string',
      ['get', 'calle'],
    ],
    '__none__',
  ]);
}

Expression<bool> _neverMatchFilter([String field = 'nombre']) =>
    Expression<bool>.raw([
      '==',
      [
        'to-string',
        ['get', field],
      ],
      '__none__',
    ]);

Expression<bool> _eqStr(String field, String value) => Expression<bool>.raw([
      '==',
      [
        'to-string',
        ['get', field],
      ],
      value,
    ]);

/// Returns true if [selected] belongs to a currently visible map layer
/// (and matches `onlyMapillaryAlerts` when active).
bool isSelectedFeatureVisibleInLayers(
  SelectedFeature? selected,
  LayerVisibility layers,
) {
  if (selected == null) return false;
  return switch (selected) {
    SelectedVereda(:final props) =>
      layers.veredas && (!layers.onlyMapillaryAlerts || props.mcnf == 2),
    SelectedBusZone() => layers.busZones,
    SelectedGarage() => layers.garages,
    SelectedCajon() => layers.cajones,
    SelectedEntorno() => layers.entornos,
    SelectedZonaRestringida() => layers.zonasRestringidas,
    SelectedViaRestringida() => layers.zonasRestringidas,
    SelectedExtraUrbano() => layers.extrasUrbanos,
    SelectedMapillarySign() => layers.mapillary,
    SelectedReport() => layers.community,
    SelectedDelitoAutomotor() => layers.delitoAutomotor,
    SelectedRiesgoHidrico() => layers.riesgoHidrico,
    SelectedCorteObra() => layers.cortesTransito,
    SelectedContenedor() => layers.contenedores,
    SelectedPlayaPublica() => layers.playasPublicas,
    SelectedCamaraControl() => layers.camarasControl,
    SelectedCargadorEv() => layers.cargadoresEv,
    SelectedArboladoRiesgo() => layers.arboladoRiesgo,
    SelectedEstadioAcarreo() => layers.estadiosAcarreo,
    SelectedOchava() => layers.ochavas,
    SelectedDriveway() => layers.driveways,
    SelectedReserva5m() => layers.reservas5m,
    SelectedPoint() => true,
  };
}

/// Updates vector-tile selection highlight filters for multi-tile features
/// (numbered vereda blocks, vías restringidas, and zonas restringidas).
/// Single-element point layers, bus stops, ferias, pasos a nivel, and
/// unnumbered vereda segments are highlighted via exact GeoJSON geometry in
/// [buildSelectedFeatureCollection].
void applySelectionHighlight({
  required StyleController style,
  required SelectedFeature? selected,
  required bool enabled,
  LayerVisibility? layers,
}) {
  final visible =
      layers == null || isSelectedFeatureVisibleInLayers(selected, layers);
  final active = enabled && visible ? selected : null;

  final verFilter = buildVeredaSelectionFilter(active);
  style.layers.get<LineStyleLayer>('vereda-selected-glow')?.filter = verFilter;

  style.layers.get<LineStyleLayer>('selected-via-outline')?.filter =
      active is SelectedViaRestringida
          ? Expression<bool>.raw([
              'all',
              ['==', ['get', 'kind'], active.props.kind.value],
              ['==', ['to-string', ['get', 'nombre']], active.props.nombre],
            ])
          : _neverMatchFilter('nombre');

  style.layers.get<LineStyleLayer>('selected-zona-outline')?.filter =
      active is SelectedZonaRestringida
          ? _eqStr('nombre', active.props.nombre)
          : _neverMatchFilter('nombre');
}

/// Builds the exact-geometry GeoJSON FeatureCollection for [selectedPointSourceId]
/// so tapping any point feature, bus stop, feria, paso a nivel, or unnumbered
/// vereda segment highlights ONLY that single tapped element.
GeoJsonData buildSelectedFeatureCollection(
  SelectedFeature? selected, {
  required bool enabled,
  LayerVisibility? layers,
}) {
  if (!enabled ||
      selected == null ||
      (layers != null && !isSelectedFeatureVisibleInLayers(selected, layers))) {
    return GeoJsonData.json(const {
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }

  Map<String, Object?>? feature;
  Map<String, Object?> pointFallback(String kind) => {
        'type': 'Feature',
        'properties': {'kind': kind},
        'geometry': {
          'type': 'Point',
          'coordinates': [selected.lngLat.lng, selected.lngLat.lat],
        },
      };

  final geom = selected.geometry;
  final geomType = geom?['type']?.toString() ?? '';
  final isLineGeom = geomType == 'LineString' || geomType == 'MultiLineString';
  final isPointGeom = geomType == 'Point';
  final isPolyGeom = geomType == 'Polygon' || geomType == 'MultiPolygon';

  switch (selected) {
    case SelectedVereda(:final props):
      // Numbered blocks use vector filter `vereda-selected-glow` so a block
      // spanning a tile seam stays whole. Unnumbered segments (`alt == ''`)
      // use their exact tapped geometry so they never highlight the whole street.
      if (props.id.isEmpty && props.alt.isEmpty) {
        if (isLineGeom && geom != null) {
          feature = {
            'type': 'Feature',
            'properties': const {'kind': 'vereda'},
            'geometry': geom,
          };
        } else {
          feature = pointFallback('point_sm');
        }
      }
    case SelectedBusZone():
      feature = isLineGeom && geom != null
          ? {
              'type': 'Feature',
              'properties': const {'kind': 'bus'},
              'geometry': geom,
            }
          : pointFallback('point_lg');
    case SelectedEntorno(:final props):
      if (props.kind == EntornoKind.pasoNivel) {
        feature = isLineGeom && geom != null
            ? {
                'type': 'Feature',
                'properties': const {'kind': 'paso'},
                'geometry': geom,
              }
            : pointFallback('point_lg');
      } else {
        feature = isPointGeom && geom != null
            ? {
                'type': 'Feature',
                'properties': const {'kind': 'point_lg'},
                'geometry': geom,
              }
            : pointFallback('point_lg');
      }
    case SelectedExtraUrbano(:final props):
      if (props.kind == ExtraUrbanoKind.feria) {
        feature = isLineGeom && geom != null
            ? {
                'type': 'Feature',
                'properties': const {'kind': 'feria'},
                'geometry': geom,
              }
            : pointFallback('point_lg');
      } else {
        feature = isPointGeom && geom != null
            ? {
                'type': 'Feature',
                'properties': const {'kind': 'point_lg'},
                'geometry': geom,
              }
            : pointFallback('point_lg');
      }
    case SelectedGarage():
    case SelectedReport():
    case SelectedPlayaPublica():
    case SelectedCamaraControl():
    case SelectedCargadorEv():
    case SelectedReserva5m():
      feature = isPointGeom && geom != null
          ? {
              'type': 'Feature',
              'properties': const {'kind': 'point_lg'},
              'geometry': geom,
            }
          : pointFallback('point_lg');
    case SelectedCajon():
    case SelectedMapillarySign():
    case SelectedContenedor():
    case SelectedOchava():
    case SelectedDriveway():
      feature = isPointGeom && geom != null
          ? {
              'type': 'Feature',
              'properties': const {'kind': 'point_sm'},
              'geometry': geom,
            }
          : pointFallback('point_sm');
    case SelectedCorteObra():
      feature = isLineGeom && geom != null
          ? {
              'type': 'Feature',
              'properties': const {'kind': 'extra_line'},
              'geometry': geom,
            }
          : pointFallback('point_lg');
    case SelectedDelitoAutomotor():
    case SelectedRiesgoHidrico():
    case SelectedArboladoRiesgo():
      feature = isPolyGeom && geom != null
          ? {
              'type': 'Feature',
              'properties': const {'kind': 'extra_poly'},
              'geometry': geom,
            }
          : pointFallback('point_lg');
    case SelectedEstadioAcarreo(:final props):
      if (props.kind == 'estadio_zona') {
        feature = isPolyGeom && geom != null
            ? {
                'type': 'Feature',
                'properties': const {'kind': 'extra_poly'},
                'geometry': geom,
              }
            : pointFallback('point_lg');
      } else {
        feature = isPointGeom && geom != null
            ? {
                'type': 'Feature',
                'properties': const {'kind': 'point_lg'},
                'geometry': geom,
              }
            : pointFallback('point_lg');
      }
    case SelectedPoint():
      feature = pointFallback('point_lg');
    case SelectedViaRestringida():
    case SelectedZonaRestringida():
      // Handled by vector filters across tiles.
      feature = null;
  }

  return GeoJsonData.json({
    'type': 'FeatureCollection',
    'features': feature == null ? const <Object?>[] : [feature],
  });
}

GeoJsonData buildPointFeatureCollection(LngLat? point) {
  return GeoJsonData.json({
    'type': 'FeatureCollection',
    'features': point == null
        ? const <Object?>[]
        : [
            {
              'type': 'Feature',
              'properties': const <String, Object?>{},
              'geometry': {
                'type': 'Point',
                'coordinates': [point.lng, point.lat],
              },
            },
          ],
  });
}

/// Resolves all distinct [SelectedFeature] hits at a tapped point, sorted by
/// interactive layer priority so the user can inspect overlapping layers
/// (e.g., bus stop + vereda + Mapillary sign at the same curb).
List<SelectedFeature> resolveAllSelectedFeatures({
  required LngLat tapLngLat,
  required List<RenderedFeature> hits,
  List<RenderedFeature> contextHits = const [],
  List<SignReport> reports = const [],
  int maxResults = 6,
}) {
  if (hits.isEmpty) return const [];

  final sorted = List<RenderedFeature>.from(hits)
    ..sort((a, b) {
      final ra = interactiveLayerIds.indexOf(a.layerId ?? '');
      final rb = interactiveLayerIds.indexOf(b.layerId ?? '');
      final normA = ra == -1 ? interactiveLayerIds.length + 1 : ra;
      final normB = rb == -1 ? interactiveLayerIds.length + 1 : rb;
      return normA.compareTo(normB);
    });

  final results = <SelectedFeature>[];
  final seenKeys = <String>{};

  for (final hit in sorted) {
    final resolved = _resolveSingleHit(
      tapLngLat: tapLngLat,
      hit: hit,
      contextHits: contextHits,
      reports: reports,
    );
    if (resolved == null) continue;
    final key = _selectedFeatureDedupKey(resolved);
    if (seenKeys.add(key)) {
      results.add(resolved);
      if (results.length >= maxResults) break;
    }
  }
  return results;
}

/// Resolves the highest-priority [SelectedFeature] from rendered map hits,
/// preserving exact layer priority and contextual alert extraction from
/// `src/components/ParkingMap.tsx`.
SelectedFeature? resolveSelectedFeature({
  required LngLat tapLngLat,
  required List<RenderedFeature> hits,
  List<RenderedFeature> contextHits = const [],
  List<SignReport> reports = const [],
}) {
  final all = resolveAllSelectedFeatures(
    tapLngLat: tapLngLat,
    hits: hits,
    contextHits: contextHits,
    reports: reports,
    maxResults: 1,
  );
  return all.isEmpty ? null : all.first;
}

Map<String, Object?>? _geometryToGeoJsonMap(Geometry? geom) {
  if (geom == null) return null;
  try {
    final decoded = jsonDecode(geom.toText());
    if (decoded is Map) {
      return Map<String, Object?>.from(decoded);
    }
  } catch (_) {}
  return null;
}

LngLat _pointLngLatOrTap(Map<String, Object?>? geom, LngLat fallback) {
  if (geom != null && geom['type'] == 'Point') {
    final coords = geom['coordinates'];
    if (coords is List && coords.length >= 2) {
      final lng = (coords[0] as num?)?.toDouble();
      final lat = (coords[1] as num?)?.toDouble();
      if (lng != null && lat != null) {
        return LngLat(lng, lat);
      }
    }
  }
  return fallback;
}

SelectedFeature? _resolveSingleHit({
  required LngLat tapLngLat,
  required RenderedFeature hit,
  required List<RenderedFeature> contextHits,
  required List<SignReport> reports,
}) {
  final lid = hit.layerId ?? '';
  final props = _asDynamicMap(hit.properties);
  final geom = _geometryToGeoJsonMap(hit.geometry);
  final pointLngLat = _pointLngLatOrTap(geom, tapLngLat);

  switch (lid) {
    case 'community-reports-circle':
      final rid = (props['id'] ?? '').toString();
      for (final r in reports) {
        if (r.id == rid) {
          return SelectedReport(
            LngLat(r.lng, r.lat),
            r,
            geometry: {
              'type': 'Point',
              'coordinates': [r.lng, r.lat],
            },
          );
        }
      }
      return null;
    case 'entornos-circle':
      return SelectedEntorno(
        pointLngLat,
        EntornoProps.fromMap(props),
        geometry: geom,
      );
    case 'pasos-nivel-zonas-line':
      return SelectedEntorno(
        tapLngLat,
        EntornoProps(
          kind: EntornoKind.pasoNivel,
          nombre: (props['nombre'] ?? 'Paso ferroviario a nivel').toString(),
          dir: (props['calle'] ?? '').toString(),
          barrio: (props['barrio'] ?? '').toString(),
          sub: 'Prohibido ±50 m a cada lado (100 m totales · Art. 7.1.9 b)',
          sched: '24h',
          rad: 50,
          src: 'osm_rail',
        ),
        geometry: geom,
      );
    case 'extras-urbanos-circle':
      return SelectedExtraUrbano(
        pointLngLat,
        ExtraUrbanoProps.fromMap(props),
        geometry: geom,
      );
    case 'ferias-line':
      return SelectedExtraUrbano(
        tapLngLat,
        ExtraUrbanoProps.fromMap(props),
        geometry: geom,
      );
    case 'mapillary-signs-circle':
      return SelectedMapillarySign(
        pointLngLat,
        MapillarySignProps.fromMap(props),
        geometry: geom,
      );
    case 'garajes-circle':
      return SelectedGarage(
        pointLngLat,
        GarageProps.fromMap(props),
        geometry: geom,
      );
    case 'cajones-circle':
      return SelectedCajon(
        pointLngLat,
        CajonProps.fromMap(props),
        geometry: geom,
      );
    case 'paradas-zonas-line':
      return SelectedBusZone(
        tapLngLat,
        BusZoneProps.fromMap(props),
        geometry: geom,
      );
    case 'veredas-solid':
    case 'veredas-dashed':
      final verProps = VeredaProps.fromMap(props);
      final alerts = extractVeredaContextAlerts(
        veredaConv: verProps.conv,
        contextHits: contextHits,
      );
      return SelectedVereda(
        tapLngLat,
        verProps,
        contextAlerts: alerts,
        geometry: geom,
      );
    case 'vias-restringidas-line':
      return SelectedViaRestringida(
        tapLngLat,
        ViaRestringidaProps.fromMap(props),
        geometry: geom,
      );
    case 'zonas-restringidas-fill':
      return SelectedZonaRestringida(
        tapLngLat,
        ZonaRestringidaProps.fromMap(props),
        geometry: geom,
      );
    case 'delito-automotor-fill':
      return SelectedDelitoAutomotor(
        tapLngLat,
        DelitoAutomotorProps.fromMap(props),
        geometry: geom,
      );
    case 'riesgo-hidrico-critico-fill':
    case 'riesgo-hidrico-monitoreo-fill':
    case 'riesgo-hidrico-cuenca-fill':
      return SelectedRiesgoHidrico(
        tapLngLat,
        RiesgoHidricoProps.fromMap(props),
        geometry: geom,
      );
    case 'cortes-obras-line':
      return SelectedCorteObra(
        tapLngLat,
        CorteObraProps.fromMap(props),
        geometry: geom,
      );
    case 'contenedores-circle':
      return SelectedContenedor(
        pointLngLat,
        ContenedorProps.fromMap(props),
        geometry: geom,
      );
    case 'playas-concesionadas-circle':
      return SelectedPlayaPublica(
        pointLngLat,
        PlayaPublicaProps.fromMap(props),
        geometry: geom,
      );
    case 'camaras-control-circle':
      return SelectedCamaraControl(
        pointLngLat,
        CamaraControlProps.fromMap(props),
        geometry: geom,
      );
    case 'cargadores-ev-circle':
      return SelectedCargadorEv(
        pointLngLat,
        CargadorEvProps.fromMap(props),
        geometry: geom,
      );
    case 'arbolado-riesgo-fill':
      return SelectedArboladoRiesgo(
        tapLngLat,
        ArboladoRiesgoProps.fromMap(props),
        geometry: geom,
      );
    case 'estadios-acarreo-circle':
      return SelectedEstadioAcarreo(
        pointLngLat,
        EstadioAcarreoProps.fromMap(props),
        geometry: geom,
      );
    case 'estadios-acarreo-fill':
      return SelectedEstadioAcarreo(
        tapLngLat,
        EstadioAcarreoProps.fromMap(props),
        geometry: geom,
      );
    case 'ochavas-circle':
      return SelectedOchava(
        pointLngLat,
        OchavaProps.fromMap(props),
        geometry: geom,
      );
    case 'driveways-circle':
      return SelectedDriveway(
        pointLngLat,
        DrivewayProps.fromMap(props),
        geometry: geom,
      );
    case 'reservas-5m-circle':
      return SelectedReserva5m(
        pointLngLat,
        Reserva5mProps.fromMap(props),
        geometry: geom,
      );
    default:
      return null;
  }
}

String _selectedFeatureDedupKey(SelectedFeature feat) {
  return switch (feat) {
    SelectedVereda(:final props) =>
      'vereda:${props.id.isNotEmpty ? props.id : '${props.calle}|${props.alt}|${props.lado}|${props.barrio}'}',
    SelectedBusZone(:final props) =>
      'bus:${props.calle}|${props.altura}|${props.lineas}',
    SelectedGarage(:final props) => 'garage:${props.nombre}|${props.dir}',
    SelectedCajon(:final props) =>
      'cajon:${props.kind.value}|${props.calle}|${props.label}|${props.horario}',
    SelectedEntorno(:final props) =>
      'entorno:${props.kind.value}|${props.nombre}|${props.dir}',
    SelectedExtraUrbano(:final props) =>
      'extra:${props.kind.value}|${props.nombre}|${props.dir}',
    SelectedMapillarySign(:final props) =>
      'mly:${props.id.isNotEmpty ? props.id : '${props.cat.value}|${props.calle}|${props.yr}|${props.dir}'}',
    SelectedViaRestringida(:final props) =>
      'via:${props.kind.value}|${props.nombre}',
    SelectedZonaRestringida(:final props) =>
      'zona:${props.kind}|${props.nombre}',
    SelectedReport(:final report) => 'report:${report.id}',
    SelectedDelitoAutomotor(:final props) => 'delito:${props.id}',
    SelectedRiesgoHidrico(:final props) => 'hidrico:${props.id}|${props.kind}',
    SelectedCorteObra(:final props) => 'corte:${props.id}|${props.nombre}',
    SelectedContenedor(:final props) =>
      'cont:${props.kind}|${props.dir}|${feat.lngLat.lng.toStringAsFixed(4)}|${feat.lngLat.lat.toStringAsFixed(4)}',
    SelectedPlayaPublica(:final props) => 'playa:${props.nombre}|${props.dir}',
    SelectedCamaraControl(:final props) => 'cam:${props.id}|${props.dir}',
    SelectedCargadorEv(:final props) => 'ev:${props.nombre}|${props.op}',
    SelectedArboladoRiesgo(:final props) => 'arb:${props.id}',
    SelectedEstadioAcarreo(:final props) =>
      'estadio:${props.kind}|${props.nombre}',
    SelectedOchava(:final props) =>
      'ochava:${props.calles}|${feat.lngLat.lng.toStringAsFixed(4)}|${feat.lngLat.lat.toStringAsFixed(4)}',
    SelectedDriveway(:final props) =>
      'driveway:${props.src}|${feat.lngLat.lng.toStringAsFixed(4)}|${feat.lngLat.lat.toStringAsFixed(4)}',
    SelectedReserva5m(:final props) =>
      'reserva5m:${props.kind}|${feat.lngLat.lng.toStringAsFixed(4)}|${feat.lngLat.lat.toStringAsFixed(4)}',
    SelectedPoint() =>
      'point:${feat.lngLat.lng.toStringAsFixed(5)}|${feat.lngLat.lat.toStringAsFixed(5)}',
  };
}

List<String> extractVeredaContextAlerts({
  required int veredaConv,
  required List<RenderedFeature> contextHits,
}) {
  final alerts = <String>{};
  for (final ch in contextHits) {
    final clid = ch.layerId ?? '';
    final cp = _asDynamicMap(ch.properties);
    if (clid == 'zonas-restringidas-fill') {
      alerts.add(
        'Área Ambiental Centro (Ley 5.786, Lun–Vie 11–16 h · trámite REBAC actualmente suspendido / libre circulación vigente)',
      );
    } else if (clid == 'pasos-nivel-zonas-line') {
      alerts.add(
        'Paso ferroviario a nivel cercano (prohibido ±50 m · Art. 7.1.9 b)',
      );
    } else if (clid == 'vias-restringidas-line') {
      final kind = (cp['kind'] ?? '').toString();
      if (kind == 'convivencia') {
        if (veredaConv == 0) {
          alerts.add(
            'Calle de convivencia / peatonal cercana (prohibido 24 h sin cartel, salvo dársenas)',
          );
        }
      } else if (kind == 'carril_exclusivo') {
        final name = (cp['nombre'] ?? '').toString();
        alerts.add(
          '${name.isNotEmpty ? name : 'Carril exclusivo'} (Art. 7.1.9 n)',
        );
      } else if (kind == 'puente_tunel') {
        alerts.add('Puente / túnel / bajo nivel (prohibido 24 h sin cartel)');
      }
    } else if (clid == 'entornos-circle') {
      final kind = (cp['kind'] ?? '').toString();
      if (kind == 'escuela') {
        final hasMly = (cp['mly'] as num?)?.toInt() == 1;
        alerts.add(
          hasMly
              ? 'Escuela cercana con cartel detectado (posible Sube y Baja / ±10 m escolar)'
              : 'Escuela cercana (±10 m en horario escolar · verificá Sube y Baja)',
        );
      } else if (kind == 'salud') {
        alerts.add('Centro de salud cercano (±10 m 24 h · Art. 7.1.9 l.1)');
      } else if (kind == 'emergencia') {
        alerts.add(
          'Comisaría/Bomberos cercano (prohib. estac. y det. 24 h sin cartel)',
        );
      } else if (kind == 'subte') {
        alerts.add(
          'Boca de Subte cercana (prohibido frente a boca 24 h sin cartel)',
        );
      } else if (kind == 'banco') {
        alerts.add(
          'Banco cercano (±10 m Lun–Vie 10–15 h · sin detención)',
        );
      } else if (kind == 'embajada') {
        alerts.add('Embajada/Consulado cercano (reserva en horario de atención)');
      }
    } else if (clid == 'extras-urbanos-circle' || clid == 'ferias-line') {
      final kind = (cp['kind'] ?? '').toString();
      if (kind == 'feria') {
        final sched = formatFeriaWeeklySchedule(
          dow: (cp['dow'] as num?)?.toInt(),
          h0: (cp['h0'] as num?)?.toInt(),
          h1: (cp['h1'] as num?)?.toInt(),
          dia: cp['dia']?.toString(),
          horario: cp['horario']?.toString(),
        );
        alerts.add(
          sched.isNotEmpty
              ? 'Feria Barrial FIAB en esta cuadra ($sched)'
              : 'Feria Barrial FIAB en esta cuadra',
        );
      } else if (kind == 'deck') {
        alerts.add('Deck gastronómico otorgado en esta cuadra');
      } else if (kind == 'ecobici') {
        alerts.add('Estación Ecobici sobre calzada en esta cuadra');
      }
    }
    if (alerts.length >= 4) break;
  }
  return alerts.toList(growable: false);
}

Map<String, dynamic> _asDynamicMap(Map<String, Object?> raw) {
  return Map<String, dynamic>.from(raw);
}

/// Builds a geodesic circle polygon GeoJSON for the nearby search radius ring.
GeoJsonData buildNearbyRadiusFeatureCollection(
  LngLat? center,
  int? radiusMeters, {
  int steps = 64,
}) {
  if (center == null || radiusMeters == null || radiusMeters <= 0) {
    return GeoJsonData.json(const {
      'type': 'FeatureCollection',
      'features': <Object>[],
    });
  }
  const earthRadiusM = 6371008.8;
  final latRad = center.lat * math.pi / 180.0;
  final dLat = (radiusMeters / earthRadiusM) * (180.0 / math.pi);
  final dLng = dLat / math.cos(latRad).abs().clamp(0.01, 1.0);
  final ring = <List<double>>[];
  for (var i = 0; i <= steps; i++) {
    final theta = (i / steps) * 2.0 * math.pi;
    ring.add([
      center.lng + dLng * math.cos(theta),
      center.lat + dLat * math.sin(theta),
    ]);
  }
  return GeoJsonData.json({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Polygon',
          'coordinates': [ring],
        },
        'properties': {'radiusMeters': radiusMeters},
      },
    ],
  });
}

/// Builds a GeoJSON LineString FeatureCollection for the active in-app route.
GeoJsonData buildRouteFeatureCollection(ParkingRouteResult? route) {
  if (route == null || route.points.length < 2) {
    return GeoJsonData.json(const {
      'type': 'FeatureCollection',
      'features': <Object>[],
    });
  }
  return GeoJsonData.json({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            for (final p in route.points) [p.lng, p.lat],
          ],
        },
        'properties': {
          'mode': route.mode.value,
          'isToParkedCar': route.isToParkedCar,
          'isStraightLineFallback': route.isStraightLineFallback,
        },
      },
    ],
  });
}
