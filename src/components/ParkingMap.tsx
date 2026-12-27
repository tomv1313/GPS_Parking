import { memo, useEffect, useRef } from 'react';
import maplibregl from 'maplibre-gl';
import { PMTiles, Protocol } from 'pmtiles';
import { CachedPmtilesSource } from '../core/pmtilesCacheSource';
import type {
  BusZoneProps,
  CajonProps,
  GarageProps,
  LayerVisibility,
  MapillarySignProps,
  ParkingSession,
  SelectedFeature,
  SignReport,
  VeredaProps,
} from '../types/parking';
import type { RegimeWindowResult } from '../core/parkingRules';
import type { MapViewport } from '../core/preferences';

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

export interface ParkingMapHandle {
  flyTo: (lng: number, lat: number, zoom?: number) => void;
}

interface ParkingMapProps {
  darkMode: boolean;
  initialView: MapViewport;
  layers: LayerVisibility;
  aveWindow: RegimeWindowResult;
  medWindow: RegimeWindowResult;
  cajWindow: RegimeWindowResult;
  reports: SignReport[];
  activeSession: ParkingSession | null;
  reportPickMode: boolean;
  nearbyCenter: { lng: number; lat: number } | null;
  nearbyRadiusMeters: number | null;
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
  'mapillary-signs-circle',
  'garajes-circle',
  'cajones-circle',
  'paradas-zonas-line',
  'veredas-solid',
  'veredas-dashed',
];

const RADIUS_ONLY_LAYERS = [
  'paradas-zonas-halo',
  'paradas-zonas-line',
  'cajones-circle',
  'garajes-circle',
  'garajes-label',
  'ciclovias-line',
  'metrobus-line',
  'zonas-tarifadas-fill',
  'zonas-tarifadas-line',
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
  };
}

