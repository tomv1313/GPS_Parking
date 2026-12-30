/**
 * Back-office / moderation report validator using Mapillary API v4 (CC BY-SA 4.0).
 *
 * Legal & quota guardrails:
 * - Strictly for on-demand back-office moderation / report verification (Mapillary ToS § 12(i));
 *   never invoked from live navigation loops (§ 5).
 * - Always returns mandatory Mapillary attribution metadata (§ 11).
 * - Applies asymmetric date logic: pre-report imagery can corroborate an existing sign,
 *   but NEVER auto-reject a newer user report (canAutoReject is always false when stale).
 * - Uses server-side Bearer token (never exposed to clients), bounded LRU cache,
 *   in-flight coalescing, and 429/5xx circuit-breaker backoff.
 */

export const MAPILLARY_ATTRIBUTION = Object.freeze({
  provider: 'Mapillary',
  license: 'CC BY-SA 4.0',
  url: 'https://www.mapillary.com',
  text: 'Imágenes y detecciones: Mapillary (CC BY-SA 4.0)',
});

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
    objectValues: ['regulatory--no-stopping*', 'regulatory--no-parking-or-no-stopping*', 'regulatory--no-parking*'],
    corroboratePrefixes: ['regulatory--no-stopping', 'regulatory--no-parking-or-no-stopping', 'regulatory--no-parking'],
    conflictPrefixes: [],
  },
  yellow_curb: {
    label: 'Cordón amarillo pintado',
    objectValues: [...NO_PARKING_PATTERNS, 'complementary--tow-away-zone*'],
    corroboratePrefixes: ['regulatory--no-parking', 'regulatory--no-stopping', 'complementary--tow-away-zone'],
    conflictPrefixes: [],
  },
  reserved_5m: {
    label: 'Reserva 5 m / Discapacidad (sin patente)',
    objectValues: ['regulatory--reserved-parking*', 'information--disabled-persons*', ...NO_PARKING_PATTERNS],
    corroboratePrefixes: ['regulatory--reserved-parking', 'information--disabled-persons', 'regulatory--no-parking'],
    conflictPrefixes: [],
  },
  bus_bay: {
    label: 'Parada de colectivo / cajón pintado',
    objectValues: ['information--bus-stop*', 'regulatory--buses-only*', ...NO_PARKING_PATTERNS],
    corroboratePrefixes: ['information--bus-stop', 'regulatory--buses-only', 'regulatory--no-parking', 'regulatory--no-stopping'],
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
    corroboratePrefixes: ['information--parking', 'object--traffic-sign--information-parking'],
    conflictPrefixes: [],
  },
  allowed_change: {
    label: 'Ahora permitido estacionar',
    objectValues: [...PARKING_INFO_PATTERNS, ...NO_PARKING_PATTERNS],
    corroboratePrefixes: ['information--parking', 'object--traffic-sign--information-parking'],
    conflictPrefixes: ['regulatory--no-parking', 'regulatory--no-stopping'],
  },
  garage_closed: {
    label: 'Garage cerrado / cambio de acceso',
    objectValues: [...NO_PARKING_PATTERNS, ...PARKING_INFO_PATTERNS],
    corroboratePrefixes: ['information--parking', 'object--traffic-sign--information-parking'],
    conflictPrefixes: [],
  },
  other: {
    label: 'Otra novedad en la cuadra',
    objectValues: [...NO_PARKING_PATTERNS, ...PARKING_INFO_PATTERNS],
    corroboratePrefixes: ['regulatory--no-parking', 'regulatory--no-stopping', 'information--parking'],
    conflictPrefixes: [],
  },
});

const EARTH_RADIUS_M = 6371000;
const DAY_MS = 24 * 60 * 60 * 1000;
const MAX_CACHE_ENTRIES = 500;
const CACHE_TTL_HIT_MS = 6 * 60 * 60 * 1000; // 6h for valid Mapillary lookups
const CACHE_TTL_EMPTY_MS = 30 * 60 * 1000; // 30m when no coverage found
const FETCH_TIMEOUT_MS = 8500;

const lookupCache = new Map();
const inFlightLookups = new Map();
let circuitBreakerUntilMs = 0;

function toRad(deg) {
  return (deg * Math.PI) / 180;
}

