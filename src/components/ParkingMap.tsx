import { memo, useEffect, useRef } from 'react';
import maplibregl from 'maplibre-gl';
import { PMTiles, Protocol } from 'pmtiles';
import { CachedPmtilesSource } from '../core/pmtilesCacheSource';
import type {
  ArboladoRiesgoProps,
  BusZoneProps,
  CajonProps,
  CamaraControlProps,
  CargadorEvProps,
  ContenedorProps,
  CorteObraProps,
  DelitoAutomotorProps,
  DrivewayProps,
  EntornoProps,
  EstadioAcarreoProps,
  ExtraUrbanoProps,
  GarageProps,
  LayerVisibility,
  MapillarySignProps,
  OchavaProps,
  ParkingSession,
  PlayaPublicaProps,
  Reserva5mProps,
  RiesgoHidricoProps,
  SelectedFeature,
  SignReport,
  VeredaProps,
  ViaRestringidaProps,
  ZonaRestringidaProps,
} from '../types/parking';
import {
  formatFeriaWeeklySchedule,
  isSelectedFeatureVisibleInLayers,
  type RegimeWindowResult,
} from '../core/parkingRules';
import type { MapOrientation, MapViewport } from '../core/preferences';
import type { ParkingRouteResult } from '../core/routing';

let pmtilesProtocol: Protocol | null = null;
function ensurePmtilesProtocol(archiveHttpUrl: string) {
  if (!pmtilesProtocol) {
    pmtilesProtocol = new Protocol();
    maplibregl.addProtocol('pmtiles', pmtilesProtocol.tile);
  }
  if (!pmtilesProtocol.get(archiveHttpUrl)) {
    const cachedSource = new CachedPmtilesSource(archiveHttpUrl);
    pmtilesProtocol.add(new PMTiles(cachedSource));
  }
}

const STYLE_LIGHT = 'https://tiles.openfreemap.org/styles/positron';
const STYLE_DARK = 'https://tiles.openfreemap.org/styles/dark';

function buildOfflineFallbackStyle(dark: boolean): maplibregl.StyleSpecification {
  return {
    version: 8,
    sources: {},
    layers: [
      {
        id: 'baquia-offline-background',
        type: 'background',
        paint: {
          'background-color': dark ? '#0f172a' : '#f1f5f9',
        },
      },
    ],
  };
}

async function resolveBasemapStyle(
  dark: boolean,
): Promise<string | maplibregl.StyleSpecification> {
  const url = dark ? STYLE_DARK : STYLE_LIGHT;
  if (typeof navigator !== 'undefined' && navigator.onLine === false) {
    try {
      if (typeof caches !== 'undefined') {
        const cached = await caches.match(url);
        if (cached && cached.ok) {
          const parsed = (await cached.json()) as maplibregl.StyleSpecification;
          if (parsed && typeof parsed === 'object' && parsed.version === 8) {
            return parsed;
          }
        }
      }
    } catch {
      // Fall through to offline solid background style
    }
    return buildOfflineFallbackStyle(dark);
  }
  return url;
}

export interface ParkingMapHandle {
  flyTo: (lng: number, lat: number, zoom?: number) => void;
  resetNorth?: () => void;
  fitBounds?: (bounds: [[number, number], [number, number]]) => void;
}

interface ParkingMapProps {
  darkMode: boolean;
  initialView: MapViewport;
  layers: LayerVisibility;
  aveWindow: RegimeWindowResult;
  medWindow: RegimeWindowResult;
  cajWindow: RegimeWindowResult;
  centroWindow: RegimeWindowResult;
  schoolWindow: RegimeWindowResult;
  bancoWindow: RegimeWindowResult;
  embajadaWindow: RegimeWindowResult;
  feriaActiveDows: number[];
  feriaCrossingDows: number[];
  isNightTime?: boolean;
  liveCortesFeatures?: GeoJSON.Feature[];
  reports: SignReport[];
  activeSession: ParkingSession | null;
  activeRoute?: ParkingRouteResult | null;
  reportPickMode: boolean;
  nearbyCenter: { lng: number; lat: number } | null;
  nearbyRadiusMeters: number | null;
  residentMibaCenter?: { lng: number; lat: number } | null;
  mapOrientation?: MapOrientation;
  selectedFeature?: SelectedFeature;
  highlightSelectedElement?: boolean;
  colorblindFriendly?: boolean;
  reducedMotion?: boolean;
  onSelectFeature: (feat: SelectedFeature) => void;
  onPickReportLocation: (info: {
    lng: number;
    lat: number;
    street: string;
    altura: string;
    lado: 'I' | 'D' | '';
    barrio: string;
  }) => void;
  onMoveEnd?: (view: MapViewport) => void;
  onGpsUpdate?: (lng: number, lat: number, timestampMs: number) => void;
  mapHandleRef: React.MutableRefObject<ParkingMapHandle | null>;
}