export const ParkingMap = memo(function ParkingMap({
  darkMode,
  initialView,
  layers,
  aveWindow,
  medWindow,
  cajWindow,
  reports,
  activeSession,
  reportPickMode,
  nearbyCenter,
  nearbyRadiusMeters,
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
  const hoverCountRef = useRef(0);
  const prevLayerVisRef = useRef<Record<string, boolean>>({});

  // Keep latest callbacks/props in refs for event listeners
  const propsRef = useRef({
    layers,
    aveWindow,
    medWindow,
    cajWindow,
    reports,
    activeSession,
    reportPickMode,
    nearbyCenter,
    nearbyRadiusMeters,
    colorblindFriendly,
    reducedMotion,
    onSelectFeature,
    onPickReportLocation,
    onMoveEnd,
    onGpsUpdate,
  });
  propsRef.current = {
    layers,
    aveWindow,
    medWindow,
    cajWindow,
    reports,
    activeSession,
    reportPickMode,
    nearbyCenter,
    nearbyRadiusMeters,
    colorblindFriendly,
    reducedMotion,
    onSelectFeature,
    onPickReportLocation,
    onMoveEnd,
    onGpsUpdate,
  };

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
      nearbyCenter: nc,
      nearbyRadiusMeters: nr,
      colorblindFriendly: cb,
    } = propsRef.current;
    const c = computeDynamicColors(aveW, medW, cajW, cb);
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

    syncNearbyOverlay(map);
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
      ['cajones-circle', ly.cajones],
      ['ciclovias-line', ly.ciclovias],
      ['metrobus-line', ly.metrobus],
      ['paradas-zonas-halo', ly.busZones],
      ['paradas-zonas-line', ly.busZones],
      ['garajes-circle', ly.garages],
      ['garajes-label', ly.garages],
      ['mapillary-signs-circle', ly.mapillary],
      ['community-reports-circle', ly.community],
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

  function addParkingLayers(map: maplibregl.Map) {
    const pmtilesUrl = `pmtiles://${window.location.origin}/data/caba_estacionamiento.pmtiles`;

    if (!map.getSource('caba_parking')) {
      map.addSource('caba_parking', {
        type: 'vector',
        url: pmtilesUrl,
      });
    }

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

    // 2. Metrobus & Ciclovías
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

    // 7. Mapillary v4 Signs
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
          'ciclovia_remapped', '#06b6d4',
          'parking_info', '#3b82f6',
          '#f97316',
        ],
        'circle-stroke-width': 1.5,
        'circle-stroke-color': '#ffffff',
        'circle-opacity': ['interpolate', ['linear'], ['zoom'], 14.5, 0.3, 15, 1],
        'circle-stroke-opacity': ['interpolate', ['linear'], ['zoom'], 14.5, 0.3, 15, 1],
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

    // 9. Active Parked Car marker
    map.addSource('parked-car', {
      type: 'geojson',
      data: { type: 'FeatureCollection', features: [] },
    });
    map.addLayer({
      id: 'parked-car-halo',
      type: 'circle',
      source: 'parked-car',
      paint: {
        'circle-radius': 16,
        'circle-color': 'rgba(37, 99, 235, 0.25)',
      },
    });
    map.addLayer({
      id: 'parked-car-dot',
      type: 'circle',
      source: 'parked-car',
      paint: {
        'circle-radius': 8,
        'circle-color': '#2563eb',
        'circle-stroke-width': 3,
        'circle-stroke-color': '#ffffff',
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

    styleReadyRef.current = true;
    hoverCountRef.current = 0;
    prevLayerVisRef.current = {};
    syncRegimeStyle(map);
    syncLayerVisibility(map, true);
    syncReportsSource(map);
    syncParkedCarSource(map);
  }

  // Initialize MapLibre once (North-up 2D street map: clean two-finger pinch-zoom without accidental spin/3D tilt)
  useEffect(() => {
    if (!containerRef.current) return;
    const archiveHttpUrl = `${window.location.origin}/data/caba_estacionamiento.pmtiles`;
    ensurePmtilesProtocol(archiveHttpUrl);

    const map = new maplibregl.Map({
      container: containerRef.current,
      style: darkMode ? STYLE_DARK : STYLE_LIGHT,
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
      const box: [maplibregl.PointLike, maplibregl.PointLike] = [
        [e.point.x - 8, e.point.y - 8],
        [e.point.x + 8, e.point.y + 8],
      ];
      const hits = map.queryRenderedFeatures(box, { layers: availableLayers });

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

      if (lid === 'community-reports-circle') {
        const rid = String(top.properties?.id || '');
        const found = repList.find((r) => r.id === rid);
        if (found) selCb({ type: 'report', report: found, lngLat: [found.lng, found.lat] });
      } else if (lid === 'mapillary-signs-circle') {
        selCb({ type: 'mapillary', props: top.properties as unknown as MapillarySignProps, lngLat });
      } else if (lid === 'garajes-circle') {
        selCb({ type: 'garage', props: top.properties as unknown as GarageProps, lngLat });
      } else if (lid === 'cajones-circle') {
        selCb({ type: 'cajon', props: top.properties as unknown as CajonProps, lngLat });
      } else if (lid === 'paradas-zonas-line') {
        selCb({ type: 'bus', props: top.properties as unknown as BusZoneProps, lngLat });
      } else if (lid === 'veredas-solid' || lid === 'veredas-dashed') {
        selCb({ type: 'vereda', props: top.properties as unknown as VeredaProps, lngLat });
      }
    });

    mapHandleRef.current = {
      flyTo: (lng: number, lat: number, zoom = 16) => {
        map.flyTo({ center: [lng, lat], zoom, duration: propsRef.current.reducedMotion ? 0 : 750 });
      },
    };

    return () => {
      if (moveTimer !== null) window.clearTimeout(moveTimer);
      mapHandleRef.current = null;
      styleReadyRef.current = false;
      map.remove();
      mapRef.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Switch basemap style cleanly on light/dark toggle
  const prevDarkRef = useRef(darkMode);
  useEffect(() => {
    if (prevDarkRef.current === darkMode) return;
    prevDarkRef.current = darkMode;
    const map = mapRef.current;
    if (!map) return;
    styleReadyRef.current = false;
    map.setStyle(darkMode ? STYLE_DARK : STYLE_LIGHT);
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
    layers.mapillary,
    layers.ciclovias,
    layers.metrobus,
    layers.community,
  ].join('|');

  useEffect(() => {
    const map = mapRef.current;
    if (map) syncLayerVisibility(map, false);
  }, [layerVisKey]);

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