export function haversineMeters(lat1, lng1, lat2, lng2) {
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

export function bearingDegrees(lat1, lng1, lat2, lng2) {
  const phi1 = toRad(lat1);
  const phi2 = toRad(lat2);
  const dLon = toRad(lng2 - lng1);
  const y = Math.sin(dLon) * Math.cos(phi2);
  const x = Math.cos(phi1) * Math.sin(phi2) - Math.sin(phi1) * Math.cos(phi2) * Math.cos(dLon);
  return ((Math.atan2(y, x) * 180) / Math.PI + 360) % 360;
}

export function angleDiffDegrees(a, b) {
  const diff = Math.abs((((a - b) % 360) + 540) % 360 - 180);
  return diff;
}

export function isImageFacingTarget(imgLat, imgLng, compassAngle, targetLat, targetLng, isPano) {
  if (isPano) return true;
  if (!Number.isFinite(compassAngle)) return false;
  const dist = haversineMeters(imgLat, imgLng, targetLat, targetLng);
  if (dist < 6) return true;
  const targetBearing = bearingDegrees(imgLat, imgLng, targetLat, targetLng);
  return angleDiffDegrees(compassAngle, targetBearing) <= 68;
}

/**
 * Parses Mapillary timestamps:
 * - /images returns integer epoch ms (e.g. 1792180634827)
 * - /map_features returns ISO strings (e.g. "2016-11-12T12:45:46+0000")
 */
export function parseMapillaryTimestampMs(raw) {
  if (typeof raw === 'number' && Number.isFinite(raw) && raw > 0) {
    return raw < 1e12 ? Math.round(raw * 1000) : Math.round(raw);
  }
  if (typeof raw === 'string' && raw.trim()) {
    const trimmed = raw.trim();
    if (/^\d+$/.test(trimmed)) {
      const n = Number(trimmed);
      return n < 1e12 ? Math.round(n * 1000) : Math.round(n);
    }
    const parsed = Date.parse(trimmed);
    if (Number.isFinite(parsed) && parsed > 0) return parsed;
  }
  return 0;
}

export function buildBboxForRadius(lat, lng, radiusMeters = 45) {
  const clampedRadius = Math.max(15, Math.min(120, Number(radiusMeters) || 45));
  const latDelta = clampedRadius / 111320;
  const cosLat = Math.max(0.2, Math.cos(toRad(lat)));
  const lngDelta = clampedRadius / (111320 * cosLat);
  const minLng = Number((lng - lngDelta).toFixed(6));
  const minLat = Number((lat - latDelta).toFixed(6));
  const maxLng = Number((lng + lngDelta).toFixed(6));
  const maxLat = Number((lat + latDelta).toFixed(6));
  return `${minLng},${minLat},${maxLng},${maxLat}`;
}

function lruGet(key) {
  const entry = lookupCache.get(key);
  if (!entry) return null;
  if (Date.now() > entry.expiresAtMs) {
    lookupCache.delete(key);
    return null;
  }
  lookupCache.delete(key);
  lookupCache.set(key, entry);
  return entry;
}

function lruSet(key, payload, ttlMs) {
  if (lookupCache.has(key)) lookupCache.delete(key);
  lookupCache.set(key, { ...payload, expiresAtMs: Date.now() + ttlMs });
  while (lookupCache.size > MAX_CACHE_ENTRIES) {
    const oldestKey = lookupCache.keys().next().value;
    if (oldestKey === undefined) break;
    lookupCache.delete(oldestKey);
  }
}

export function clearMapillaryValidationCache() {
  lookupCache.clear();
  inFlightLookups.clear();
  circuitBreakerUntilMs = 0;
}

function matchesAnyPrefix(objectValue, prefixes) {
  const ov = String(objectValue || '').toLowerCase();
  return prefixes.some((p) => ov.startsWith(p));
}

function formatDateIso(ms) {
  if (!Number.isFinite(ms) || ms <= 0) return null;
  return new Date(ms).toISOString().slice(0, 10);
}

/**
 * Pure date-aware asymmetric evaluator for GPS_Parking sign reports.
 */
export function evaluateParkingMapillaryEvidence({
  lat,
  lng,
  category = 'other',
  reportedAtMs = 0,
  radiusMeters = 45,
  features = [],
  images = [],
}) {
  const rule = PARKING_CATEGORY_RULES[category] || PARKING_CATEGORY_RULES.other;
  const maxDist = Math.max(15, Math.min(120, Number(radiusMeters) || 45));
  const repMs = Number.isFinite(Number(reportedAtMs)) && Number(reportedAtMs) > 0 ? Number(reportedAtMs) : 0;

  const normalizedFeatures = (Array.isArray(features) ? features : [])
    .map((f) => {
      const coords = f?.geometry?.coordinates;
      if (!Array.isArray(coords) || coords.length < 2) return null;
      const fLng = Number(coords[0]);
      const fLat = Number(coords[1]);
      if (!Number.isFinite(fLat) || !Number.isFinite(fLng)) return null;
      const dist = haversineMeters(lat, lng, fLat, fLng);
      if (dist > maxDist) return null;
      const firstSeenAtMs = parseMapillaryTimestampMs(f.first_seen_at);
      const lastSeenAtMs = parseMapillaryTimestampMs(f.last_seen_at) || firstSeenAtMs;
      const objectValue = String(f.object_value || '');
      const isCorroborating = matchesAnyPrefix(objectValue, rule.corroboratePrefixes);
      const isConflicting = matchesAnyPrefix(objectValue, rule.conflictPrefixes);
      return {
        id: String(f.id || ''),
        objectValue,
        distanceMeters: Math.round(dist),
        alignedDirection: Number.isFinite(Number(f.aligned_direction)) ? Math.round(Number(f.aligned_direction)) : null,
        firstSeenAtMs,
        lastSeenAtMs,
        lastSeenDate: formatDateIso(lastSeenAtMs),
        isPostReport: repMs > 0 && lastSeenAtMs >= repMs,
        isCorroborating,
        isConflicting,
      };
    })
    .filter(Boolean)
    .sort((a, b) => {
      if (b.isPostReport !== a.isPostReport) return Number(b.isPostReport) - Number(a.isPostReport);
      if (b.lastSeenAtMs !== a.lastSeenAtMs) return b.lastSeenAtMs - a.lastSeenAtMs;
      return a.distanceMeters - b.distanceMeters;
    });

  const corroboratingSigns = normalizedFeatures.filter((f) => f.isCorroborating);
  const conflictingSigns = normalizedFeatures.filter((f) => f.isConflicting);

  const normalizedImages = (Array.isArray(images) ? images : [])
    .map((img) => {
      const coords = img?.geometry?.coordinates;
      if (!Array.isArray(coords) || coords.length < 2) return null;
      const iLng = Number(coords[0]);
      const iLat = Number(coords[1]);
      if (!Number.isFinite(iLat) || !Number.isFinite(iLng)) return null;
      const dist = haversineMeters(lat, lng, iLat, iLng);
      if (dist > maxDist + 15) return null;
      const capturedAtMs = parseMapillaryTimestampMs(img.captured_at);
      const compassAngle = Number.isFinite(Number(img.compass_angle)) ? Number(img.compass_angle) : null;
      const isPano = Boolean(img.is_pano);
      const facingTarget = isImageFacingTarget(iLat, iLng, compassAngle, lat, lng, isPano);
      const relationToReport =
        repMs <= 0 || capturedAtMs <= 0
          ? 'unknown'
          : capturedAtMs >= repMs
            ? 'post_report'
            : 'pre_report';
      const deltaDays =
        repMs > 0 && capturedAtMs > 0 ? Math.round((capturedAtMs - repMs) / DAY_MS) : null;
      const id = String(img.id || '');
      return {
        id,
        capturedAtMs,
        capturedDate: formatDateIso(capturedAtMs),
        distanceMeters: Math.round(dist),
        compassAngle: compassAngle !== null ? Math.round(compassAngle) : null,
        isPano,
        facingTarget,
        relationToReport,
        deltaDaysFromReport: deltaDays,
        thumbUrl: String(img.thumb_1024_url || img.thumb_256_url || ''),
        viewerUrl: id ? `https://www.mapillary.com/app/?pKey=${encodeURIComponent(id)}` : 'https://www.mapillary.com/app/',
      };
    })
    .filter(Boolean)
    .sort((a, b) => {
      const aPost = a.relationToReport === 'post_report' ? 1 : 0;
      const bPost = b.relationToReport === 'post_report' ? 1 : 0;
      if (bPost !== aPost) return bPost - aPost;
      if (b.facingTarget !== a.facingTarget) return Number(b.facingTarget) - Number(a.facingTarget);
      if (b.capturedAtMs !== a.capturedAtMs) return b.capturedAtMs - a.capturedAtMs;
      return a.distanceMeters - b.distanceMeters;
    });

  const newestImage = normalizedImages.reduce(
    (best, cur) => (cur.capturedAtMs > (best?.capturedAtMs || 0) ? cur : best),
    null,
  );
  const newestImageMs = newestImage?.capturedAtMs || 0;
  const hasPostReportImage = repMs > 0 && newestImageMs >= repMs;
  const postReportConflict = conflictingSigns.find((f) => f.isPostReport);

  let verdict = 'no_coverage';
  let confidence = 'none';
  let headline = 'Sin cobertura Mapillary cercana';
  let explanation = `No se encontraron imágenes ni carteles detectados por Mapillary dentro de ${maxDist} m.`;
  let recommendedAction = 'validar_en_campo_o_votos';

  if (postReportConflict) {
    verdict = 'conflict_post_report';
    confidence = 'medium';
    headline = 'Señal opuesta detectada después del reporte';
    explanation = `Mapillary detectó "${postReportConflict.objectValue}" a ${postReportConflict.distanceMeters} m el ${postReportConflict.lastSeenDate} (posterior al reporte). Revisá la foto antes de decidir.`;
    recommendedAction = 'revisar_foto_posterior';
  } else if (corroboratingSigns.length > 0) {
    const topSign = corroboratingSigns[0];
    const recentWindowMs = 180 * DAY_MS;
    const isFresh = repMs <= 0 ? true : topSign.lastSeenAtMs >= repMs - recentWindowMs;
    verdict = 'corroborated';
    confidence = isFresh && topSign.distanceMeters <= 35 ? 'high' : 'medium';
    headline = topSign.isPostReport
      ? 'Corroborado con detección posterior al reporte'
      : 'Corroborado con cartel detectado en Mapillary';
    explanation = `Se detectó "${topSign.objectValue}" a ${topSign.distanceMeters} m (última vez visto: ${topSign.lastSeenDate || 'sin fecha'}).`;
    recommendedAction = 'mantener_o_aprobar';
  } else if (hasPostReportImage) {
    verdict = 'manual_review_post_report';
    confidence = 'medium';
    headline = 'Hay foto posterior al reporte — revisar visualmente';
    explanation = `Sin detección automática coincidente, pero existe imagen del ${newestImage.capturedDate} (posterior al reporte). Podés confirmar o desestimar mirando la foto.`;
    recommendedAction = 'revisar_foto_posterior';
  } else if (normalizedImages.length > 0) {
    verdict = 'stale_imagery_do_not_reject';
    confidence = 'low';
    headline = 'Solo fotos anteriores al reporte — NO rechazar automáticamente';
    explanation = `La foto más reciente es del ${newestImage?.capturedDate || 'fecha desconocida'}, anterior al reporte (${formatDateIso(repMs) || 'sin fecha'}). El cartel pudo haberse colocado después.`;
    recommendedAction = 'no_rechazar_esperar_votos';
  }

  return {
    verdict,
    confidence,
    canAutoReject: false,
    headline,
    explanation,
    recommendedAction,
    category,
    categoryLabel: rule.label,
    reportDate: formatDateIso(repMs),
    newestImageDate: formatDateIso(newestImageMs),
    hasPostReportImage,
    radiusMeters: maxDist,
    totalImagesFound: normalizedImages.length,
    matchingSignsCount: corroboratingSigns.length,
    conflictingSignsCount: conflictingSigns.length,
    matchingSigns: corroboratingSigns.slice(0, 5),
    conflictingSigns: conflictingSigns.slice(0, 3),
    images: normalizedImages.slice(0, 3),
    attribution: MAPILLARY_ATTRIBUTION,
  };
}

async function fetchJsonWithTimeout(url, headers, fetchImpl) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), FETCH_TIMEOUT_MS);
  try {
    const resp = await fetchImpl(url, { headers, signal: ctrl.signal });
    if (resp.status === 429 || resp.status >= 500) {
      const retryAfterSec = Number(resp.headers?.get?.('retry-after')) || 60;
      circuitBreakerUntilMs = Date.now() + Math.min(300, Math.max(15, retryAfterSec)) * 1000;
    }
    if (!resp.ok) {
      throw new Error(`Mapillary HTTP ${resp.status}`);
    }
    return await resp.json();
  } finally {
    clearTimeout(timer);
  }
}

