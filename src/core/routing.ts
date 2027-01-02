/**
 * Free OSM-backed in-app routing helper for Baquía Estacionar Web
 * (OSRM -> Valhalla cascade with instant offline straight-line fallback).
 * 100% parity with `mobile/lib/services/parking_routing_service.dart`.
 */

export type ParkingRouteMode = 'driving' | 'walking';

export interface RouteLngLat {
  lng: number;
  lat: number;
}

export interface ParkingRouteResult {
  origin: RouteLngLat;
  destination: RouteLngLat;
  destinationLabel: string;
  mode: ParkingRouteMode;
  points: [number, number][]; // [lng, lat][]
  distanceMeters: number;
  durationSeconds: number;
  provider: 'osrm' | 'valhalla' | 'straight_line';
  isStraightLineFallback: boolean;
  isToParkedCar: boolean;
}

export function haversineRouteMeters(a: RouteLngLat, b: RouteLngLat): number {
  const R = 6_371_000;
  const toRad = (d: number) => (d * Math.PI) / 180;
  const dLat = toRad(b.lat - a.lat);
  const dLng = toRad(b.lng - a.lng);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
}

export function estimateRouteDurationSeconds(meters: number, mode: ParkingRouteMode): number {
  const speedMps = mode === 'walking' ? 1.33 : 6.1;
  return Math.max(30, meters / speedMps);
}

export function decodePolyline6(encoded: string): [number, number][] {
  const pts: [number, number][] = [];
  let index = 0;
  let lat = 0;
  let lng = 0;
  while (index < encoded.length) {
    let shift = 0;
    let result = 0;
    let b = 0;
    do {
      b = encoded.charCodeAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20 && index < encoded.length);
    const dLat = (result & 1) !== 0 ? ~(result >> 1) : result >> 1;
    lat += dLat;

    shift = 0;
    result = 0;
    if (index >= encoded.length) break;
    do {
      b = encoded.charCodeAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20 && index < encoded.length);
    const dLng = (result & 1) !== 0 ? ~(result >> 1) : result >> 1;
    lng += dLng;

    pts.push([lng / 1e6, lat / 1e6]);
  }
  return pts;
}

export function buildStraightLineRoute(params: {
  origin: RouteLngLat;
  destination: RouteLngLat;
  destinationLabel: string;
  mode: ParkingRouteMode;
  isToParkedCar?: boolean;
}): ParkingRouteResult {
  const dist = haversineRouteMeters(params.origin, params.destination);
  return {
    origin: params.origin,
    destination: params.destination,
    destinationLabel: params.destinationLabel,
    mode: params.mode,
    points: [
      [params.origin.lng, params.origin.lat],
      [params.destination.lng, params.destination.lat],
    ],
    distanceMeters: dist,
    durationSeconds: estimateRouteDurationSeconds(dist, params.mode),
    provider: 'straight_line',
    isStraightLineFallback: true,
    isToParkedCar: Boolean(params.isToParkedCar),
  };
}

export function computeRouteBounds(route: ParkingRouteResult): [[number, number], [number, number]] {
  let west = route.origin.lng;
  let east = route.origin.lng;
  let south = route.origin.lat;
  let north = route.origin.lat;
  const allPts: [number, number][] = [
    ...route.points,
    [route.origin.lng, route.origin.lat],
    [route.destination.lng, route.destination.lat],
  ];
  for (const [lng, lat] of allPts) {
    if (lng < west) west = lng;
    if (lng > east) east = lng;
    if (lat < south) south = lat;
    if (lat > north) north = lat;
  }
  const minPad = 0.0012;
  const lngPad = Math.max(minPad, (east - west) * 0.16);
  const latPad = Math.max(minPad, (north - south) * 0.18);
  return [
    [west - lngPad, south - latPad],
    [east + lngPad, north + latPad],
  ];
}

export function formatRouteDistance(
  meters: number,
  unitSystem: 'metric' | 'imperial' = 'metric',
): string {
  if (unitSystem === 'imperial') {
    const miles = meters / 1609.344;
    if (miles < 0.1) {
      const feet = meters * 3.28084;
      return `${Math.max(30, Math.round(feet / 10) * 10)} ft`;
    }
    return `${miles.toFixed(1)} mi`;
  }
  if (meters < 1000) {
    return `${Math.max(10, Math.round(meters / 10) * 10)} m`;
  }
  return `${(meters / 1000).toFixed(1)} km`;
}

export function formatRouteDuration(seconds: number): string {
  const mins = Math.max(1, Math.round(seconds / 60));
  if (mins < 60) return `${mins} min`;
  const h = Math.floor(mins / 60);
  const rem = mins % 60;
  return rem === 0 ? `${h} h` : `${h} h ${rem} min`;
}

interface CacheEntry {
  result: ParkingRouteResult;
  savedAtMs: number;
}

