/**
 * Back-office / moderation report validator using Mapillary API v4 (CC BY-SA 4.0).
 *
 * Delegates all HTTP, caching, circuit-breaker, geometry, and asymmetric date
 * evaluation logic to `@baquia/kit/server-kit/mapillary` while preserving
 * `GPS_Parking`'s domain-specific CABA curb-sign category rules.
 *
 * Legal & quota guardrails:
 * - Strictly for on-demand back-office moderation / report verification (Mapillary ToS § 12(i));
 *   never invoked from live navigation loops (§ 5).
 * - Always returns mandatory Mapillary attribution metadata (§ 11).
 * - Asymmetric date logic: `canAutoReject` is always `false`.
 */
import {
  MAPILLARY_ATTRIBUTION,
  angleDiffDegrees,
  bearingDegrees,
  buildBboxForRadius,
  createMapillaryValidator,
  evaluateMapillaryEvidence,
  haversineMeters,
  isImageFacingTarget,
  parseMapillaryTimestampMs,
} from '@baquia/kit/server-kit/mapillaryValidator';

export {
  MAPILLARY_ATTRIBUTION,
  angleDiffDegrees,
  bearingDegrees,
  buildBboxForRadius,
  haversineMeters,
  isImageFacingTarget,
  parseMapillaryTimestampMs,
};

const NO_PARKING_PATTERNS = [
  'regulatory--no-parking*',
  'regulatory--no-parking-or-no-stopping*',
  'regulatory--no-stopping*',
];

const PARKING_INFO_PATTERNS = [
  'information--parking*',
  'object--traffic-sign--information-parking',
  'information--disabled-persons*',
];

export const PARKING_CATEGORY_RULES = Object.freeze({
  no_parking: {
    label: 'Cartel Prohibido Estacionar',
    objectValues: [...NO_PARKING_PATTERNS],
    corroboratePrefixes: ['regulatory--no-parking', 'regulatory--no-stopping'],
    conflictPrefixes: [],
  },
  no_stopping: {
    label: 'Prohibido Estacionar y Detenerse',
    objectValues: [
      'regulatory--no-stopping*',
      'regulatory--no-parking-or-no-stopping*',
      'regulatory--no-parking*',
    ],
    corroboratePrefixes: [
      'regulatory--no-stopping',
      'regulatory--no-parking-or-no-stopping',
      'regulatory--no-parking',
    ],
    conflictPrefixes: [],
  },
  yellow_curb: {
    label: 'Cordón amarillo pintado',
    objectValues: [...NO_PARKING_PATTERNS, 'complementary--tow-away-zone*'],
    corroboratePrefixes: [
      'regulatory--no-parking',
      'regulatory--no-stopping',
      'complementary--tow-away-zone',
    ],
    conflictPrefixes: [],
  },
  reserved_5m: {
    label: 'Reserva 5 m / Discapacidad (sin patente)',
    objectValues: [
      'regulatory--reserved-parking*',
      'information--disabled-persons*',
      ...NO_PARKING_PATTERNS,
    ],
    corroboratePrefixes: [
      'regulatory--reserved-parking',
      'information--disabled-persons',
      'regulatory--no-parking',
    ],
    conflictPrefixes: [],
  },
  bus_bay: {
    label: 'Parada de colectivo / cajón pintado',
    objectValues: [
      'information--bus-stop*',
      'regulatory--buses-only*',
      ...NO_PARKING_PATTERNS,
    ],
    corroboratePrefixes: [
      'information--bus-stop',
      'regulatory--buses-only',
      'regulatory--no-parking',
      'regulatory--no-stopping',
    ],
    conflictPrefixes: [],
  },
  ciclovia: {
    label: 'Ciclovía / bicisenda nueva',
    objectValues: [
      'regulatory--bicycles-only*',
      'regulatory--shared-path-pedestrians-and-bicycles*',
      'warning--bicycles-crossing*',
      ...NO_PARKING_PATTERNS,
    ],
    corroboratePrefixes: [
      'regulatory--bicycles-only',
      'regulatory--shared-path-pedestrians-and-bicycles',
      'warning--bicycles-crossing',
      'regulatory--no-parking',
      'regulatory--no-stopping',
    ],
    conflictPrefixes: [],
  },
  metered_change: {
    label: 'Cambio en Estacionamiento Medido',
    objectValues: [...PARKING_INFO_PATTERNS, ...NO_PARKING_PATTERNS],
    corroboratePrefixes: [
      'information--parking',
      'object--traffic-sign--information-parking',
    ],
    conflictPrefixes: [],
  },
  allowed_change: {
    label: 'Ahora permitido estacionar',
    objectValues: [...PARKING_INFO_PATTERNS, ...NO_PARKING_PATTERNS],
    corroboratePrefixes: [
      'information--parking',
      'object--traffic-sign--information-parking',
    ],
    conflictPrefixes: ['regulatory--no-parking', 'regulatory--no-stopping'],
  },
  garage_closed: {
    label: 'Garage cerrado / cambio de acceso',
    objectValues: [...NO_PARKING_PATTERNS, ...PARKING_INFO_PATTERNS],
    corroboratePrefixes: [
      'information--parking',
      'object--traffic-sign--information-parking',
    ],
    conflictPrefixes: [],
  },
  other: {
    label: 'Otra novedad en la cuadra',
    objectValues: [...NO_PARKING_PATTERNS, ...PARKING_INFO_PATTERNS],
    corroboratePrefixes: [
      'regulatory--no-parking',
      'regulatory--no-stopping',
      'information--parking',
    ],
    conflictPrefixes: [],
  },
});

const parkingMapillaryValidator = createMapillaryValidator({
  categoryRules: PARKING_CATEGORY_RULES,
  cachePrefix: 'pk',
  userAgent: 'baquia-estacionar-moderation/1.0',
});

export function clearMapillaryValidationCache() {
  parkingMapillaryValidator.clearCache();
}

export function evaluateParkingMapillaryEvidence({
  lat,
  lng,
  category = 'other',
  reportedAtMs = 0,
  radiusMeters = 45,
  features = [],
  images = [],
}) {
  const rawCat = typeof category === 'string' ? category : 'other';
  const safeCategory = Object.hasOwn(PARKING_CATEGORY_RULES, rawCat)
    ? rawCat
    : 'other';
  return evaluateMapillaryEvidence({
    lat,
    lng,
    category: safeCategory,
    rule: PARKING_CATEGORY_RULES[safeCategory],
    reportedAtMs,
    radiusMeters,
    features,
    images,
  });
}

export function validateParkingReportWithMapillary(params) {
  return parkingMapillaryValidator.validateReport(params);
}