/**
 * Fetches Mapillary API v4 features & street images for a parking report with
 * server-side LRU cache, in-flight coalescing, and asymmetric date evaluation.
 */
export async function validateParkingReportWithMapillary({
  lat,
  lng,
  category = 'other',
  reportedAtMs = 0,
  radiusMeters = 45,
  token = process.env.MAPILLARY_ACCESS_TOKEN || '',
  fetchImpl = globalThis.fetch,
  bypassCache = false,
}) {
  const latNum = Number(lat);
  const lngNum = Number(lng);
  if (!Number.isFinite(latNum) || !Number.isFinite(lngNum) || Math.abs(latNum) > 90 || Math.abs(lngNum) > 180) {
    return { ok: false, error: 'INVALID_COORDS', message: 'Coordenadas inválidas.' };
  }
  const cleanToken = String(token || '').trim();
  if (!cleanToken) {
    return {
      ok: false,
      error: 'MAPILLARY_TOKEN_MISSING',
      message: 'Falta configurar MAPILLARY_ACCESS_TOKEN en el servidor.',
      attribution: MAPILLARY_ATTRIBUTION,
    };
  }

  const clampedRadius = Math.max(15, Math.min(120, Number(radiusMeters) || 45));
  const safeCategory = PARKING_CATEGORY_RULES[category] ? category : 'other';
  const cacheKey = `pk:${latNum.toFixed(4)}:${lngNum.toFixed(4)}:${safeCategory}:${clampedRadius}`;

  let rawData = bypassCache ? null : lruGet(cacheKey);
  let fromCache = Boolean(rawData);

  if (!rawData) {
    if (Date.now() < circuitBreakerUntilMs) {
      return {
        ok: false,
        error: 'MAPILLARY_BACKOFF',
        message: 'Mapillary temporalmente en pausa por límite de tasa; reintentá en unos segundos.',
        attribution: MAPILLARY_ATTRIBUTION,
      };
    }

    let pending = inFlightLookups.get(cacheKey);
    if (!pending) {
      const rule = PARKING_CATEGORY_RULES[safeCategory];
      const bbox = buildBboxForRadius(latNum, lngNum, clampedRadius);
      const imageBbox = buildBboxForRadius(latNum, lngNum, clampedRadius + 15);
      const headers = {
        Authorization: `Bearer ${cleanToken}`,
        Accept: 'application/json',
        'User-Agent': 'baquia-estacionar-moderation/1.0',
      };

      const featParams = new URLSearchParams({
        fields: 'id,object_value,aligned_direction,first_seen_at,last_seen_at,geometry',
        bbox,
        object_values: rule.objectValues.join(','),
        limit: '50',
      });
      const imgParams = new URLSearchParams({
        fields: 'id,captured_at,compass_angle,is_pano,thumb_1024_url,thumb_256_url,geometry',
        bbox: imageBbox,
        limit: '60',
      });

      const featUrl = `https://graph.mapillary.com/map_features?${featParams.toString()}`;
      const imgUrl = `https://graph.mapillary.com/images?${imgParams.toString()}`;

      pending = (async () => {
        const [featRes, imgRes] = await Promise.allSettled([
          fetchJsonWithTimeout(featUrl, headers, fetchImpl),
          fetchJsonWithTimeout(imgUrl, headers, fetchImpl),
        ]);
        if (featRes.status === 'rejected' && imgRes.status === 'rejected') {
          throw featRes.reason || imgRes.reason || new Error('Mapillary lookup failed');
        }
        const features = featRes.status === 'fulfilled' && Array.isArray(featRes.value?.data) ? featRes.value.data : [];
        const images = imgRes.status === 'fulfilled' && Array.isArray(imgRes.value?.data) ? imgRes.value.data : [];
        const fetched = {
          features,
          images,
          partialError:
            featRes.status === 'rejected'
              ? 'features_unavailable'
              : imgRes.status === 'rejected'
                ? 'images_unavailable'
                : null,
          fetchedAtMs: Date.now(),
        };
        const ttl = features.length > 0 || images.length > 0 ? CACHE_TTL_HIT_MS : CACHE_TTL_EMPTY_MS;
        lruSet(cacheKey, fetched, ttl);
        return fetched;
      })().finally(() => {
        inFlightLookups.delete(cacheKey);
      });

      inFlightLookups.set(cacheKey, pending);
    }

    try {
      rawData = await pending;
    } catch (err) {
      return {
        ok: false,
        error: 'MAPILLARY_UPSTREAM_ERROR',
        message: err instanceof Error ? err.message : 'No se pudo consultar Mapillary.',
        attribution: MAPILLARY_ATTRIBUTION,
      };
    }
  }

  const evaluation = evaluateParkingMapillaryEvidence({
    lat: latNum,
    lng: lngNum,
    category: safeCategory,
    reportedAtMs,
    radiusMeters: clampedRadius,
    features: rawData.features,
    images: rawData.images,
  });

  return {
    ok: true,
    cached: fromCache,
    partialError: rawData.partialError || null,
    checkedAtMs: rawData.fetchedAtMs || Date.now(),
    ...evaluation,
  };
}
