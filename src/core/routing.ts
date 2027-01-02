/**
 * Free OSM-backed in-app routing helper for Baquía Estacionar Web
 * powered by `@baquia/kit/web-kit/routingCascade`
 * (OSRM -> Valhalla cascade with circuit breaker, LRU cache, and offline fallback).
 * 100% parity with `mobile/lib/services/parking_routing_service.dart`.
 */
import {
  createWebRoutingEngine,
  decodePolyline,
  haversineMeters,
} from '@baquia/kit/web-kit/routingCascade';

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
  return haversineMeters({ lat: a.lat, lng: a.lng }, { lat: b.lat, lng: b.lng });
}

export function estimateRouteDurationSeconds(meters: number, mode: ParkingRouteMode): number {
  const speedMps = mode === 'walking' ? 1.33 : 6.1;
  return Math.max(30, meters / speedMps);
}

export function decodePolyline6(encoded: string): [number, number][] {
  return decodePolyline(encoded, 6).map((p) => [p.lng, p.lat]);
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

const sharedRoutingEngine = createWebRoutingEngine({
  cacheTtlMs: 3 * 60 * 1000,
  timeoutMs: 8000,
});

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
    fetchImpl,
  } = params;

  const engine = fetchImpl
    ? createWebRoutingEngine({ fetchImpl, timeoutMs: 8000 })
    : sharedRoutingEngine;

  const result = await engine.calculateRoute({
    origin: { lat: origin.lat, lng: origin.lng },
    destination: { lat: destination.lat, lng: destination.lng },
    mode,
    offlineMode,
  });

  if (!result || result.points.length < 2) {
    return buildStraightLineRoute({ origin, destination, destinationLabel, mode, isToParkedCar });
  }

  return {
    origin,
    destination,
    destinationLabel,
    mode,
    points: result.points.map((p) => [p.lng, p.lat]),
    distanceMeters: result.distanceMeters,
    durationSeconds: result.durationSeconds,
    provider: result.provider,
    isStraightLineFallback: result.isStraightLineFallback,
    isToParkedCar,
  };
}