const routeCache = new Map<string, CacheEntry>();
const CACHE_TTL_MS = 3 * 60 * 1000;

function routeCacheKey(origin: RouteLngLat, dest: RouteLngLat, mode: ParkingRouteMode): string {
  const q4 = (p: RouteLngLat) => `${p.lat.toFixed(4)},${p.lng.toFixed(4)}`;
  return `${mode}|${q4(origin)}>${q4(dest)}`;
}

export async function calculateParkingRoute(params: {
  origin: RouteLngLat;
  destination: RouteLngLat;
  destinationLabel: string;
  mode: ParkingRouteMode;
  offlineMode?: boolean;
  isToParkedCar?: boolean;
  fetchImpl?: typeof fetch;
}): Promise<ParkingRouteResult> {
  const {
    origin,
    destination,
    destinationLabel,
    mode,
    offlineMode = false,
    isToParkedCar = false,
    fetchImpl = fetch,
  } = params;

  const key = routeCacheKey(origin, destination, mode);
  const now = Date.now();
  const cached = routeCache.get(key);
  if (cached && now - cached.savedAtMs < CACHE_TTL_MS) {
    return {
      ...cached.result,
      origin,
      destination,
      destinationLabel,
      mode,
      isToParkedCar,
    };
  }

  if (!offlineMode) {
    // 1. OSRM public router
    try {
      const profile = mode === 'walking' ? 'foot' : 'driving';
      const coords = `${origin.lng.toFixed(5)},${origin.lat.toFixed(5)};${destination.lng.toFixed(5)},${destination.lat.toFixed(5)}`;
      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), 8000);
      const resp = await fetchImpl(
        `https://router.project-osrm.org/route/v1/${profile}/${coords}?overview=full&geometries=geojson&steps=false&alternatives=false`,
        { headers: { Accept: 'application/json' }, signal: ctrl.signal },
      );
      clearTimeout(timer);
      if (resp.ok) {
        const data = (await resp.json()) as {
          routes?: Array<{
            distance?: number;
            duration?: number;
            geometry?: { coordinates?: [number, number][] };
          }>;
        };
        const first = data.routes?.[0];
        const pts = first?.geometry?.coordinates;
        if (Array.isArray(pts) && pts.length >= 2) {
          const dist = Number(first?.distance) || haversineRouteMeters(origin, destination);
          const dur = Number(first?.duration) || estimateRouteDurationSeconds(dist, mode);
          const res: ParkingRouteResult = {
            origin,
            destination,
            destinationLabel,
            mode,
            points: pts,
            distanceMeters: dist,
            durationSeconds: dur,
            provider: 'osrm',
            isStraightLineFallback: false,
            isToParkedCar,
          };
          routeCache.set(key, { result: res, savedAtMs: now });
          return res;
        }
      }
    } catch {
      // Fall through to Valhalla
    }

    // 2. Valhalla OSM fallback
    try {
      const costing = mode === 'walking' ? 'pedestrian' : 'auto';
      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), 8000);
      const resp = await fetchImpl('https://valhalla1.openstreetmap.de/route', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({
          locations: [
            { lat: Number(origin.lat.toFixed(5)), lon: Number(origin.lng.toFixed(5)) },
            { lat: Number(destination.lat.toFixed(5)), lon: Number(destination.lng.toFixed(5)) },
          ],
          costing,
          directions_options: { units: 'kilometers', directions_type: 'none' },
        }),
        signal: ctrl.signal,
      });
      clearTimeout(timer);
      if (resp.ok) {
        const data = (await resp.json()) as {
          trip?: { summary?: { length?: number; time?: number }; legs?: Array<{ shape?: string }> };
        };
        const legs = data.trip?.legs ?? [];
        const pts: [number, number][] = [];
        for (const leg of legs) {
          if (!leg.shape) continue;
          const decoded = decodePolyline6(leg.shape);
          if (pts.length > 0 && decoded.length > 0) {
            pts.push(...decoded.slice(1));
          } else {
            pts.push(...decoded);
          }
        }
        if (pts.length >= 2) {
          const km = Number(data.trip?.summary?.length) || 0;
          const dist = km > 0 ? km * 1000 : haversineRouteMeters(origin, destination);
          const dur = Number(data.trip?.summary?.time) || estimateRouteDurationSeconds(dist, mode);
          const res: ParkingRouteResult = {
            origin,
            destination,
            destinationLabel,
            mode,
            points: pts,
            distanceMeters: dist,
            durationSeconds: dur,
            provider: 'valhalla',
            isStraightLineFallback: false,
            isToParkedCar,
          };
          routeCache.set(key, { result: res, savedAtMs: now });
          return res;
        }
      }
    } catch {
      // Fall through to offline straight-line fallback
    }
  }

  return buildStraightLineRoute({ origin, destination, destinationLabel, mode, isToParkedCar });
}