const INTERACTIVE_LAYERS = [
  'community-reports-circle',
  'estadios-acarreo-circle',
  'cargadores-ev-circle',
  'playas-concesionadas-circle',
  'camaras-control-circle',
  'cortes-live-circle',
  'cortes-live-line',
  'cortes-obras-line',
  'entornos-circle',
  'extras-urbanos-circle',
  'ferias-line',
  'mapillary-signs-circle',
  'reservas-5m-circle',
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

const POLYGON_INTERACTIVE_LAYERS = new Set<string>([
  'estadios-acarreo-fill',
  'riesgo-hidrico-critico-fill',
  'riesgo-hidrico-monitoreo-fill',
  'riesgo-hidrico-cuenca-fill',
  'delito-automotor-fill',
  'arbolado-riesgo-fill',
  'zonas-restringidas-fill',
]);

const CONTEXT_CHECK_LAYERS = [
  'entornos-circle',
  'pasos-nivel-zonas-line',
  'extras-urbanos-circle',
  'ferias-line',
  'vias-restringidas-line',
  'zonas-restringidas-fill',
];

const RADIUS_ONLY_LAYERS = [
  'paradas-zonas-halo',
  'paradas-zonas-line',
  'pasos-nivel-zonas-halo',
  'pasos-nivel-zonas-line',
  'cajones-circle',
  'garajes-circle',
  'garajes-label',
  'entornos-circle',
  'entornos-label',
  'ciclovias-line',
  'metrobus-line',
  'vias-restringidas-line',
  'zonas-restringidas-fill',
  'zonas-restringidas-line',
  'zonas-tarifadas-fill',
  'zonas-tarifadas-line',
  'playas-concesionadas-circle',
  'playas-concesionadas-label',
  'camaras-control-circle',
  'cargadores-ev-circle',
  'cargadores-ev-label',
  'contenedores-circle',
  'cortes-obras-line',
  'estadios-acarreo-circle',
  'estadios-acarreo-label',
];

function haversineMeters(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const R = 6371000;
  const toRad = (d: number) => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function buildGeoCircleRing(lat: number, lng: number, radiusMeters: number, steps = 64): [number, number][] {
  const latDelta = radiusMeters / 111320;
  const cosLat = Math.max(0.2, Math.cos((lat * Math.PI) / 180));
  const lngDelta = radiusMeters / (111320 * cosLat);
  const pts: [number, number][] = [];
  for (let i = 0; i <= steps; i++) {
    const theta = (i / steps) * 2 * Math.PI;
    pts.push([lng + lngDelta * Math.cos(theta), lat + latDelta * Math.sin(theta)]);
  }
  return pts;
}

function buildDistanceFilter(
  center: { lng: number; lat: number } | null,
  radiusMeters: number | null,
): maplibregl.ExpressionSpecification | null {
  if (!center || !radiusMeters || radiusMeters <= 0) return null;
  return [
    '<=',
    ['distance', { type: 'Point', coordinates: [center.lng, center.lat] }],
    radiusMeters,
  ] as unknown as maplibregl.ExpressionSpecification;
}

function composeFilter(
  base: maplibregl.FilterSpecification | null,
  distFilter: maplibregl.ExpressionSpecification | null,
): maplibregl.FilterSpecification | null {
  if (base && distFilter) return ['all', base, distFilter] as maplibregl.FilterSpecification;
  return base || (distFilter as maplibregl.FilterSpecification | null) || null;
}

function computeDynamicColors(
  aveW: RegimeWindowResult,
  medW: RegimeWindowResult,
  cajW: RegimeWindowResult,
  centroW: RegimeWindowResult,
  schoolW: RegimeWindowResult,
  bancoW: RegimeWindowResult,
  embajadaW: RegimeWindowResult,
  colorblindFriendly: boolean,
) {
  const free24Color = colorblindFriendly ? '#0072b2' : '#10b981';
  const free45Color = colorblindFriendly ? '#56b4e9' : '#14b8a6';
  const prohib24Color = colorblindFriendly ? '#d55e00' : '#ef4444';
  const tempFreeColor = colorblindFriendly ? '#56b4e9' : '#84cc16';

  const aveColor = aveW.nowActive
    ? colorblindFriendly
      ? '#e69f00'
      : '#f59e0b'
    : aveW.crossesIntoActive
      ? '#f97316'
      : tempFreeColor;
  const aveDashed = !aveW.nowActive;

  const medSimpleColor = medW.nowActive ? '#3b82f6' : medW.crossesIntoActive ? '#0ea5e9' : tempFreeColor;
  const medProgColor = medW.nowActive
    ? colorblindFriendly
      ? '#cc79a7'
      : '#8b5cf6'
    : medW.crossesIntoActive
      ? '#c026d3'
      : tempFreeColor;
  const medDashed = !medW.nowActive;

  const cajAzulColor = cajW.nowActive ? '#4f46e5' : cajW.crossesIntoActive ? '#f97316' : tempFreeColor;
  const cajAzulStroke = cajW.crossesIntoActive ? prohib24Color : '#ffffff';

  const zoneFillSimple = medW.nowActive
    ? 'rgba(59, 130, 246, 0.22)'
    : medW.crossesIntoActive
      ? 'rgba(14, 165, 233, 0.20)'
      : 'rgba(132, 204, 22, 0.14)';
  const zoneFillProg = medW.nowActive
    ? 'rgba(139, 92, 246, 0.22)'
    : medW.crossesIntoActive
      ? 'rgba(192, 38, 211, 0.20)'
      : 'rgba(132, 204, 22, 0.14)';
  const zoneLineSimple = medW.nowActive ? '#2563eb' : medW.crossesIntoActive ? '#0284c7' : '#65a30d';
  const zoneLineProg = medW.nowActive ? '#7c3aed' : medW.crossesIntoActive ? '#a21caf' : '#65a30d';

  // Ley 5.786 Área Ambiental Buenos Aires Centro (Lun-Vie 11-16h)
  const centroFill = centroW.nowActive
    ? 'rgba(225, 29, 72, 0.17)'
    : centroW.crossesIntoActive
      ? 'rgba(249, 115, 22, 0.15)'
      : 'rgba(100, 116, 139, 0.08)';
  const centroLine = centroW.nowActive ? '#e11d48' : centroW.crossesIntoActive ? '#ea580c' : '#64748b';

  // Entornos dinámicos según horario
  const schoolColor = schoolW.nowActive ? '#d97706' : schoolW.crossesIntoActive ? '#f97316' : '#64748b';
  const bancoColor = bancoW.nowActive ? '#7c3aed' : bancoW.crossesIntoActive ? '#f97316' : '#64748b';
  const embajadaColor = embajadaW.nowActive ? '#0f766e' : embajadaW.crossesIntoActive ? '#f97316' : '#64748b';

  return {
    free24Color,
    free45Color,
    prohib24Color,
    aveColor,
    aveDashed,
    medSimpleColor,
    medProgColor,
    medDashed,
    cajAzulColor,
    cajAzulStroke,
    zoneFillSimple,
    zoneFillProg,
    zoneLineSimple,
    zoneLineProg,
    centroFill,
    centroLine,
    schoolColor,
    bancoColor,
    embajadaColor,
  };
}

export const ParkingMap = memo(function ParkingMap({
  darkMode,
  initialView,
  layers,
  aveWindow,
  medWindow,
  cajWindow,
  centroWindow,
  schoolWindow,
  bancoWindow,
  embajadaWindow,
  feriaActiveDows,
  feriaCrossingDows,
  isNightTime = false,
  liveCortesFeatures = [],
  reports,
  activeSession,
  activeRoute = null,
  reportPickMode,
  nearbyCenter,
  nearbyRadiusMeters,
  residentMibaCenter = null,
  mapOrientation = 'northUp',
  selectedFeature = null,
  highlightSelectedElement = true,
  colorblindFriendly = false,
  reducedMotion = false,
  onSelectFeature,
  onPickReportLocation,
  onMoveEnd,
  onGpsUpdate,
  mapHandleRef,
}: ParkingMapProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const styleReadyRef = useRef(false);
  const fallbackAppliedRef = useRef(false);
  const hoverCountRef = useRef(0);
  const prevLayerVisRef = useRef<Record<string, boolean>>({});

  // Keep latest callbacks/props in refs for event listeners
  const propsRef = useRef({
    darkMode,
    layers,
    aveWindow,
    medWindow,
    cajWindow,
    centroWindow,
    schoolWindow,
    bancoWindow,
    embajadaWindow,
    feriaActiveDows,
    feriaCrossingDows,
    isNightTime,
    liveCortesFeatures,
    reports,
    activeSession,
    activeRoute,
    reportPickMode,
    nearbyCenter,
    nearbyRadiusMeters,
    residentMibaCenter,
    mapOrientation,
    selectedFeature,
    highlightSelectedElement,
    colorblindFriendly,
    reducedMotion,
    onSelectFeature,
    onPickReportLocation,
    onMoveEnd,
    onGpsUpdate,
  });
  propsRef.current = {
    darkMode,
    layers,
    aveWindow,
    medWindow,
    cajWindow,
    centroWindow,
    schoolWindow,
    bancoWindow,
    embajadaWindow,
    feriaActiveDows,
    feriaCrossingDows,
    isNightTime,
    liveCortesFeatures,
    reports,
    activeSession,
    activeRoute,
    reportPickMode,
    nearbyCenter,
    nearbyRadiusMeters,
    residentMibaCenter,
    mapOrientation,
    selectedFeature,
    highlightSelectedElement,
    colorblindFriendly,
    reducedMotion,
    onSelectFeature,
    onPickReportLocation,
    onMoveEnd,
    onGpsUpdate,
  };

  function syncResidentMibaOverlay(map: maplibregl.Map) {
    if (!styleReadyRef.current) return;
    const mc = propsRef.current.residentMibaCenter;
    const src = map.getSource('resident-miba-src') as maplibregl.GeoJSONSource | undefined;
    if (!src) return;
    if (!mc) {
      src.setData({ type: 'FeatureCollection', features: [] });
      return;
    }
    const ring = buildGeoCircleRing(mc.lat, mc.lng, 300, 64);
    src.setData({
      type: 'FeatureCollection',
      features: [
        {
          type: 'Feature',
          properties: {},
          geometry: { type: 'Polygon', coordinates: [ring] },
        },
      ],
    });
  }

  function syncNearbyOverlay(map: maplibregl.Map) {
    if (!styleReadyRef.current) return;
    const { nearbyCenter: nc, nearbyRadiusMeters: nr } = propsRef.current;
    const ringSrc = map.getSource('nearby-radius-src') as maplibregl.GeoJSONSource | undefined;
    const dotSrc = map.getSource('nearby-center-src') as maplibregl.GeoJSONSource | undefined;
    if (ringSrc) {
      ringSrc.setData({
        type: 'FeatureCollection',
        features:
          nc && nr && nr > 0
            ? [
                {
                  type: 'Feature',
                  properties: {},
                  geometry: {
                    type: 'LineString',
                    coordinates: buildGeoCircleRing(nc.lat, nc.lng, nr, 64),
                  },
                },
              ]
            : [],
      });
    }
    if (dotSrc) {
      dotSrc.setData({
        type: 'FeatureCollection',
        features:
          nc && nr && nr > 0
            ? [
                {
                  type: 'Feature',
                  properties: {},
                  geometry: { type: 'Point', coordinates: [nc.lng, nc.lat] },
                },
              ]
            : [],
      });
    }
  }

  function syncRegimeStyle(map: maplibregl.Map) {
    if (!styleReadyRef.current) return;
    const {
      layers: ly,
      aveWindow: aveW,
      medWindow: medW,
      cajWindow: cajW,
      centroWindow: centroW,
      schoolWindow: schoolW,
      bancoWindow: bancoW,
      embajadaWindow: embajadaW,
      feriaActiveDows,
      feriaCrossingDows,
      nearbyCenter: nc,
      nearbyRadiusMeters: nr,
      colorblindFriendly: cb,
    } = propsRef.current;
    const c = computeDynamicColors(aveW, medW, cajW, centroW, schoolW, bancoW, embajadaW, cb);
    const distFilter = buildDistanceFilter(nc, nr);

    const solidRules: number[] = [0, 2, 4];
    const dashedRules: number[] = [];
    if (c.aveDashed) dashedRules.push(1, 3);
    else solidRules.push(1, 3);
    if (c.medDashed) dashedRules.push(5, 6);
    else solidRules.push(5, 6);

    const colorExpr: maplibregl.ExpressionSpecification = [
      'match',
      ['get', 'rule'],
      0, c.free24Color,
      4, c.free45Color,
      2, c.prohib24Color,
      1, c.aveColor,
      3, c.aveColor,
      5, c.medSimpleColor,
      6, c.medProgColor,
      '#94a3b8',
    ];

    const solidBase: maplibregl.FilterSpecification = ly.onlyMapillaryAlerts
      ? ['all', ['in', ['get', 'rule'], ['literal', solidRules]], ['==', ['get', 'mcnf'], 2]]
      : ['in', ['get', 'rule'], ['literal', solidRules]];

    const dashedBase: maplibregl.FilterSpecification = ly.onlyMapillaryAlerts
      ? ['all', ['in', ['get', 'rule'], ['literal', dashedRules]], ['==', ['get', 'mcnf'], 2]]
      : ['in', ['get', 'rule'], ['literal', dashedRules]];

    if (map.getLayer('veredas-solid')) {
      map.setFilter('veredas-solid', composeFilter(solidBase, distFilter));
      map.setPaintProperty('veredas-solid', 'line-color', colorExpr);
    }
    if (map.getLayer('veredas-dashed')) {
      map.setFilter('veredas-dashed', composeFilter(dashedBase, distFilter));
      map.setPaintProperty('veredas-dashed', 'line-color', colorExpr);
    }
    if (map.getLayer('veredas-alert-casing')) {
      map.setFilter('veredas-alert-casing', composeFilter(['==', ['get', 'mcnf'], 2], distFilter));
    }

    if (map.getLayer('zonas-tarifadas-fill')) {
      map.setPaintProperty('zonas-tarifadas-fill', 'fill-color', [
        'match',
        ['get', 'tarifa'],
        'progresiva',
        c.zoneFillProg,
        c.zoneFillSimple,
      ]);
    }
    if (map.getLayer('zonas-tarifadas-line')) {
      map.setPaintProperty('zonas-tarifadas-line', 'line-color', [
        'match',
        ['get', 'tarifa'],
        'progresiva',
        c.zoneLineProg,
        c.zoneLineSimple,
      ]);
    }

    // Ley 5.786 Área Ambiental Buenos Aires Centro (Lun-Vie 11-16h)
    if (map.getLayer('zonas-restringidas-fill')) {
      map.setPaintProperty('zonas-restringidas-fill', 'fill-color', c.centroFill);
    }
    if (map.getLayer('zonas-restringidas-line')) {
      map.setPaintProperty('zonas-restringidas-line', 'line-color', c.centroLine);
    }

    // Vías restringidas (convivencia 24h, carriles exclusivos con horario ave, puentes/túneles 24h)
    if (map.getLayer('vias-restringidas-line')) {
      map.setPaintProperty('vias-restringidas-line', 'line-color', [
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

    if (map.getLayer('cajones-circle')) {
      map.setPaintProperty('cajones-circle', 'circle-color', [
        'match',
        ['get', 'kind'],
        'carga_descarga',
        c.cajAzulColor,
        'parada_taxi',
        '#eab308',
        '#14b8a6',
      ]);
      map.setPaintProperty('cajones-circle', 'circle-stroke-color', [
        'match',
        ['get', 'kind'],
        'carga_descarga',
        c.cajAzulStroke,
        '#ffffff',
      ]);
    }

    // Entornos sensibles con evaluación horaria (escuelas, bancos, embajadas vs 24h)
    if (map.getLayer('entornos-circle')) {
      map.setPaintProperty('entornos-circle', 'circle-color', [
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
      map.setPaintProperty('entornos-circle', 'circle-stroke-color', [
        'case',
        ['all', ['==', ['get', 'kind'], 'escuela'], ['==', ['get', 'mly'], 1]],
        '#fde047',
        ['in', ['get', 'kind'], ['literal', ['emergencia', 'paso_nivel']]],
        '#fde047',
        '#ffffff',
      ]);
    }

    // Extras urbanos: Ferias FIAB como líneas por cuadra + puntos (decks, Ecobici y 1 predio cerrado)
    const feriaLineBase: maplibregl.FilterSpecification = [
      'all',
      ['==', ['get', 'kind'], 'feria'],
      ['==', ['geometry-type'], 'LineString'],
    ];
    const extrasPointBase: maplibregl.FilterSpecification = ['==', ['geometry-type'], 'Point'];
    const feriaLineColor: maplibregl.ExpressionSpecification = [
      'case',
      ['in', ['get', 'dow'], ['literal', feriaActiveDows]],
      '#e11d48',
      ['in', ['get', 'dow'], ['literal', feriaCrossingDows]],
      '#f97316',
      '#64748b',
    ];
    const feriaHaloColor: maplibregl.ExpressionSpecification = [
      'case',
      ['in', ['get', 'dow'], ['literal', [...feriaActiveDows, ...feriaCrossingDows]]],
      '#fef08a',
      '#e2e8f0',
    ];
    if (map.getLayer('ferias-line-halo')) {
      map.setFilter('ferias-line-halo', composeFilter(feriaLineBase, distFilter));
      map.setPaintProperty('ferias-line-halo', 'line-color', feriaHaloColor);
    }
    if (map.getLayer('ferias-line')) {
      map.setFilter('ferias-line', composeFilter(feriaLineBase, distFilter));
      map.setPaintProperty('ferias-line', 'line-color', feriaLineColor);
    }
    if (map.getLayer('ferias-label')) {
      map.setFilter('ferias-label', composeFilter(feriaLineBase, distFilter));
    }
    if (map.getLayer('extras-urbanos-circle')) {
      map.setFilter('extras-urbanos-circle', composeFilter(extrasPointBase, distFilter));
      map.setPaintProperty('extras-urbanos-circle', 'circle-color', [
        'case',
        ['==', ['get', 'kind'], 'feria'],
        feriaLineColor,
        ['==', ['get', 'kind'], 'deck'],
        '#b45309',
        '#ea580c',
      ]);
      map.setPaintProperty('extras-urbanos-circle', 'circle-stroke-color', [
        'case',
        [
          'all',
          ['==', ['get', 'kind'], 'feria'],
          ['in', ['get', 'dow'], ['literal', [...feriaActiveDows, ...feriaCrossingDows]]],
        ],
        '#fef08a',
        ['==', ['get', 'kind'], 'ecobici'],
        '#fef08a',
        '#ffffff',
      ]);
    }
    if (map.getLayer('extras-urbanos-label')) {
      map.setFilter('extras-urbanos-label', composeFilter(extrasPointBase, distFilter));
    }

    if (map.getLayer('mapillary-signs-circle')) {
      const mlyBase: maplibregl.FilterSpecification = ly.onlyMapillaryAlerts
        ? ['all', ['==', ['get', 'recent'], 1], ['in', ['get', 'cat'], ['literal', ['no_parking', 'no_stopping']]]]
        : ['==', ['get', 'recent'], 1];
      map.setFilter('mapillary-signs-circle', composeFilter(mlyBase, distFilter));
    }

    for (const lid of RADIUS_ONLY_LAYERS) {
      if (map.getLayer(lid)) {
        map.setFilter(lid, distFilter);
      }
    }

    // Dynamic day vs. night risk coloring for Delito Automotor hex grid
    if (map.getLayer('delito-automotor-fill')) {
      const nivField = propsRef.current.isNightTime ? 'niv_n' : 'niv_d';
      map.setPaintProperty('delito-automotor-fill', 'fill-color', [
        'match',
        ['get', nivField],
        4, 'rgba(185, 28, 28, 0.56)',
        3, 'rgba(234, 88, 12, 0.44)',
        2, 'rgba(245, 158, 11, 0.30)',
        1, 'rgba(253, 224, 71, 0.18)',
        'rgba(253, 224, 71, 0.08)',
      ]);
    }

    syncNearbyOverlay(map);
    syncResidentMibaOverlay(map);
  }

  function syncLayerVisibility(map: maplibregl.Map, forceAll = false) {
    if (!styleReadyRef.current) return;
    const { layers: ly } = propsRef.current;
    const visMap: [string, boolean][] = [
      ['veredas-solid', ly.veredas],
      ['veredas-dashed', ly.veredas],
      ['veredas-alert-casing', ly.veredas],
      ['zonas-tarifadas-fill', ly.veredas],
      ['zonas-tarifadas-line', ly.veredas],
      ['zonas-restringidas-fill', ly.zonasRestringidas],
      ['zonas-restringidas-line', ly.zonasRestringidas],
      ['vias-restringidas-line', ly.zonasRestringidas],
      ['cajones-circle', ly.cajones],
      ['ciclovias-line', ly.ciclovias],
      ['metrobus-line', ly.metrobus],
      ['paradas-zonas-halo', ly.busZones],
      ['paradas-zonas-line', ly.busZones],
      ['pasos-nivel-zonas-halo', ly.entornos],
      ['pasos-nivel-zonas-line', ly.entornos],
      ['entornos-circle', ly.entornos],
      ['entornos-label', ly.entornos],
      ['ferias-line-halo', ly.extrasUrbanos],
      ['ferias-line', ly.extrasUrbanos],
      ['ferias-label', ly.extrasUrbanos],
      ['extras-urbanos-circle', ly.extrasUrbanos],
      ['extras-urbanos-label', ly.extrasUrbanos],
      ['garajes-circle', ly.garages],
      ['garajes-label', ly.garages],
      ['mapillary-signs-circle', ly.mapillary],
      ['community-reports-circle', ly.community],
      // 9 new CABA context layers
      ['delito-automotor-fill', ly.delitoAutomotor],
      ['delito-automotor-line', ly.delitoAutomotor],
      ['riesgo-hidrico-cuenca-fill', ly.riesgoHidrico],
      ['riesgo-hidrico-cuenca-line', ly.riesgoHidrico],
      ['riesgo-hidrico-monitoreo-fill', ly.riesgoHidrico],
      ['riesgo-hidrico-monitoreo-line', ly.riesgoHidrico],
      ['riesgo-hidrico-critico-fill', ly.riesgoHidrico],
      ['riesgo-hidrico-critico-line', ly.riesgoHidrico],
      ['cortes-obras-line', ly.cortesTransito],
      ['cortes-live-line', ly.cortesTransito],
      ['cortes-live-circle', ly.cortesTransito],
      ['contenedores-circle', ly.contenedores],
      ['playas-concesionadas-circle', ly.playasPublicas],
      ['playas-concesionadas-label', ly.playasPublicas],
      ['camaras-control-circle', ly.camarasControl],
      ['cargadores-ev-circle', ly.cargadoresEv],
      ['cargadores-ev-label', ly.cargadoresEv],
      ['arbolado-riesgo-fill', ly.arboladoRiesgo],
      ['arbolado-riesgo-line', ly.arboladoRiesgo],
      ['estadios-acarreo-fill', ly.estadiosAcarreo],
      ['estadios-acarreo-line', ly.estadiosAcarreo],
      ['estadios-acarreo-circle', ly.estadiosAcarreo],
      ['estadios-acarreo-label', ly.estadiosAcarreo],
      ['ochavas-circle', ly.ochavas],
      ['driveways-circle', ly.driveways],
      ['reservas-5m-circle', ly.reservas5m],
      ['reservas-5m-label', ly.reservas5m],
    ];
    let anyHidden = false;
    for (const [lid, on] of visMap) {
      if (!forceAll && prevLayerVisRef.current[lid] === on) continue;
      if (map.getLayer(lid)) {
        map.setLayoutProperty(lid, 'visibility', on ? 'visible' : 'none');
        prevLayerVisRef.current[lid] = on;
        if (!on) anyHidden = true;
      }
    }
    if (anyHidden && hoverCountRef.current > 0) {
      hoverCountRef.current = 0;
      if (!propsRef.current.reportPickMode) {
        map.getCanvas().style.cursor = '';
      }
    }
  }

  function syncLiveCortesSource(map: maplibregl.Map) {
    if (!styleReadyRef.current) return;
    const src = map.getSource('cortes-live') as maplibregl.GeoJSONSource | undefined;
    if (!src) return;
    const feats = propsRef.current.liveCortesFeatures || [];
    src.setData({ type: 'FeatureCollection', features: feats });
  }

  function syncReportsSource(map: maplibregl.Map) {
    if (!styleReadyRef.current) return;
    const repSrc = map.getSource('community-reports') as maplibregl.GeoJSONSource | undefined;
    if (!repSrc) return;
    const { reports: repList, nearbyCenter: nc, nearbyRadiusMeters: nr } = propsRef.current;
    const visibleReports =
      nc && nr && nr > 0
        ? repList.filter((r) => haversineMeters(nc.lat, nc.lng, r.lat, r.lng) <= nr)
        : repList;
    repSrc.setData({
      type: 'FeatureCollection',
      features: visibleReports.map((r) => ({
        type: 'Feature',
        geometry: { type: 'Point', coordinates: [r.lng, r.lat] },
        properties: {
          id: r.id,
          category: r.category,
          street: r.street,
          altura: r.altura,
        },
      })),
    });
  }

  function syncParkedCarSource(map: maplibregl.Map) {
    if (!styleReadyRef.current) return;
    const carSrc = map.getSource('parked-car') as maplibregl.GeoJSONSource | undefined;
    if (!carSrc) return;
    const sess = propsRef.current.activeSession;
    carSrc.setData({
      type: 'FeatureCollection',
      features: sess
        ? [
            {
              type: 'Feature',
              geometry: { type: 'Point', coordinates: [sess.lng, sess.lat] },
              properties: { label: 'Mi auto' },
            },
          ]
        : [],
    });
  }

  function syncActiveRouteSource(map: maplibregl.Map) {
    if (!styleReadyRef.current) return;
    const routeSrc = map.getSource('active-route') as maplibregl.GeoJSONSource | undefined;
    if (!routeSrc) return;
    const route = propsRef.current.activeRoute;
    routeSrc.setData({
      type: 'FeatureCollection',
      features:
        route && route.points.length >= 2
          ? [
              {
                type: 'Feature',
                geometry: {
                  type: 'LineString',
                  coordinates: route.points,
                },
                properties: {
                  mode: route.mode,
                  isToParkedCar: Boolean(route.isToParkedCar),
                  isStraightLineFallback: Boolean(route.isStraightLineFallback),
                },
              },
            ]
          : [],
    });
  }

  function syncSelectionHighlight(map: maplibregl.Map) {
    if (!styleReadyRef.current) return;
    const {
      selectedFeature: feat,
      highlightSelectedElement: enabled,
      layers: curLayers,
    } = propsRef.current;
    const active = enabled && isSelectedFeatureVisibleInLayers(feat, curLayers) ? feat : null;
    const never = (field = 'nombre'): maplibregl.FilterSpecification => [
      '==',
      ['to-string', ['get', field]],
      '__none__',
    ];
    const setFilterSafe = (lid: string, filter: maplibregl.FilterSpecification) => {
      if (map.getLayer(lid)) map.setFilter(lid, filter);
    };

    const verFilter: maplibregl.FilterSpecification =
      active?.type === 'vereda'
        ? active.props.id
          ? ['==', ['to-string', ['get', 'id']], String(active.props.id)]
          : active.props.calle && active.props.alt
            ? ([
                'all',
                ['==', ['to-string', ['get', 'calle']], String(active.props.calle)],
                ['==', ['to-string', ['get', 'alt']], String(active.props.alt)],
                ...(active.props.lado
                  ? [['==', ['to-string', ['get', 'lado']], String(active.props.lado)]]
                  : []),
                ...(active.props.barrio
                  ? [['==', ['to-string', ['get', 'barrio']], String(active.props.barrio)]]
                  : []),
              ] as unknown as maplibregl.FilterSpecification)
            : never('calle')
        : never('calle');
    setFilterSafe('vereda-selected-glow', verFilter);

    setFilterSafe(
      'selected-via-outline',
      active?.type === 'via_restringida'
        ? ([
            'all',
            ['==', ['get', 'kind'], String(active.props.kind || '')],
            ['==', ['to-string', ['get', 'nombre']], String(active.props.nombre || '')],
          ] as unknown as maplibregl.FilterSpecification)
        : never('nombre'),
    );

    setFilterSafe(
      'selected-zona-outline',
      active?.type === 'zona_restringida'
        ? ['==', ['to-string', ['get', 'nombre']], String(active.props.nombre || '')]
        : never('nombre'),
    );

    const ptSrc = map.getSource('selected-point') as maplibregl.GeoJSONSource | undefined;
    if (ptSrc) {
      const features: GeoJSON.Feature[] = [];
      if (active) {
        const g = active.geometry as GeoJSON.Geometry | null | undefined;
        const isLine = g?.type === 'LineString' || g?.type === 'MultiLineString';
        const isPoint = g?.type === 'Point';
        const ptFallback = (kind: string): GeoJSON.Feature => ({
          type: 'Feature',
          geometry: { type: 'Point', coordinates: active.lngLat },
          properties: { kind },
        });
        if (active.type === 'vereda') {
          if (!active.props.id && !active.props.alt) {
            features.push(
              isLine && g ? { type: 'Feature', geometry: g, properties: { kind: 'vereda' } } : ptFallback('point_sm'),
            );
          }
        } else if (active.type === 'bus') {
          features.push(
            isLine && g ? { type: 'Feature', geometry: g, properties: { kind: 'bus' } } : ptFallback('point_lg'),
          );
        } else if (active.type === 'entorno') {
          if (active.props.kind === 'paso_nivel') {
            features.push(
              isLine && g ? { type: 'Feature', geometry: g, properties: { kind: 'paso' } } : ptFallback('point_lg'),
            );
          } else {
            features.push(
              isPoint && g ? { type: 'Feature', geometry: g, properties: { kind: 'point_lg' } } : ptFallback('point_lg'),
            );
          }
        } else if (active.type === 'extra_urbano') {
          if (active.props.kind === 'feria') {
            features.push(
              isLine && g ? { type: 'Feature', geometry: g, properties: { kind: 'feria' } } : ptFallback('point_lg'),
            );
          } else {
            features.push(
              isPoint && g ? { type: 'Feature', geometry: g, properties: { kind: 'point_lg' } } : ptFallback('point_lg'),
            );
          }
        } else if (active.type === 'garage' || active.type === 'report') {
          features.push(
            isPoint && g ? { type: 'Feature', geometry: g, properties: { kind: 'point_lg' } } : ptFallback('point_lg'),
          );
        } else if (active.type === 'cajon' || active.type === 'mapillary') {
          features.push(
            isPoint && g ? { type: 'Feature', geometry: g, properties: { kind: 'point_sm' } } : ptFallback('point_sm'),
          );
        } else if (
          active.type === 'playa_publica' ||
          active.type === 'cargador_ev' ||
          active.type === 'camara_control' ||
          (active.type === 'estadio_acarreo' && active.props.kind !== 'estadio_zona')
        ) {
          features.push(
            isPoint && g ? { type: 'Feature', geometry: g, properties: { kind: 'point_lg' } } : ptFallback('point_lg'),
          );
        } else if (
          active.type === 'contenedor' ||
          active.type === 'ochava' ||
          active.type === 'driveway' ||
          active.type === 'reserva_5m'
        ) {
          features.push(
            isPoint && g ? { type: 'Feature', geometry: g, properties: { kind: 'point_sm' } } : ptFallback('point_sm'),
          );
        } else if (active.type === 'corte_obra') {
          features.push(
            isLine && g ? { type: 'Feature', geometry: g, properties: { kind: 'extra_line' } } : ptFallback('point_lg'),
          );
        } else if (
          active.type === 'delito_automotor' ||
          active.type === 'riesgo_hidrico' ||
          active.type === 'arbolado_riesgo' ||
          (active.type === 'estadio_acarreo' && active.props.kind === 'estadio_zona')
        ) {
          const isPoly = g?.type === 'Polygon' || g?.type === 'MultiPolygon';
          features.push(
            isPoly && g ? { type: 'Feature', geometry: g, properties: { kind: 'extra_poly' } } : ptFallback('point_lg'),
          );
        }
      }
      ptSrc.setData({ type: 'FeatureCollection', features });
    }
  }

  function addParkingLayers(map: maplibregl.Map) {
    const pmtilesUrl = `pmtiles://${window.location.origin}/data/caba_estacionamiento.pmtiles`;

    if (!map.getSource('caba_parking')) {
      map.addSource('caba_parking', {
        type: 'vector',
        url: pmtilesUrl,
      });
    }

    // 0. Thematic background polygon layers (opt-in, rendered underneath street veredas)
    // 0a. Mapa del Delito Automotor (GCBA 2024-2025 hex grid, dynamic day/night level)
    map.addLayer({
      id: 'delito-automotor-fill',
      type: 'fill',
      source: 'caba_parking',
      'source-layer': 'delito_automotor',
      minzoom: 10,
      paint: {
        'fill-color': [
          'match',
          ['get', 'niv_d'],
          4, 'rgba(185, 28, 28, 0.56)',
          3, 'rgba(234, 88, 12, 0.44)',
          2, 'rgba(245, 158, 11, 0.30)',
          1, 'rgba(253, 224, 71, 0.18)',
          'rgba(253, 224, 71, 0.08)',
        ],
        'fill-opacity': 0.85,
      },
    });
    map.addLayer({
      id: 'delito-automotor-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'delito_automotor',
      minzoom: 12,
      paint: {
        'line-color': 'rgba(220, 38, 38, 0.38)',
        'line-width': 0.9,
      },
    });

    // 0b. Zonas de Riesgo Hídrico y Anegamiento apiladas por prioridad:
    //     cuenca general abajo -> sector a monitorear -> sector crítico ARRIBA (siempre seleccionable)
    map.addLayer({
      id: 'riesgo-hidrico-cuenca-fill',
      type: 'fill',
      source: 'caba_parking',
      'source-layer': 'riesgo_hidrico',
      minzoom: 10,
      filter: ['==', ['get', 'kind'], 'cuenca_hidrica'],
      paint: {
        'fill-color': propsRef.current.darkMode
          ? 'rgba(14, 165, 233, 0.22)'
          : 'rgba(14, 165, 233, 0.18)',
      },
    });
    map.addLayer({
      id: 'riesgo-hidrico-cuenca-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'riesgo_hidrico',
      minzoom: 10,
      filter: ['==', ['get', 'kind'], 'cuenca_hidrica'],
      paint: {
        'line-color': '#0284c7',
        'line-width': ['interpolate', ['linear'], ['zoom'], 10, 1.1, 15, 2.0],
        'line-dasharray': [3, 2],
        'line-opacity': 0.82,
      },
    });
    map.addLayer({
      id: 'riesgo-hidrico-monitoreo-fill',
      type: 'fill',
      source: 'caba_parking',
      'source-layer': 'riesgo_hidrico',
      minzoom: 10,
      filter: ['==', ['get', 'kind'], 'sector_monitoreo'],
      paint: {
        'fill-color': propsRef.current.darkMode
          ? 'rgba(56, 189, 248, 0.36)'
          : 'rgba(56, 189, 248, 0.30)',
      },
    });
    map.addLayer({
      id: 'riesgo-hidrico-monitoreo-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'riesgo_hidrico',
      minzoom: 10,
      filter: ['==', ['get', 'kind'], 'sector_monitoreo'],
      paint: {
        'line-color': '#38bdf8',
        'line-width': ['interpolate', ['linear'], ['zoom'], 10, 1.3, 15, 2.2],
        'line-dasharray': [2.5, 1.5],
        'line-opacity': 0.9,
      },
    });
    map.addLayer({
      id: 'riesgo-hidrico-critico-fill',
      type: 'fill',
      source: 'caba_parking',
      'source-layer': 'riesgo_hidrico',
      minzoom: 10,
      filter: ['==', ['get', 'kind'], 'sector_critico'],
      paint: {
        'fill-color': propsRef.current.darkMode
          ? 'rgba(37, 99, 235, 0.56)'
          : 'rgba(2, 132, 199, 0.48)',
      },
    });
    map.addLayer({
      id: 'riesgo-hidrico-critico-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'riesgo_hidrico',
      minzoom: 10,
      filter: ['==', ['get', 'kind'], 'sector_critico'],
      paint: {
        'line-color': propsRef.current.darkMode ? '#60a5fa' : '#0369a1',
        'line-width': ['interpolate', ['linear'], ['zoom'], 10, 1.5, 15, 2.6],
        'line-opacity': 0.95,
      },
    });

    // 0c. Arbolado público lineal de gran porte (5 rangos calibrados por quintiles, paleta adaptada claro/oscuro)
    const isDark = propsRef.current.darkMode;
    map.addLayer({
      id: 'arbolado-riesgo-fill',
      type: 'fill',
      source: 'caba_parking',
      'source-layer': 'arbolado_riesgo',
      minzoom: 12,
      paint: {
        'fill-color': isDark
          ? [
              'match',
              ['get', 'niv'],
              5, 'rgba(217, 249, 157, 0.76)',
              4, 'rgba(163, 230, 53, 0.60)',
              3, 'rgba(74, 222, 128, 0.46)',
              2, 'rgba(22, 163, 74, 0.34)',
              'rgba(20, 83, 45, 0.24)',
            ]
          : [
              'match',
              ['get', 'niv'],
              5, 'rgba(20, 83, 45, 0.70)',
              4, 'rgba(21, 128, 61, 0.56)',
              3, 'rgba(34, 197, 94, 0.44)',
              2, 'rgba(134, 239, 172, 0.38)',
              'rgba(187, 247, 208, 0.30)',
            ],
      },
    });
    map.addLayer({
      id: 'arbolado-riesgo-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'arbolado_riesgo',
      minzoom: 13.5,
      paint: {
        'line-color': isDark ? 'rgba(134, 239, 172, 0.32)' : 'rgba(21, 128, 61, 0.38)',
        'line-width': 0.85,
      },
    });

    // 0d. Estadios y polos de eventos masivos — radio operativo 320m
    map.addLayer({
      id: 'estadios-acarreo-fill',
      type: 'fill',
      source: 'caba_parking',
      'source-layer': 'estadios_acarreo',
      minzoom: 10,
      filter: ['==', ['get', 'kind'], 'estadio_zona'],
      paint: {
        'fill-color': 'rgba(124, 58, 237, 0.16)',
      },
    });
    map.addLayer({
      id: 'estadios-acarreo-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'estadios_acarreo',
      minzoom: 10,
      filter: ['==', ['get', 'kind'], 'estadio_zona'],
      paint: {
        'line-color': '#7c3aed',
        'line-width': 1.8,
        'line-dasharray': [4, 2.5],
        'line-opacity': 0.8,
      },
    });

    // 1. Metered zones polygon (overview z10..z14.5 with smooth fade-out into veredas)
    map.addLayer({
      id: 'zonas-tarifadas-fill',
      type: 'fill',
      source: 'caba_parking',
      'source-layer': 'zonas_tarifadas',
      maxzoom: 14.5,
      paint: {
        'fill-color': 'rgba(139, 92, 246, 0.22)',
        'fill-opacity': ['interpolate', ['linear'], ['zoom'], 12.8, 1, 14.4, 0],
      },
    });
    map.addLayer({
      id: 'zonas-tarifadas-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'zonas_tarifadas',
      maxzoom: 15,
      paint: {
        'line-color': '#7c3aed',
        'line-width': 2,
        'line-dasharray': [3, 2],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13.5, 0.9, 14.9, 0.15],
      },
    });

    // 1b. Ley 5.786 Área Ambiental Buenos Aires Centro (Microcentro / Tribunales)
    map.addLayer({
      id: 'zonas-restringidas-fill',
      type: 'fill',
      source: 'caba_parking',
      'source-layer': 'zonas_restringidas',
      minzoom: 10.5,
      paint: {
        'fill-color': 'rgba(225, 29, 72, 0.14)',
        'fill-opacity': ['interpolate', ['linear'], ['zoom'], 10.5, 0.9, 15.5, 0.65],
      },
    });
    map.addLayer({
      id: 'zonas-restringidas-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'zonas_restringidas',
      minzoom: 10.5,
      paint: {
        'line-color': '#e11d48',
        'line-width': ['interpolate', ['linear'], ['zoom'], 11, 1.8, 15, 3],
        'line-dasharray': [4, 2.5],
        'line-opacity': 0.88,
      },
    });

    // 2. Metrobus, Ciclovías & Vías Restringidas (Convivencia, Carriles Exclusivos, Puentes/Túneles)
    map.addLayer({
      id: 'metrobus-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'metrobus',
      paint: {
        'line-color': '#f43f5e',
        'line-opacity': 0.45,
        'line-width': ['interpolate', ['linear'], ['zoom'], 11, 2.5, 16, 10],
      },
    });
    map.addLayer({
      id: 'ciclovias-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'ciclovias',
      paint: {
        'line-color': '#06b6d4',
        'line-opacity': 0.55,
        'line-width': ['interpolate', ['linear'], ['zoom'], 11, 1.4, 16, 5],
        'line-dasharray': [2, 1.5],
      },
    });
    map.addLayer({
      id: 'vias-restringidas-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'vias_restringidas',
      minzoom: 13,
      paint: {
        'line-color': '#a855f7',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 2, 16, 5.5],
        'line-dasharray': [3, 1.8],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13, 0.35, 13.7, 0.85],
      },
    });

    // 3. Veredas (Mapillary alert glow + solid veredas + dashed temporary/crossing veredas)
    map.addLayer({
      id: 'veredas-alert-casing',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'veredas',
      minzoom: 13,
      filter: ['==', ['get', 'mcnf'], 2],
      paint: {
        'line-color': '#f97316',
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13, 0.35, 14, 0.6],
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 3.5, 14, 5, 17, 9],
        'line-dasharray': [2, 2],
      },
    });

    map.addLayer({
      id: 'veredas-solid',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'veredas',
      minzoom: 13,
      layout: { 'line-cap': 'round' },
      paint: {
        'line-color': '#10b981',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 1.5, 15, 3.2, 17, 5.2],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13, 0.4, 13.7, 0.92],
      },
    });

    map.addLayer({
      id: 'veredas-dashed',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'veredas',
      minzoom: 13,
      layout: { 'line-cap': 'butt' },
      paint: {
        'line-color': '#84cc16',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 1.6, 15, 3.4, 17, 5.4],
        'line-dasharray': [2.5, 1.8],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13, 0.45, 13.7, 0.95],
      },
    });

    // 4. Bus stop 20m curb prohibition bays (corroborated post-2019: gold halo; GCBA-2019-only: slate halo)
    map.addLayer({
      id: 'paradas-zonas-halo',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'paradas_colectivo_zonas',
      minzoom: 14,
      layout: { 'line-cap': 'butt' },
      paint: {
        'line-color': [
          'case',
          ['==', ['coalesce', ['get', 'verif'], 'gcba_2019'], 'gcba_2019'],
          '#cbd5e1',
          '#fde047',
        ],
        'line-width': ['interpolate', ['linear'], ['zoom'], 14, 5.5, 17, 10],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 14, 0.3, 14.5, 1],
      },
    });
    map.addLayer({
      id: 'paradas-zonas-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'paradas_colectivo_zonas',
      minzoom: 14,
      layout: { 'line-cap': 'butt' },
      paint: {
        'line-color': '#be123c',
        'line-width': ['interpolate', ['linear'], ['zoom'], 14, 3.2, 17, 6.2],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 14, 0.3, 14.5, 1],
      },
    });

    // 4b. Pasos ferroviarios a nivel ±50m curb prohibition zones (Art. 7.1.9 b)
    map.addLayer({
      id: 'pasos-nivel-zonas-halo',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'pasos_nivel_zonas',
      minzoom: 13.5,
      layout: { 'line-cap': 'butt' },
      paint: {
        'line-color': '#facc15',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13.5, 5.5, 17, 10.5],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13.5, 0.35, 14.2, 0.95],
      },
    });
    map.addLayer({
      id: 'pasos-nivel-zonas-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'pasos_nivel_zonas',
      minzoom: 13.5,
      layout: { 'line-cap': 'butt' },
      paint: {
        'line-color': '#b91c1c',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13.5, 3, 17, 6],
        'line-dasharray': [2, 1.5],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13.5, 0.35, 14.2, 1],
      },
    });

    // 5. Cajones especiales (Carga y Descarga / Taxis / Motos)
    map.addLayer({
      id: 'cajones-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'cajones_especiales',
      minzoom: 14.2,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14.2, 3.5, 17, 6.5],
        'circle-color': '#4f46e5',
        'circle-stroke-width': 1.5,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 14.2, 0.3, 14.7, 1],
        'circle-stroke-opacity': ['interpolate', ['linear'], ['zoom'], 14.2, 0.3, 14.7, 1],
      },
    });

    // 6. Paid Garages (P badges using OpenFreeMap hosted Noto Sans Regular font)
    map.addLayer({
      id: 'garajes-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'garajes',
      minzoom: 13.5,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 13.5, 4.5, 16, 8.5],
        'circle-color': [
          'case',
          ['in', 'Subter', ['coalesce', ['get', 'tipo'], '']],
          '#0f766e',
          '#0284c7',
        ],
        'circle-stroke-width': 1.5,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 13.5, 0.3, 14.2, 1],
        'circle-stroke-opacity': ['interpolate', ['linear'], ['zoom'], 13.5, 0.3, 14.2, 1],
      },
    });
    map.addLayer({
      id: 'garajes-label',
      type: 'symbol',
      source: 'caba_parking',
      'source-layer': 'garajes',
      minzoom: 14.5,
      layout: {
        'text-field': 'P',
        'text-font': ['Noto Sans Regular'],
        'text-size': 10,
        'text-allow-overlap': true,
      },
      paint: {
        'text-color': '#ffffff',
        'text-opacity': ['interpolate', ['linear'], ['zoom'], 14.5, 0.3, 15, 1],
      },
    });

    // 6b. Entornos sensibles (Escuelas/Sube y Baja, Salud, Comisarías/Bomberos, Pasos nivel, Subte, Bancos, Embajadas)
    map.addLayer({
      id: 'entornos-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'entornos_restriccion',
      minzoom: 14.3,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14.3, 4.5, 16.5, 8.5],
        'circle-color': '#d97706',
        'circle-stroke-width': 1.6,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 14.3, 0.3, 14.8, 0.96],
        'circle-stroke-opacity': ['interpolate', ['linear'], ['zoom'], 14.3, 0.3, 14.8, 0.98],
      },
    });
    map.addLayer({
      id: 'entornos-label',
      type: 'symbol',
      source: 'caba_parking',
      'source-layer': 'entornos_restriccion',
      minzoom: 15.2,
      layout: {
        'text-field': [
          'match',
          ['get', 'kind'],
          'escuela', 'E',
          'salud', '+',
          'emergencia', '!',
          'paso_nivel', 'X',
          'subte', 'S',
          'banco', '$',
          'embajada', 'D',
          '•',
        ],
        'text-font': ['Noto Sans Regular'],
        'text-size': 9.5,
        'text-allow-overlap': true,
      },
      paint: {
        'text-color': '#ffffff',
        'text-opacity': ['interpolate', ['linear'], ['zoom'], 15.2, 0.35, 15.6, 1],
      },
    });

    // 6c. Extras urbanos (Ferias barriales FIAB como línea de cuadra + Decks gastronómicos + Ecobici)
    map.addLayer({
      id: 'ferias-line-halo',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'extras_urbanos',
      minzoom: 13.8,
      filter: ['all', ['==', ['get', 'kind'], 'feria'], ['==', ['geometry-type'], 'LineString']],
      layout: { 'line-cap': 'round' },
      paint: {
        'line-color': '#fef08a',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13.8, 5, 16.5, 10],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13.8, 0.3, 14.4, 0.85],
      },
    });
    map.addLayer({
      id: 'ferias-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'extras_urbanos',
      minzoom: 13.8,
      filter: ['all', ['==', ['get', 'kind'], 'feria'], ['==', ['geometry-type'], 'LineString']],
      layout: { 'line-cap': 'butt' },
      paint: {
        'line-color': '#e11d48',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13.8, 2.8, 16.5, 6],
        'line-dasharray': [2.2, 1.4],
        'line-opacity': ['interpolate', ['linear'], ['zoom'], 13.8, 0.4, 14.4, 0.96],
      },
    });
    map.addLayer({
      id: 'ferias-label',
      type: 'symbol',
      source: 'caba_parking',
      'source-layer': 'extras_urbanos',
      minzoom: 15,
      filter: ['all', ['==', ['get', 'kind'], 'feria'], ['==', ['geometry-type'], 'LineString']],
      layout: {
        'symbol-placement': 'line-center',
        'text-field': 'FERIA',
        'text-font': ['Noto Sans Regular'],
        'text-size': 9.5,
        'text-allow-overlap': false,
      },
      paint: {
        'text-color': '#ffffff',
        'text-halo-color': '#0f172a',
        'text-halo-width': 1.5,
        'text-opacity': ['interpolate', ['linear'], ['zoom'], 15, 0.4, 15.5, 1],
      },
    });
    map.addLayer({
      id: 'extras-urbanos-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'extras_urbanos',
      minzoom: 14.3,
      filter: ['==', ['geometry-type'], 'Point'],
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14.3, 4.5, 16.5, 8],
        'circle-color': '#b45309',
        'circle-stroke-width': 1.6,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 14.3, 0.3, 14.8, 0.96],
        'circle-stroke-opacity': ['interpolate', ['linear'], ['zoom'], 14.3, 0.3, 14.8, 0.98],
      },
    });
    map.addLayer({
      id: 'extras-urbanos-label',
      type: 'symbol',
      source: 'caba_parking',
      'source-layer': 'extras_urbanos',
      minzoom: 15.2,
      filter: ['==', ['geometry-type'], 'Point'],
      layout: {
        'text-field': [
          'match',
          ['get', 'kind'],
          'feria', 'F',
          'deck', 'G',
          'ecobici', 'B',
          '•',
        ],
        'text-font': ['Noto Sans Regular'],
        'text-size': 9.5,
        'text-allow-overlap': true,
      },
      paint: {
        'text-color': '#ffffff',
        'text-opacity': ['interpolate', ['linear'], ['zoom'], 15.2, 0.35, 15.6, 1],
      },
    });

    // 7. Mapillary v4 Signs (highlighting time-restricted plates with amber ring)
    map.addLayer({
      id: 'mapillary-signs-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'mapillary_signs',
      minzoom: 14.5,
      filter: ['==', ['get', 'recent'], 1],
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14.5, 3.8, 17, 6.5],
        'circle-color': [
          'match',
          ['get', 'cat'],
          'no_stopping', '#dc2626',
          'no_parking_time', '#ea580c',
          'ciclovia_remapped', '#06b6d4',
          'parking_info', '#3b82f6',
          '#f97316',
        ],
        'circle-stroke-width': ['case', ['==', ['get', 'tp'], 1], 2.2, 1.5],
        'circle-stroke-color': ['case', ['==', ['get', 'tp'], 1], '#fde047', '#ffffff'],
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 14.5, 0.3, 15, 1],
        'circle-stroke-opacity': ['interpolate', ['linear'], ['zoom'], 14.5, 0.3, 15, 1],
      },
    });

    // 7b. Cortes y Obras viales (OSM offline + opcional live GCBA)
    map.addLayer({
      id: 'cortes-obras-line',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'cortes_obras',
      minzoom: 12,
      layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: {
        'line-color': '#dc2626',
        'line-width': ['interpolate', ['linear'], ['zoom'], 12, 3, 16, 6.5],
        'line-dasharray': [2.2, 1.5],
        'line-opacity': 0.92,
      },
    });
    map.addSource('cortes-live', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer({
      id: 'cortes-live-line',
      type: 'line',
      source: 'cortes-live',
      filter: ['in', ['geometry-type'], ['literal', ['LineString', 'MultiLineString']]],
      paint: {
        'line-color': '#b91c1c',
        'line-width': ['interpolate', ['linear'], ['zoom'], 11, 3.5, 16, 7],
        'line-dasharray': [1.8, 1.2],
        'line-opacity': 0.95,
      },
    });
    map.addLayer({
      id: 'cortes-live-circle',
      type: 'circle',
      source: 'cortes-live',
      filter: ['==', ['geometry-type'], 'Point'],
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 11, 5, 16, 8.5],
        'circle-color': '#dc2626',
        'circle-stroke-width': 2,
        'circle-stroke-color': '#fef08a',
      },
    });

    // 7c. Contenedores de residuos en calzada (z15+ para no saturar mapa alejado)
    map.addLayer({
      id: 'contenedores-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'contenedores',
      minzoom: 15,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 15, 3.2, 17.5, 5.8],
        'circle-color': [
          'match',
          ['get', 'kind'],
          'verde', '#16a34a',
          '#475569',
        ],
        'circle-stroke-width': 1.2,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 15, 0.55, 15.6, 0.95],
      },
    });

    // 7d. Estacionamientos concesionados / playas públicas GCBA
    map.addLayer({
      id: 'playas-concesionadas-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'playas_concesionadas',
      minzoom: 11,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 11, 5.5, 16, 10],
        'circle-color': '#0f766e',
        'circle-stroke-width': 2,
        'circle-stroke-color': '#ccfbf1',
      },
    });
    map.addLayer({
      id: 'playas-concesionadas-label',
      type: 'symbol',
      source: 'caba_parking',
      'source-layer': 'playas_concesionadas',
      minzoom: 12.5,
      layout: {
        'text-field': 'P',
        'text-font': ['Noto Sans Regular'],
        'text-size': 10.5,
        'text-allow-overlap': true,
      },
      paint: {
        'text-color': '#ffffff',
      },
    });

    // 7e. Cámaras fijas de control vehicular (fotomultas GCBA)
    map.addLayer({
      id: 'camaras-control-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'camaras_control',
      minzoom: 12,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 12, 4.2, 16, 7.8],
        'circle-color': [
          'match',
          ['get', 'tipo'],
          'Analítica de video', '#c026d3',
          'Control de pesados', '#7e22ce',
          '#e11d48',
        ],
        'circle-stroke-width': 1.8,
        'circle-stroke-color': '#ffffff',
      },
    });

    // 7f. Cargadores Eléctricos (EV) — extensión unificada Baquía (OSM + red CABA)
    map.addLayer({
      id: 'cargadores-ev-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'cargadores_ev',
      minzoom: 10.5,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 10.5, 5.5, 16, 10],
        'circle-color': '#059669',
        'circle-stroke-width': 2,
        'circle-stroke-color': '#fef08a',
      },
    });
    map.addLayer({
      id: 'cargadores-ev-label',
      type: 'symbol',
      source: 'caba_parking',
      'source-layer': 'cargadores_ev',
      minzoom: 12,
      layout: {
        'text-field': 'EV',
        'text-font': ['Noto Sans Regular'],
        'text-size': 8.5,
        'text-allow-overlap': true,
      },
      paint: {
        'text-color': '#ffffff',
      },
    });

    // 7g. Estadios y Playas Oficiales de Acarreo GCBA (puntos)
    map.addLayer({
      id: 'estadios-acarreo-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'estadios_acarreo',
      minzoom: 10,
      filter: ['==', ['geometry-type'], 'Point'],
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 10, 6, 16, 10.5],
        'circle-color': [
          'match',
          ['get', 'kind'],
          'playa_acarreo', '#ea580c',
          '#7c3aed',
        ],
        'circle-stroke-width': 2.2,
        'circle-stroke-color': [
          'match',
          ['get', 'kind'],
          'playa_acarreo', '#fef08a',
          '#ffffff',
        ],
      },
    });
    map.addLayer({
      id: 'estadios-acarreo-label',
      type: 'symbol',
      source: 'caba_parking',
      'source-layer': 'estadios_acarreo',
      minzoom: 11.5,
      filter: ['==', ['geometry-type'], 'Point'],
      layout: {
        'text-field': [
          'match',
          ['get', 'kind'],
          'playa_acarreo', 'G',
          '★',
        ],
        'text-font': ['Noto Sans Regular'],
        'text-size': 10,
        'text-allow-overlap': true,
      },
      paint: {
        'text-color': '#ffffff',
      },
    });

    // 7h. Ochavas / Esquinas 5 m (Ley 2.148 · z15+)
    map.addLayer({
      id: 'ochavas-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'ochavas',
      minzoom: 15,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 15, 4.5, 17, 9, 18.5, 15],
        'circle-color': 'rgba(245, 158, 11, 0.28)',
        'circle-stroke-width': 1.8,
        'circle-stroke-color': '#f59e0b',
      },
    });

    // 7i. Posibles entradas de garaje / rebajes de cordón (orientativo · z16+)
    map.addLayer({
      id: 'driveways-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'driveways',
      minzoom: 16,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 16, 3.8, 18, 6.2],
        'circle-color': '#64748b',
        'circle-stroke-width': 1.6,
        'circle-stroke-color': '#fde68a',
      },
    });

    // 7j. Reservas ~5 m / Discapacidad (orientativo, sin datos personales · z15+)
    map.addLayer({
      id: 'reservas-5m-circle',
      type: 'circle',
      source: 'caba_parking',
      'source-layer': 'reservas_5m',
      minzoom: 14.5,
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14.5, 5.5, 17, 8.5],
        'circle-color': '#0284c7',
        'circle-stroke-width': 2,
        'circle-stroke-color': '#ffffff',
      },
    });
    map.addLayer({
      id: 'reservas-5m-label',
      type: 'symbol',
      source: 'caba_parking',
      'source-layer': 'reservas_5m',
      minzoom: 15,
      layout: {
        'text-field': [
          'match',
          ['get', 'kind'],
          'disabled_5m', '♿',
          '5m',
        ],
        'text-font': ['Noto Sans Regular'],
        'text-size': 10,
        'text-allow-overlap': true,
      },
      paint: {
        'text-color': '#ffffff',
      },
    });

    // 8. Community Sign Reports (on-demand GeoJSON)
    map.addSource('community-reports', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer({
      id: 'community-reports-circle',
      type: 'circle',
      source: 'community-reports',
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 11, 5, 15, 8.5],
        'circle-color': '#e11d48',
        'circle-stroke-width': 2.2,
        'circle-stroke-color': '#fef08a',
      },
    });

    // 8b. Active In-App Route (driving solid blue, walking dashed emerald, walking-to-car dashed magenta)
    map.addSource('active-route', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer({
      id: 'active-route-casing',
      type: 'line',
      source: 'active-route',
      layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: {
        'line-color': propsRef.current.darkMode ? '#0f172a' : '#ffffff',
        'line-width': ['interpolate', ['linear'], ['zoom'], 12, 7.5, 15, 9.5, 18, 12],
        'line-opacity': 0.92,
      },
    });
    map.addLayer({
      id: 'active-route-solid',
      type: 'line',
      source: 'active-route',
      filter: ['==', ['get', 'mode'], 'driving'],
      layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: {
        'line-color': propsRef.current.darkMode ? '#38bdf8' : '#2563eb',
        'line-width': ['interpolate', ['linear'], ['zoom'], 12, 4.2, 15, 5.6, 18, 7.2],
        'line-opacity': 0.95,
      },
    });
    map.addLayer({
      id: 'active-route-dashed',
      type: 'line',
      source: 'active-route',
      filter: ['==', ['get', 'mode'], 'walking'],
      layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: {
        'line-color': [
          'case',
          ['==', ['get', 'isToParkedCar'], true],
          '#ff0080',
          propsRef.current.darkMode ? '#34d399' : '#059669',
        ],
        'line-width': ['interpolate', ['linear'], ['zoom'], 12, 4, 15, 5.2, 18, 6.8],
        'line-dasharray': [1.8, 1.4],
        'line-opacity': 0.95,
      },
    });

    // 9. Active Parked Car marker (high-contrast electric magenta beacon, unused on map layers)
    map.addSource('parked-car', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer({
      id: 'parked-car-halo',
      type: 'circle',
      source: 'parked-car',
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 12, 16, 15, 24, 18, 32],
        'circle-color': 'rgba(255, 0, 128, 0.24)',
        'circle-stroke-width': 2.5,
        'circle-stroke-color': '#ff0080',
        'circle-stroke-opacity': 0.85,
      },
    });
    map.addLayer({
      id: 'parked-car-dot',
      type: 'circle',
      source: 'parked-car',
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 12, 9, 15, 12, 18, 15],
        'circle-color': '#ff0080',
        'circle-stroke-width': 3.5,
        'circle-stroke-color': '#ffffff',
      },
    });
    map.addLayer({
      id: 'parked-car-core',
      type: 'circle',
      source: 'parked-car',
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 12, 3.2, 15, 4.2, 18, 5.2],
        'circle-color': '#ffffff',
        'circle-stroke-width': 1.5,
        'circle-stroke-color': '#111827',
      },
    });

    // 10. Nearby Distance Filter visual ring + reference anchor dot
    map.addSource('nearby-radius-src', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer({
      id: 'nearby-radius-line',
      type: 'line',
      source: 'nearby-radius-src',
      paint: {
        'line-color': '#0ea5e9',
        'line-width': 2.2,
        'line-dasharray': [5, 4],
        'line-opacity': 0.8,
      },
    });
    map.addSource('nearby-center-src', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer({
      id: 'nearby-center-dot',
      type: 'circle',
      source: 'nearby-center-src',
      paint: {
        'circle-radius': 5,
        'circle-color': '#0ea5e9',
        'circle-stroke-width': 2,
        'circle-stroke-color': '#ffffff',
      },
    });

    // 10a. Resident MiBA 300 m free metered parking reference ring
    map.addSource('resident-miba-src', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer({
      id: 'resident-miba-fill',
      type: 'fill',
      source: 'resident-miba-src',
      paint: {
        'fill-color': '#10b981',
        'fill-opacity': 0.11,
      },
    });
    map.addLayer({
      id: 'resident-miba-line',
      type: 'line',
      source: 'resident-miba-src',
      paint: {
        'line-color': '#059669',
        'line-width': 2.4,
        'line-dasharray': [5, 3],
        'line-opacity': 0.9,
      },
    });

    // 10b. High-contrast selection casings (placed beneath each linear layer so
    //      the dark/white border wraps both sides & rounded ends without hiding inner color).
    //      Points, bus stops, ferias, pasos a nivel, and unnumbered veredas use exact
    //      tapped GeoJSON geometry so a single tap never highlights multiple features.
    const selBorder = propsRef.current.darkMode ? '#ffffff' : '#0f172a';
    map.addSource('selected-point', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer(
      {
        id: 'vereda-selected-glow',
        type: 'line',
        source: 'caba_parking',
        'source-layer': 'veredas',
        minzoom: 13,
        filter: ['==', ['to-string', ['get', 'calle']], '__none__'],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': selBorder,
          'line-opacity': 0.98,
          'line-width': ['interpolate', ['linear'], ['zoom'], 13, 8.0, 15, 11.0, 17, 14.0],
        },
      },
      'veredas-alert-casing',
    );
    map.addLayer(
      {
        id: 'vereda-selected-geo-glow',
        type: 'line',
        source: 'selected-point',
        minzoom: 13,
        filter: ['==', ['get', 'kind'], 'vereda'],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': selBorder,
          'line-opacity': 0.98,
          'line-width': ['interpolate', ['linear'], ['zoom'], 13, 8.0, 15, 11.0, 17, 14.0],
        },
      },
      'veredas-alert-casing',
    );
    map.addLayer(
      {
        id: 'selected-bus-outline',
        type: 'line',
        source: 'selected-point',
        minzoom: 14,
        filter: ['==', ['get', 'kind'], 'bus'],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': selBorder,
          'line-opacity': 0.98,
          'line-width': ['interpolate', ['linear'], ['zoom'], 14, 12.0, 17, 17.0],
        },
      },
      'paradas-zonas-halo',
    );
    map.addLayer(
      {
        id: 'selected-paso-outline',
        type: 'line',
        source: 'selected-point',
        minzoom: 13.5,
        filter: ['==', ['get', 'kind'], 'paso'],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': selBorder,
          'line-opacity': 0.98,
          'line-width': ['interpolate', ['linear'], ['zoom'], 13.5, 12.0, 17, 17.5],
        },
      },
      'pasos-nivel-zonas-halo',
    );
    map.addLayer(
      {
        id: 'selected-feria-outline',
        type: 'line',
        source: 'selected-point',
        minzoom: 13.8,
        filter: ['==', ['get', 'kind'], 'feria'],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': selBorder,
          'line-opacity': 0.98,
          'line-width': ['interpolate', ['linear'], ['zoom'], 13.8, 12.0, 16.5, 17.0],
        },
      },
      'ferias-line-halo',
    );
    map.addLayer(
      {
        id: 'selected-via-outline',
        type: 'line',
        source: 'caba_parking',
        'source-layer': 'vias_restringidas',
        minzoom: 13,
        filter: ['==', ['to-string', ['get', 'nombre']], '__none__'],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': selBorder,
          'line-opacity': 0.98,
          'line-width': ['interpolate', ['linear'], ['zoom'], 13, 8.5, 16, 12.5],
        },
      },
      'vias-restringidas-line',
    );
    map.addLayer({
      id: 'selected-zona-outline',
      type: 'line',
      source: 'caba_parking',
      'source-layer': 'zonas_restringidas',
      minzoom: 10.5,
      filter: ['==', ['to-string', ['get', 'nombre']], '__none__'],
      layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: {
        'line-color': selBorder,
        'line-opacity': 0.96,
        'line-width': 4.2,
      },
    });
    map.addLayer({
      id: 'selected-extra-poly-outline',
      type: 'line',
      source: 'selected-point',
      filter: ['==', ['get', 'kind'], 'extra_poly'],
      layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: {
        'line-color': selBorder,
        'line-opacity': 0.96,
        'line-width': 3.6,
      },
    });
    map.addLayer(
      {
        id: 'selected-extra-line-outline',
        type: 'line',
        source: 'selected-point',
        filter: ['==', ['get', 'kind'], 'extra_line'],
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': selBorder,
          'line-opacity': 0.96,
          'line-width': ['interpolate', ['linear'], ['zoom'], 12, 9.0, 16, 13.5],
        },
      },
      'cortes-obras-line',
    );
    map.addLayer({
      id: 'selected-point-ring-lg',
      type: 'circle',
      source: 'selected-point',
      filter: ['==', ['get', 'kind'], 'point_lg'],
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14, 8.8, 17, 13.4],
        'circle-color': 'rgba(0, 0, 0, 0)',
        'circle-stroke-width': 3.2,
        'circle-stroke-color': selBorder,
        'circle-stroke-opacity': 0.96,
      },
    });
    map.addLayer({
      id: 'selected-point-ring-sm',
      type: 'circle',
      source: 'selected-point',
      filter: ['==', ['get', 'kind'], 'point_sm'],
      paint: {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 14, 7.6, 17, 11.6],
        'circle-color': 'rgba(0, 0, 0, 0)',
        'circle-stroke-width': 3.0,
        'circle-stroke-color': selBorder,
        'circle-stroke-opacity': 0.96,
      },
    });

    styleReadyRef.current = true;
    hoverCountRef.current = 0;
    prevLayerVisRef.current = {};
    syncRegimeStyle(map);
    syncLayerVisibility(map, true);
    syncLiveCortesSource(map);
    syncReportsSource(map);
    syncParkedCarSource(map);
    syncActiveRouteSource(map);
    syncSelectionHighlight(map);
  }

  // Initialize MapLibre once (North-up 2D street map: clean two-finger pinch-zoom without accidental spin/3D tilt)
  useEffect(() => {
    if (!containerRef.current) return;
    const archiveHttpUrl = `${window.location.origin}/data/caba_estacionamiento.pmtiles`;
    ensurePmtilesProtocol(archiveHttpUrl);

    const initialStyle =
      typeof navigator !== 'undefined' && navigator.onLine === false
        ? buildOfflineFallbackStyle(darkMode)
        : darkMode
          ? STYLE_DARK
          : STYLE_LIGHT;

    fallbackAppliedRef.current = false;
    const map = new maplibregl.Map({
      container: containerRef.current,
      style: initialStyle,
      center: [initialView.lng, initialView.lat],
      zoom: initialView.zoom,
      minZoom: 10.5,
      maxZoom: 19,
      pixelRatio: typeof window !== 'undefined' ? Math.min(window.devicePixelRatio || 1, 2) : 1,
      maxTileCacheZoomLevels: 3,
      touchPitch: false,
      pitchWithRotate: false,
      dragRotate: false,
      maxBounds: [
        [-58.72, -34.84],
        [-58.18, -34.40],
      ],
    });
    map.touchZoomRotate.disableRotation();
    mapRef.current = map;

    map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'top-right');
    const geoCtrl = new maplibregl.GeolocateControl({
      positionOptions: { enableHighAccuracy: true, maximumAge: 5000, timeout: 10000 },
      trackUserLocation: true,
    });
    geoCtrl.on('geolocate', (ev: unknown) => {
      const pos = ev as { coords?: { longitude: number; latitude: number }; timestamp?: number };
      if (pos.coords && propsRef.current.onGpsUpdate) {
        propsRef.current.onGpsUpdate(
          pos.coords.longitude,
          pos.coords.latitude,
          pos.timestamp || Date.now(),
        );
      }
    });
    map.addControl(geoCtrl, 'top-right');

    map.on('style.load', () => {
      styleReadyRef.current = false;
      addParkingLayers(map);
    });

    // Save viewport cleanly after panning/zooming (debounced)
    let moveTimer: number | null = null;
    map.on('moveend', () => {
      if (moveTimer !== null) window.clearTimeout(moveTimer);
      moveTimer = window.setTimeout(() => {
        const c = map.getCenter();
        propsRef.current.onMoveEnd?.({ lng: c.lng, lat: c.lat, zoom: map.getZoom() });
      }, 450);
    });

    // Native layer-scoped hover cursor ONLY on fine-pointer (mouse) devices — avoids per-pixel queryRenderedFeatures
    const hasFinePointer =
      typeof window !== 'undefined' && window.matchMedia('(pointer: fine)').matches;
    if (hasFinePointer) {
      for (const lid of INTERACTIVE_LAYERS) {
        if (lid === 'zonas-restringidas-fill') continue;
        map.on('mouseenter', lid, () => {
          hoverCountRef.current += 1;
          if (!propsRef.current.reportPickMode) {
            map.getCanvas().style.cursor = 'pointer';
          }
        });
        map.on('mouseleave', lid, () => {
          hoverCountRef.current = Math.max(0, hoverCountRef.current - 1);
          if (!propsRef.current.reportPickMode && hoverCountRef.current === 0) {
            map.getCanvas().style.cursor = '';
          }
        });
      }
      map.on('mouseout', () => {
        hoverCountRef.current = 0;
        if (!propsRef.current.reportPickMode) {
          map.getCanvas().style.cursor = '';
        }
      });
    }

    map.on('click', (e) => {
      const { reportPickMode: picking, onPickReportLocation: pickCb, onSelectFeature: selCb, reports: repList } =
        propsRef.current;

      const availableLayers = INTERACTIVE_LAYERS.filter((l) => map.getLayer(l));
      const pointLineLayers = availableLayers.filter((l) => !POLYGON_INTERACTIVE_LAYERS.has(l));
      const polygonLayers = availableLayers.filter((l) => POLYGON_INTERACTIVE_LAYERS.has(l));
      const box: [maplibregl.PointLike, maplibregl.PointLike] = [
        [e.point.x - 8, e.point.y - 8],
        [e.point.x + 8, e.point.y + 8],
      ];
      const ptLineHits = pointLineLayers.length
        ? map.queryRenderedFeatures(box, { layers: pointLineLayers })
        : [];
      const polyHits = polygonLayers.length
        ? map.queryRenderedFeatures(e.point, { layers: polygonLayers })
        : [];
      const hits = [...ptLineHits, ...polyHits].sort(
        (a, b) => INTERACTIVE_LAYERS.indexOf(a.layer.id) - INTERACTIVE_LAYERS.indexOf(b.layer.id),
      );

      if (picking) {
        const verHit = hits.find((h) => h.layer.id === 'veredas-solid' || h.layer.id === 'veredas-dashed');
        const vp = (verHit?.properties || {}) as Partial<VeredaProps>;
        pickCb({
          lng: e.lngLat.lng,
          lat: e.lngLat.lat,
          street: String(vp.calle || ''),
          altura: String(vp.alt || ''),
          lado: (vp.lado === 'I' || vp.lado === 'D' ? vp.lado : '') as 'I' | 'D' | '',
          barrio: String(vp.barrio || ''),
        });
        return;
      }

      if (!hits.length) {
        selCb(null);
        return;
      }

      const top = hits[0];
      const lid = top.layer.id;
      const lngLat: [number, number] = [e.lngLat.lng, e.lngLat.lat];
      const geom = top.geometry
        ? ({ type: top.geometry.type, coordinates: (top.geometry as GeoJSON.Point | GeoJSON.LineString).coordinates } as const)
        : null;
      const pointLngLat: [number, number] =
        geom?.type === 'Point' && Array.isArray(geom.coordinates) && geom.coordinates.length >= 2
          ? [Number(geom.coordinates[0]), Number(geom.coordinates[1])]
          : lngLat;

      if (lid === 'community-reports-circle') {
        const rid = String(top.properties?.id || '');
        const found = repList.find((r) => r.id === rid);
        if (found) {
          selCb({
            type: 'report',
            report: found,
            lngLat: [found.lng, found.lat],
            geometry: { type: 'Point', coordinates: [found.lng, found.lat] },
          });
        }
      } else if (lid === 'entornos-circle') {
        selCb({ type: 'entorno', props: top.properties as unknown as EntornoProps, lngLat: pointLngLat, geometry: geom });
      } else if (lid === 'pasos-nivel-zonas-line') {
        const p = top.properties || {};
        selCb({
          type: 'entorno',
          props: {
            kind: 'paso_nivel',
            nombre: String(p.nombre || 'Paso ferroviario a nivel'),
            dir: String(p.calle || ''),
            barrio: String(p.barrio || ''),
            sub: 'Prohibido ±50 m a cada lado (100 m totales · Art. 7.1.9 b)',
            sched: '24h',
            rad: 50,
            src: 'osm_rail',
          },
          lngLat,
          geometry: geom,
        });
      } else if (lid === 'extras-urbanos-circle') {
        selCb({
          type: 'extra_urbano',
          props: top.properties as unknown as ExtraUrbanoProps,
          lngLat: pointLngLat,
          geometry: geom,
        });
      } else if (lid === 'ferias-line') {
        selCb({ type: 'extra_urbano', props: top.properties as unknown as ExtraUrbanoProps, lngLat, geometry: geom });
      } else if (lid === 'mapillary-signs-circle') {
        selCb({
          type: 'mapillary',
          props: top.properties as unknown as MapillarySignProps,
          lngLat: pointLngLat,
          geometry: geom,
        });
      } else if (lid === 'garajes-circle') {
        selCb({ type: 'garage', props: top.properties as unknown as GarageProps, lngLat: pointLngLat, geometry: geom });
      } else if (lid === 'cajones-circle') {
        selCb({ type: 'cajon', props: top.properties as unknown as CajonProps, lngLat: pointLngLat, geometry: geom });
      } else if (lid === 'paradas-zonas-line') {
        selCb({ type: 'bus', props: top.properties as unknown as BusZoneProps, lngLat, geometry: geom });
      } else if (lid === 'veredas-solid' || lid === 'veredas-dashed') {
        const verProps = top.properties as unknown as VeredaProps;
        const verConv = Number(verProps.conv || 0);
        // Collect contextual nearby restriction warnings from active rendered layers (0 extra bytes in PMTiles)
        const ctxLayers = CONTEXT_CHECK_LAYERS.filter((l) => map.getLayer(l));
        const ctxBox: [maplibregl.PointLike, maplibregl.PointLike] = [
          [e.point.x - 24, e.point.y - 24],
          [e.point.x + 24, e.point.y + 24],
        ];
        const ctxHits = ctxLayers.length ? map.queryRenderedFeatures(ctxBox, { layers: ctxLayers }) : [];
        const alertSet = new Set<string>();
        for (const ch of ctxHits) {
          const clid = ch.layer.id;
          const cp = ch.properties || {};
          if (clid === 'zonas-restringidas-fill') {
            alertSet.add(
              'Área Ambiental Centro (Ley 5.786, Lun–Vie 11–16 h · trámite REBAC actualmente suspendido / libre circulación vigente)',
            );
          } else if (clid === 'pasos-nivel-zonas-line') {
            alertSet.add('Paso ferroviario a nivel cercano (prohibido ±50 m · Art. 7.1.9 b)');
          } else if (clid === 'vias-restringidas-line') {
            if (cp.kind === 'convivencia') {
              if (verConv === 0) {
                alertSet.add('Calle de convivencia / peatonal cercana (prohibido 24 h sin cartel, salvo dársenas)');
              }
            } else if (cp.kind === 'carril_exclusivo') alertSet.add(`${String(cp.nombre || 'Carril exclusivo')} (Art. 7.1.9 n)`);
            else if (cp.kind === 'puente_tunel') alertSet.add('Puente / túnel / bajo nivel (prohibido 24 h sin cartel)');
          } else if (clid === 'entornos-circle') {
            if (cp.kind === 'escuela') {
              alertSet.add(
                Number(cp.mly) === 1
                  ? 'Escuela cercana con cartel detectado (posible Sube y Baja / ±10 m escolar)'
                  : 'Escuela cercana (±10 m en horario escolar · verificá Sube y Baja)',
              );
            } else if (cp.kind === 'salud') alertSet.add('Centro de salud cercano (±10 m 24 h · Art. 7.1.9 l.1)');
            else if (cp.kind === 'emergencia') alertSet.add('Comisaría/Bomberos cercano (prohib. estac. y det. 24 h sin cartel)');
            else if (cp.kind === 'subte') alertSet.add('Boca de Subte cercana (prohibido frente a boca 24 h sin cartel)');
            else if (cp.kind === 'banco') alertSet.add('Banco cercano (±10 m Lun–Vie 10–15 h · sin detención)');
            else if (cp.kind === 'embajada') alertSet.add('Embajada/Consulado cercano (reserva en horario de atención)');
          } else if (clid === 'extras-urbanos-circle' || clid === 'ferias-line') {
            if (cp.kind === 'feria') {
              const sched = formatFeriaWeeklySchedule({
                dow: typeof cp.dow === 'number' ? cp.dow : Number(cp.dow ?? -1),
                h0: typeof cp.h0 === 'number' ? cp.h0 : Number(cp.h0 ?? -1),
                h1: typeof cp.h1 === 'number' ? cp.h1 : Number(cp.h1 ?? -1),
                dia: String(cp.dia || ''),
                horario: String(cp.horario || ''),
              });
              alertSet.add(
                sched
                  ? `Feria Barrial FIAB en esta cuadra (${sched})`
                  : 'Feria Barrial FIAB en esta cuadra',
              );
            }
            else if (cp.kind === 'deck') alertSet.add('Deck gastronómico otorgado en esta cuadra');
            else if (cp.kind === 'ecobici') alertSet.add('Estación Ecobici sobre calzada en esta cuadra');
          }
          if (alertSet.size >= 4) break;
        }
        selCb({
          type: 'vereda',
          props: verProps,
          lngLat,
          contextAlerts: alertSet.size ? Array.from(alertSet) : undefined,
          geometry: geom,
        });
      } else if (lid === 'vias-restringidas-line') {
        selCb({ type: 'via_restringida', props: top.properties as unknown as ViaRestringidaProps, lngLat, geometry: geom });
      } else if (lid === 'zonas-restringidas-fill') {
        selCb({ type: 'zona_restringida', props: top.properties as unknown as ZonaRestringidaProps, lngLat, geometry: geom });
      } else if (lid === 'delito-automotor-fill') {
        selCb({ type: 'delito_automotor', props: top.properties as unknown as DelitoAutomotorProps, lngLat, geometry: geom });
      } else if (
        lid === 'riesgo-hidrico-critico-fill' ||
        lid === 'riesgo-hidrico-monitoreo-fill' ||
        lid === 'riesgo-hidrico-cuenca-fill'
      ) {
        selCb({ type: 'riesgo_hidrico', props: top.properties as unknown as RiesgoHidricoProps, lngLat, geometry: geom });
      } else if (lid === 'cortes-obras-line' || lid === 'cortes-live-line' || lid === 'cortes-live-circle') {
        selCb({
          type: 'corte_obra',
          props: top.properties as unknown as CorteObraProps,
          lngLat: lid === 'cortes-live-circle' ? pointLngLat : lngLat,
          geometry: geom,
        });
      } else if (lid === 'contenedores-circle') {
        selCb({ type: 'contenedor', props: top.properties as unknown as ContenedorProps, lngLat: pointLngLat, geometry: geom });
      } else if (lid === 'playas-concesionadas-circle') {
        selCb({ type: 'playa_publica', props: top.properties as unknown as PlayaPublicaProps, lngLat: pointLngLat, geometry: geom });
      } else if (lid === 'camaras-control-circle') {
        selCb({ type: 'camara_control', props: top.properties as unknown as CamaraControlProps, lngLat: pointLngLat, geometry: geom });
      } else if (lid === 'cargadores-ev-circle') {
        selCb({ type: 'cargador_ev', props: top.properties as unknown as CargadorEvProps, lngLat: pointLngLat, geometry: geom });
      } else if (lid === 'arbolado-riesgo-fill') {
        selCb({ type: 'arbolado_riesgo', props: top.properties as unknown as ArboladoRiesgoProps, lngLat, geometry: geom });
      } else if (lid === 'estadios-acarreo-circle' || lid === 'estadios-acarreo-fill') {
        selCb({
          type: 'estadio_acarreo',
          props: top.properties as unknown as EstadioAcarreoProps,
          lngLat: lid === 'estadios-acarreo-circle' ? pointLngLat : lngLat,
          geometry: geom,
        });
      } else if (lid === 'ochavas-circle') {
        selCb({
          type: 'ochava',
          props: top.properties as unknown as OchavaProps,
          lngLat: pointLngLat,
          geometry: geom,
        });
      } else if (lid === 'driveways-circle') {
        selCb({
          type: 'driveway',
          props: top.properties as unknown as DrivewayProps,
          lngLat: pointLngLat,
          geometry: geom,
        });
      } else if (lid === 'reservas-5m-circle') {
        selCb({
          type: 'reserva_5m',
          props: top.properties as unknown as Reserva5mProps,
          lngLat: pointLngLat,
          geometry: geom,
        });
      }
    });

    // Switch basemap style cleanly on light/dark toggle without blanking offline
    map.on('error', () => {
      if (!styleReadyRef.current && !fallbackAppliedRef.current) {
        fallbackAppliedRef.current = true;
        map.setStyle(buildOfflineFallbackStyle(propsRef.current.darkMode));
      }
    });

    mapHandleRef.current = {
      flyTo: (lng: number, lat: number, zoom = 16) => {
        map.flyTo({ center: [lng, lat], zoom, duration: propsRef.current.reducedMotion ? 0 : 750 });
      },
      resetNorth: () => {
        map.easeTo({ bearing: 0, pitch: 0, duration: propsRef.current.reducedMotion ? 0 : 350 });
      },
      fitBounds: (bounds: [[number, number], [number, number]]) => {
        map.fitBounds(bounds, {
          padding: 48,
          maxZoom: 17.5,
          duration: propsRef.current.reducedMotion ? 0 : 650,
        });
      },
    };

    return () => {
      if (moveTimer !== null) window.clearTimeout(moveTimer);
      mapHandleRef.current = null;
      styleReadyRef.current = false;
      fallbackAppliedRef.current = false;
      map.remove();
      mapRef.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Switch basemap style cleanly on light/dark toggle (offline-safe: falls back to local style if uncached)
  const prevDarkRef = useRef(darkMode);
  useEffect(() => {
    if (prevDarkRef.current === darkMode) return;
    prevDarkRef.current = darkMode;
    const map = mapRef.current;
    if (!map) return;
    let cancelled = false;
    styleReadyRef.current = false;
    fallbackAppliedRef.current = false;
    void resolveBasemapStyle(darkMode).then((nextStyle) => {
      if (cancelled || mapRef.current !== map) return;
      map.setStyle(nextStyle);
    });
    return () => {
      cancelled = true;
    };
  }, [darkMode]);

  // 1a. Update regime paint/filters ONLY when regime booleans, alert filter, palette, or nearby radius change
  const nearbyKey =
    nearbyCenter && nearbyRadiusMeters && nearbyRadiusMeters > 0
      ? `${nearbyCenter.lng.toFixed(5)},${nearbyCenter.lat.toFixed(5)},${nearbyRadiusMeters}`
      : 'off';
  const regimeStyleKey = [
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
    isNightTime,
    layers.onlyMapillaryAlerts,
    colorblindFriendly,
    nearbyKey,
  ].join('|');

  useEffect(() => {
    const map = mapRef.current;
    if (map) syncRegimeStyle(map);
  }, [regimeStyleKey]);

  // 1b. Update layer visibility incrementally (diffing only layers that actually toggled)
  const layerVisKey = [
    layers.veredas,
    layers.busZones,
    layers.garages,
    layers.cajones,
    layers.entornos,
    layers.zonasRestringidas,
    layers.extrasUrbanos,
    layers.mapillary,
    layers.ciclovias,
    layers.metrobus,
    layers.community,
    layers.delitoAutomotor,
    layers.riesgoHidrico,
    layers.cortesTransito,
    layers.contenedores,
    layers.playasPublicas,
    layers.camarasControl,
    layers.cargadoresEv,
    layers.arboladoRiesgo,
    layers.estadiosAcarreo,
    layers.ochavas,
    layers.driveways,
    layers.reservas5m,
  ].join('|');

  useEffect(() => {
    const map = mapRef.current;
    if (map) syncLayerVisibility(map, false);
  }, [layerVisKey]);

  // 1c. Update live GCBA cortes GeoJSON when fetched
  useEffect(() => {
    const map = mapRef.current;
    if (map) syncLiveCortesSource(map);
  }, [liveCortesFeatures]);

  // 2. Update community GeoJSON source when reports list or nearby radius filter changes
  useEffect(() => {
    const map = mapRef.current;
    if (map) syncReportsSource(map);
  }, [reports, nearbyKey]);

  // 3. Update parked car marker only when active session changes
  useEffect(() => {
    const map = mapRef.current;
    if (map) syncParkedCarSource(map);
  }, [activeSession?.id, activeSession?.lat, activeSession?.lng]);

  // 3a. Update active in-app route GeoJSON when route changes
  useEffect(() => {
    const map = mapRef.current;
    if (map) syncActiveRouteSource(map);
  }, [activeRoute]);

  // 3b. Update selection highlight border when selected feature, toggle, or layers change
  useEffect(() => {
    const map = mapRef.current;
    if (map) syncSelectionHighlight(map);
  }, [selectedFeature, highlightSelectedElement, layers]);

  // 3c. Update Resident MiBA 300 m circle when home anchor changes
  useEffect(() => {
    const map = mapRef.current;
    if (map) syncResidentMibaOverlay(map);
  }, [residentMibaCenter?.lat, residentMibaCenter?.lng]);

  // 3d. Sync map orientation (northUp locked vs headingUp free rotation)
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    if (mapOrientation === 'headingUp') {
      map.dragRotate.enable();
      map.touchZoomRotate.enableRotation();
    } else {
      map.dragRotate.disable();
      map.touchZoomRotate.disableRotation();
      if (map.getBearing() !== 0) {
        map.easeTo({ bearing: 0, duration: reducedMotion ? 0 : 300 });
      }
    }
  }, [mapOrientation, reducedMotion]);

  // 4. Reflect reportPickMode immediately on cursor
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    map.getCanvas().style.cursor = reportPickMode
      ? 'crosshair'
      : hoverCountRef.current > 0
        ? 'pointer'
        : '';
  }, [reportPickMode]);

  return <div ref={containerRef} className="map-canvas" />;
});
