import compression from 'compression';
import crypto from 'node:crypto';
import express from 'express';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { validateParkingReportWithMapillary } from './server/mapillaryValidator.mjs';
import { createMobileAuthBridge } from './server/mobileAuthBridge.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DIST_DIR = path.join(__dirname, 'dist');
const PORT = Number(process.env.PORT) || 8080;
const HOST = process.env.K_SERVICE ? '0.0.0.0' : '127.0.0.1';

let firebaseCfg = {};
try {
  const cfgPath = path.join(__dirname, 'firebase-applet-config.json');
  if (fs.existsSync(cfgPath)) {
    firebaseCfg = JSON.parse(fs.readFileSync(cfgPath, 'utf8'));
  }
} catch {
  firebaseCfg = {};
}

const FIRESTORE_PROJECT_ID = firebaseCfg.projectId || process.env.GOOGLE_CLOUD_PROJECT || '';
const FIRESTORE_DATABASE_ID = firebaseCfg.firestoreDatabaseId || '(default)';
const FIRESTORE_DOC_BASE = FIRESTORE_PROJECT_ID
  ? `https://firestore.googleapis.com/v1/projects/${encodeURIComponent(FIRESTORE_PROJECT_ID)}/databases/${encodeURIComponent(FIRESTORE_DATABASE_ID)}/documents`
  : '';

const ADMIN_EMAILS = new Set(
  String(process.env.ADMIN_EMAILS || 'tomasvullo@gmail.com')
    .split(',')
    .map((s) => s.trim().toLowerCase())
    .filter(Boolean),
);

const mobileAuthBridge = createMobileAuthBridge();

function getClientIp(req) {
  return String(req.headers['x-forwarded-for'] || req.socket?.remoteAddress || 'unknown')
    .split(',')[0]
    .trim();
}

const adminRateBuckets = new Map();
function rateLimitAdmin(req, res, next) {
  const ip = getClientIp(req);
  const now = Date.now();
  const windowMs = 60 * 1000;
  const maxReqs = 30;
  let bucket = adminRateBuckets.get(ip);
  if (!bucket || now > bucket.resetAtMs) {
    bucket = { count: 0, resetAtMs: now + windowMs };
    adminRateBuckets.set(ip, bucket);
    if (adminRateBuckets.size > 1000) {
      for (const [k, v] of adminRateBuckets) {
        if (now > v.resetAtMs) adminRateBuckets.delete(k);
      }
    }
  }
  bucket.count += 1;
  if (bucket.count > maxReqs) {
    res.setHeader('Retry-After', String(Math.max(1, Math.ceil((bucket.resetAtMs - now) / 1000))));
    return res.status(429).json({ error: 'RATE_LIMITED', message: 'Demasiadas solicitudes de moderación.' });
  }
  return next();
}

const verifiedTokenCache = new Map();
const VERIFIED_TOKEN_TTL_MS = 5 * 60 * 1000;

async function verifyFirebaseUser(req) {
  const authHeader = String(req.header('authorization') || '');
  const idToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
  const apiKey = firebaseCfg.apiKey || process.env.FIREBASE_API_KEY || '';
  if (!idToken || !apiKey) return { ok: false };

  const tokenHash = crypto.createHash('sha256').update(idToken).digest('hex');
  const now = Date.now();
  const cached = verifiedTokenCache.get(tokenHash);
  if (cached && cached.expiresAtMs > now) {
    return { ok: true, ...cached.user, idToken };
  }

  try {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 7000);
    const resp = await fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ idToken }),
        signal: ctrl.signal,
      },
    );
    clearTimeout(timer);
    if (!resp.ok) return { ok: false };
    const data = await resp.json();
    const user = Array.isArray(data?.users) ? data.users[0] : null;
    const uid = String(user?.localId || '').trim();
    const email = String(user?.email || '').trim().toLowerCase();
    const displayName = String(user?.displayName || '').trim();
    if (uid && user?.emailVerified) {
      const verified = { uid, email, displayName };
      if (verifiedTokenCache.size >= 500) {
        const oldest = verifiedTokenCache.keys().next().value;
        if (oldest) verifiedTokenCache.delete(oldest);
      }
      verifiedTokenCache.set(tokenHash, {
        user: verified,
        expiresAtMs: now + VERIFIED_TOKEN_TTL_MS,
      });
      return { ok: true, ...verified, idToken };
    }
  } catch {
    return { ok: false };
  }
  return { ok: false };
}

async function verifyAdminRequest(req) {
  const adminKeyEnv = String(process.env.ADMIN_API_KEY || '').trim();
  const headerKey = String(req.header('x-admin-key') || '').trim();
  if (adminKeyEnv && headerKey && adminKeyEnv.length === headerKey.length) {
    try {
      if (crypto.timingSafeEqual(Buffer.from(adminKeyEnv), Buffer.from(headerKey))) {
        return { ok: true, actor: 'admin-key' };
      }
    } catch {
      // Fall through to Firebase ID token verification
    }
  }

  const verified = await verifyFirebaseUser(req);
  if (verified.ok && verified.email && ADMIN_EMAILS.has(verified.email)) {
    return { ok: true, actor: verified.email };
  }
  return { ok: false };
}

let cachedServiceToken = { token: '', expiresAtMs: 0 };
async function getCloudRunAccessToken() {
  if (cachedServiceToken.token && Date.now() < cachedServiceToken.expiresAtMs - 60_000) {
    return cachedServiceToken.token;
  }
  try {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 4000);
    const resp = await fetch(
      'http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token',
      {
        headers: { 'Metadata-Flavor': 'Google' },
        signal: ctrl.signal,
      },
    );
    clearTimeout(timer);
    if (!resp.ok) return '';
    const data = await resp.json();
    const token = String(data?.access_token || '');
    const expiresIn = Number(data?.expires_in) || 300;
    if (token) {
      cachedServiceToken = { token, expiresAtMs: Date.now() + expiresIn * 1000 };
    }
    return token;
  } catch {
    return '';
  }
}

// Compute strong content-hash ETag for PMTiles archive once at startup so pmtiles client & CacheStorage validate cleanly
function computeStrongFileEtag(filePath) {
  try {
    if (!fs.existsSync(filePath)) return null;
    const hash = crypto.createHash('sha256').update(fs.readFileSync(filePath)).digest('hex').slice(0, 20);
    return `"${hash}"`;
  } catch {
    return null;
  }
}

const PMTILES_PATH = path.join(DIST_DIR, 'data', 'caba_estacionamiento.pmtiles');
const PMTILES_ETAG = computeStrongFileEtag(PMTILES_PATH);

const MIME_BY_EXT = {
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.json': 'application/json; charset=utf-8',
  '.webmanifest': 'application/manifest+json; charset=utf-8',
};

const app = express();
app.disable('x-powered-by');
app.use('/api', express.json({ limit: '64kb' }));

const CSP_HEADER = [
  "default-src 'self'",
  "script-src 'self' https://apis.google.com https://www.gstatic.com",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob: https://tiles.openfreemap.org https://*.googleusercontent.com https://*.fbcdn.net",
  "font-src 'self' data: https://tiles.openfreemap.org",
  "worker-src 'self' blob:",
  "child-src 'self' blob:",
  "connect-src 'self' data: blob: https://tiles.openfreemap.org https://nominatim.openstreetmap.org https://router.project-osrm.org https://valhalla1.openstreetmap.de https://*.googleapis.com https://*.firebaseapp.com https://*.firebaseio.com wss://*.firebaseio.com",
  "frame-src 'self' https://booming-nimbus-45v9p.firebaseapp.com https://accounts.google.com",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "frame-ancestors 'self'",
].join('; ');

// HTTP security headers + expose Date, ETag & Range headers for official ART time sync and PMTiles
app.use((_req, res, next) => {
  res.setHeader('Content-Security-Policy', CSP_HEADER);
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'SAMEORIGIN');
  res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
  res.setHeader('Permissions-Policy', 'geolocation=(self), camera=(), microphone=(), payment=(), usb=()');
  res.setHeader('Cross-Origin-Opener-Policy', 'same-origin-allow-popups');
  if (process.env.K_SERVICE) {
    res.setHeader('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
  }
  res.setHeader('Access-Control-Expose-Headers', 'Date, ETag, Accept-Ranges, Content-Range, Content-Length');
  next();
});

// Serve build-time pre-compressed .br (Brotli-11) or .gz (Gzip-9) static files directly with 0 runtime CPU cost
app.use((req, res, next) => {
  if ((req.method !== 'GET' && req.method !== 'HEAD') || req.path.startsWith('/api/') || req.path.endsWith('.pmtiles')) {
    return next();
  }
  const relPath = req.path === '/' ? '/index.html' : req.path;
  const ext = path.extname(relPath).toLowerCase();
  const mime = MIME_BY_EXT[ext];
  if (!mime) return next();

  const resolved = path.resolve(DIST_DIR, `.${relPath}`);
  if (!resolved.startsWith(DIST_DIR + path.sep)) return next();

  const ae = String(req.headers['accept-encoding'] || '');
  let chosenPath = null;
  let encoding = null;
  if (ae.includes('br') && fs.existsSync(`${resolved}.br`)) {
    chosenPath = `${resolved}.br`;
    encoding = 'br';
  } else if (ae.includes('gzip') && fs.existsSync(`${resolved}.gz`)) {
    chosenPath = `${resolved}.gz`;
    encoding = 'gzip';
  }
  if (!chosenPath || !encoding) return next();

  res.setHeader('Content-Encoding', encoding);
  res.setHeader('Vary', 'Accept-Encoding');
  res.setHeader('Content-Type', mime);
  if (relPath.startsWith('/assets/')) {
    res.setHeader('Cache-Control', 'public, max-age=31536000, immutable');
  } else if (relPath === '/sw.js' || relPath === '/index.html') {
    res.setHeader('Cache-Control', 'no-cache, must-revalidate');
  } else if (relPath.startsWith('/data/')) {
    res.setHeader('Cache-Control', 'public, max-age=3600');
  } else {
    res.setHeader('Cache-Control', 'public, max-age=3600');
  }
  res.sendFile(chosenPath);
});

// Fallback dynamic compression for API JSON & non-precompressed responses (never .pmtiles)
app.use(
  compression({
    filter: (req, res) => {
      if (req.path.endsWith('.pmtiles')) return false;
      return compression.filter(req, res);
    },
  }),
);

// Official server time endpoint (anchored to monotonic clock on client)
app.get('/api/time', (_req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  res.json({
    serverTimeMs: Date.now(),
    timezone: 'America/Argentina/Buenos_Aires',
  });
});

app.get('/api/health', (_req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  res.json({ ok: true, serverTimeMs: Date.now() });
});

// One-time 6-character link code bridge so Flutter Android can link a verified Google account via baquiaparking://auth
app.post('/api/auth/mobile-code', async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  const ip = getClientIp(req);
  const ipRl = mobileAuthBridge.checkRateLimit(`mobile_code_ip:${ip}`, 15, 10 * 60 * 1000);
  if (!ipRl.ok) {
    res.setHeader('Retry-After', String(ipRl.retryAfterSec));
    return res.status(429).json({ error: 'Demasiados intentos. Esperá unos minutos.' });
  }

  const authUser = await verifyFirebaseUser(req);
  if (!authUser.ok) {
    return res.status(401).json({
      code: 'AUTH_REQUIRED',
      error: 'Iniciá sesión con Google primero para vincular la app Android.',
    });
  }

  const uidRl = mobileAuthBridge.checkRateLimit(`mobile_code_uid:${authUser.uid}`, 10, 60 * 60 * 1000);
  if (!uidRl.ok) {
    res.setHeader('Retry-After', String(uidRl.retryAfterSec));
    return res.status(429).json({
      error: 'Demasiados códigos generados en la última hora. Intentá más tarde.',
    });
  }

  const rawRefresh = typeof req.body?.refreshToken === 'string' ? req.body.refreshToken : '';
  const issued = mobileAuthBridge.issueCode({
    uid: authUser.uid,
    email: authUser.email,
    displayName: authUser.displayName,
    idToken: authUser.idToken,
    refreshToken: rawRefresh,
  });
  return res.json(issued);
});

app.post('/api/auth/exchange-code', (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  const ip = getClientIp(req);
  const ipRl = mobileAuthBridge.checkRateLimit(`exchange_code_ip:${ip}`, 15, 10 * 60 * 1000);
  if (!ipRl.ok) {
    res.setHeader('Retry-After', String(ipRl.retryAfterSec));
    return res.status(429).json({ error: 'Demasiados intentos. Esperá unos minutos.' });
  }

  const result = mobileAuthBridge.consumeCode(req.body?.code);
  if (!result.ok) {
    if (result.reason === 'BAD_FORMAT') {
      return res.status(400).json({ error: 'Ingresá un código de vinculación de 6 caracteres.' });
    }
    return res.status(401).json({
      code: 'INVALID_CODE',
      error: 'El código es inválido o expiró (dura 5 minutos). Generá uno nuevo desde la Web.',
    });
  }

  return res.json(result.session);
});

app.post('/api/auth/refresh', async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  const ip = getClientIp(req);
  const ipRl = mobileAuthBridge.checkRateLimit(`refresh_ip:${ip}`, 30, 10 * 60 * 1000);
  if (!ipRl.ok) {
    res.setHeader('Retry-After', String(ipRl.retryAfterSec));
    return res.status(429).json({ error: 'Demasiados intentos de renovación.' });
  }

  const refreshToken = String(req.body?.refreshToken || '').trim();
  const apiKey = firebaseCfg.apiKey || process.env.FIREBASE_API_KEY || '';
  if (!refreshToken || refreshToken.length > 2048 || !apiKey) {
    return res.status(400).json({ code: 'INVALID_REFRESH_TOKEN', error: 'Token de renovación inválido.' });
  }

  try {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 7000);
    const resp = await fetch(
      `https://securetoken.googleapis.com/v1/token?key=${encodeURIComponent(apiKey)}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: `grant_type=refresh_token&refresh_token=${encodeURIComponent(refreshToken)}`,
        signal: ctrl.signal,
      },
    );
    clearTimeout(timer);
    const data = await resp.json().catch(() => ({}));
    if (!resp.ok || !data?.id_token) {
      return res.status(401).json({
        code: 'REFRESH_FAILED',
        error: 'Tu sesión venció. Volvé a iniciar sesión con Google.',
      });
    }
    const expiresInSec = Math.max(60, Number(data.expires_in) || 3600);
    return res.json({
      uid: String(data.user_id || '').trim(),
      idToken: String(data.id_token),
      refreshToken: String(data.refresh_token || refreshToken),
      expiresAtMs: Date.now() + Math.max(60, expiresInSec - 300) * 1000,
    });
  } catch {
    return res.status(502).json({
      code: 'REFRESH_UNAVAILABLE',
      error: 'No se pudo renovar la sesión en este momento.',
    });
  }
});

// Cached CABA weather snapshot (Open-Meteo, no API key) for flood/storm & tree branch warnings
let climaCache = { data: null, expiresAtMs: 0 };
app.get('/api/clima', async (_req, res) => {
  res.setHeader('Cache-Control', 'public, max-age=300');
  const now = Date.now();
  if (climaCache.data && now < climaCache.expiresAtMs) {
    return res.json(climaCache.data);
  }
  try {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 5000);
    const url =
      'https://api.open-meteo.com/v1/forecast?latitude=-34.6037&longitude=-58.3816' +
      '&current=precipitation,rain,weather_code,wind_speed_10m,wind_gusts_10m' +
      '&hourly=precipitation,wind_gusts_10m&forecast_hours=6&timezone=America%2FArgentina%2FBuenos_Aires';
    const resp = await fetch(url, { signal: ctrl.signal });
    clearTimeout(timer);
    if (!resp.ok) throw new Error(`Open-Meteo HTTP ${resp.status}`);
    const raw = await resp.json();
    const cur = raw?.current || {};
    const hourlyPrecip = Array.isArray(raw?.hourly?.precipitation) ? raw.hourly.precipitation : [];
    const hourlyGusts = Array.isArray(raw?.hourly?.wind_gusts_10m) ? raw.hourly.wind_gusts_10m : [];
    const rainMm = Number(cur.precipitation ?? cur.rain ?? 0) || 0;
    const maxRain6h = Math.max(rainMm, ...hourlyPrecip.map((v) => Number(v) || 0));
    const windKmh = Number(cur.wind_speed_10m ?? 0) || 0;
    const gustKmh = Math.max(Number(cur.wind_gusts_10m ?? 0) || 0, ...hourlyGusts.map((v) => Number(v) || 0));
    const weatherCode = Number(cur.weather_code ?? 0) || 0;
    const stormActive = weatherCode >= 95 || maxRain6h >= 5;
    const rainAlert = rainMm >= 1.5 || maxRain6h >= 3.5 || stormActive;
    const windAlert = gustKmh >= 45 || stormActive;
    const payload = {
      ok: true,
      fetchedAtMs: now,
      rainMm: Number(rainMm.toFixed(1)),
      maxRain6h: Number(maxRain6h.toFixed(1)),
      windKmh: Math.round(windKmh),
      gustKmh: Math.round(gustKmh),
      weatherCode,
      rainAlert,
      windAlert,
      stormActive,
      source: 'Open-Meteo CABA',
    };
    climaCache = { data: payload, expiresAtMs: now + 15 * 60_000 };
    return res.json(payload);
  } catch {
    return res.json({
      ok: false,
      fetchedAtMs: now,
      rainMm: 0,
      maxRain6h: 0,
      windKmh: 0,
      gustKmh: 0,
      weatherCode: 0,
      rainAlert: false,
      windAlert: false,
      stormActive: false,
      source: 'offline',
    });
  }
});

// Optional live GCBA traffic closures proxy (uses credentials when configured; degrades cleanly to offline OSM layer)
let cortesCache = { data: null, expiresAtMs: 0 };
app.get('/api/cortes', async (_req, res) => {
  res.setHeader('Cache-Control', 'public, max-age=180');
  const now = Date.now();
  if (cortesCache.data && now < cortesCache.expiresAtMs) {
    return res.json(cortesCache.data);
  }
  const clientId = String(process.env.GCBA_TRANSPORTE_CLIENT_ID || '').trim();
  const clientSecret = String(process.env.GCBA_TRANSPORTE_CLIENT_SECRET || '').trim();
  if (!clientId || !clientSecret) {
    return res.json({ live: false, fetchedAtMs: now, features: [], note: 'Modo offline OSM (sin credenciales API Transporte GCBA)' });
  }
  try {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 6000);
    const url = `https://apitransporte.buenosaires.gob.ar/transito/v1/cortes?client_id=${encodeURIComponent(clientId)}&client_secret=${encodeURIComponent(clientSecret)}`;
    const resp = await fetch(url, { signal: ctrl.signal });
    clearTimeout(timer);
    if (!resp.ok) throw new Error(`GCBA Transporte HTTP ${resp.status}`);
    const raw = await resp.json();
    const rawList = Array.isArray(raw?.features) ? raw.features : Array.isArray(raw) ? raw : [];
    const features = [];
    for (const item of rawList.slice(0, 200)) {
      if (item?.type === 'Feature' && item?.geometry) {
        const p = item.properties || {};
        features.push({
          type: 'Feature',
          geometry: item.geometry,
          properties: {
            id: String(p.id || p.uuid || features.length),
            kind: 'corte_vivo',
            nombre: String(p.calle || p.street || p.nombre || 'Corte de tránsito GCBA'),
            detalle: String(p.descripcion || p.motivo || p.type || 'Corte informado por API Transporte GCBA'),
            horario: String(p.horario || p.fecha_inicio || 'Vigente ahora'),
            src: 'gcba_live',
          },
        });
      }
    }
    const payload = { live: true, fetchedAtMs: now, features };
    cortesCache = { data: payload, expiresAtMs: now + 5 * 60_000 };
    return res.json(payload);
  } catch {
    return res.json({ live: false, fetchedAtMs: now, features: [], note: 'API Transporte GCBA no disponible temporalmente' });
  }
});

// Admin-only back-office report validation using Mapillary API v4 (CC BY-SA 4.0)
app.post('/api/admin/validate-mapillary', rateLimitAdmin, async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  const auth = await verifyAdminRequest(req);
  if (!auth.ok) {
    return res.status(403).json({ ok: false, error: 'FORBIDDEN', message: 'Acceso restringido a administradores.' });
  }
  const { lat, lng, category, reportedAtMs, radiusMeters, bypassCache } = req.body || {};
  const result = await validateParkingReportWithMapillary({
    lat,
    lng,
    category,
    reportedAtMs,
    radiusMeters,
    bypassCache: Boolean(bypassCache),
  });
  if (!result.ok) {
    const status =
      result.error === 'INVALID_COORDS'
        ? 400
        : result.error === 'MAPILLARY_TOKEN_MISSING'
          ? 503
          : result.error === 'MAPILLARY_BACKOFF'
            ? 429
            : 502;
    return res.status(status).json(result);
  }
  return res.json({ ...result, actor: auth.actor });
});

// Admin-only report removal (after manual/Mapillary moderation review)
app.delete('/api/admin/reports/:id', rateLimitAdmin, async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  const auth = await verifyAdminRequest(req);
  if (!auth.ok) {
    return res.status(403).json({ ok: false, error: 'FORBIDDEN', message: 'Acceso restringido a administradores.' });
  }
  const id = String(req.params.id || '').trim();
  if (!/^[A-Za-z0-9_-]{4,80}$/.test(id)) {
    return res.status(400).json({ ok: false, error: 'INVALID_ID', message: 'ID de reporte inválido.' });
  }
  const accessToken = await getCloudRunAccessToken();
  if (!accessToken || !FIRESTORE_DOC_BASE) {
    return res.status(503).json({ ok: false, error: 'SERVICE_UNAVAILABLE', message: 'Token de servicio Firestore no disponible en este entorno.' });
  }
  try {
    const resp = await fetch(`${FIRESTORE_DOC_BASE}/signReports/${encodeURIComponent(id)}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    if (!resp.ok && resp.status !== 404) {
      throw new Error(`Firestore DELETE HTTP ${resp.status}`);
    }
    return res.json({ ok: true, id, actor: auth.actor });
  } catch (err) {
    console.warn('Admin signReport delete failed:', err?.message || err);
    return res.status(502).json({ ok: false, error: 'FIRESTORE_ERROR', message: 'No se pudo eliminar el reporte.' });
  }
});

app.get('/favicon.ico', (_req, res) => {
  res.setHeader('Cache-Control', 'public, max-age=604800');
  res.status(204).end();
});

// Privacy policy page (Web PWA + Android app ar.com.hqsolutions.estacionar)
app.get('/privacy', (_req, res) => {
  res.setHeader('Cache-Control', 'public, max-age=86400');
  res.type('html').send(`<!doctype html>
<html lang="es-AR">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>Política de Privacidad · Baquía Estacionar</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; max-width: 740px; margin: 2rem auto; padding: 0 1rem; line-height: 1.6; color: #0f172a; }
    h1 { font-size: 1.5rem; margin-bottom: 0.25rem; }
    h2 { font-size: 1.1rem; margin-top: 1.5rem; }
    .meta { color: #475569; font-size: 0.9rem; margin-top: 0; }
    a { color: #2563eb; }
  </style>
</head>
<body>
  <h1>Política de Privacidad · Baquía Estacionar</h1>
  <p class="meta">Aplica a la Web PWA y a la app Android <code>ar.com.hqsolutions.estacionar</code> (HQ Solutions SRL) · Última actualización: diciembre 2026.</p>
  <h2>1. Ubicación (solo en primer plano)</h2>
  <p>La ubicación GPS se utiliza únicamente en primer plano y bajo demanda del usuario para centrar el mapa en CABA e identificar la cuadra donde estacionaste. La app Android no solicita ni utiliza ubicación pasiva en segundo plano (<code>ACCESS_BACKGROUND_LOCATION</code>). La posición de tu estacionamiento se guarda de forma local en tu dispositivo y solo se sincroniza en la nube si iniciás sesión voluntariamente con Google.</p>
  <h2>2. Recordatorios y permisos Android</h2>
  <p>Si activás un recordatorio al pulsar "Estacioné acá", la app Android puede solicitar permiso de notificaciones (<code>POST_NOTIFICATIONS</code>) y, de forma opcional, alarmas exactas (<code>SCHEDULE_EXACT_ALARM</code>) para avisarte antes de un cambio de regla o vencimiento de Blinkay. No se solicitan exenciones de optimización de batería ni permisos invasivos.</p>
  <h2>3. Cuenta Google, reportes comunitarios y eliminación de datos</h2>
  <p>El inicio de sesión con Google (Firebase Auth) es 100 % opcional y solo se solicita si querés sincronizar tu estacionamiento en la nube, consultar/publicar reportes comunitarios de carteles o votar reportes de otros conductores. En los reportes públicos únicamente se muestra tu primer nombre o alias visible (nunca tu correo electrónico). Podés eliminar tus reportes propios y tu sesión activa directamente desde la app en cualquier momento, o solicitar la eliminación completa de tu cuenta escribiendo a <a href="mailto:tomasvullo@gmail.com">tomasvullo@gmail.com</a>.</p>
  <h2>4. Datos oficiales, atribuciones y exención</h2>
  <p>La normativa y las capas de CABA se construyen a partir de datos abiertos del Gobierno de la Ciudad Autónoma de Buenos Aires (GCBA · Ley 2.148), cartografía de OpenStreetMap (ODbL) / OpenFreeMap y señales callejeras de Mapillary (<a href="https://www.mapillary.com" target="_blank" rel="noopener noreferrer">Mapillary · CC BY-SA 4.0</a>). La información tiene carácter estrictamente orientativo y no garantiza exactitud del 100 %: verificá siempre la señalización vigente en la calle y consultá los <a href="/terms">Términos de Uso y Exención de Responsabilidad</a>.</p>
  <p><a href="/terms">Ver Términos y Exención Legal</a> · <a href="/">← Volver al mapa</a></p>
</body>
</html>`);
});

// Terms of Use & Legal Disclaimer page (Web PWA + Android app ar.com.hqsolutions.estacionar)
app.get('/terms', (_req, res) => {
  res.setHeader('Cache-Control', 'public, max-age=86400');
  res.type('html').send(`<!doctype html>
<html lang="es-AR">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>Términos de Uso y Exención de Responsabilidad · Baquía Estacionar</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; max-width: 740px; margin: 2rem auto; padding: 0 1rem; line-height: 1.6; color: #0f172a; }
    h1 { font-size: 1.5rem; margin-bottom: 0.25rem; }
    h2 { font-size: 1.1rem; margin-top: 1.5rem; }
    .meta { color: #475569; font-size: 0.9rem; margin-top: 0; }
    .box { background: #fef3c7; border: 1px solid #f59e0b; border-radius: 10px; padding: 0.85rem 1rem; margin: 1rem 0; }
    a { color: #2563eb; }
  </style>
</head>
<body>
  <h1>Términos de Uso y Exención de Responsabilidad · Baquía Estacionar</h1>
  <p class="meta">Aplica a la Web PWA y a la app Android <code>ar.com.hqsolutions.estacionar</code> (HQ Solutions SRL) · Última actualización: enero 2027.</p>
  <div class="box">
    <strong>Aviso importante:</strong> el mapa, las reglas horarias, los cálculos estimados de Blinkay, las capas urbanas y los reportes comunitarios tienen <strong>carácter estrictamente orientativo y no son 100 % certeros</strong>. Verificá siempre la cartelería vial y las condiciones físicas en el lugar antes de estacionar.
  </div>
  <h2>1. Prevalencia de la señalización física y normativa oficial</h2>
  <p>La información se elabora combinando datos públicos abiertos del GCBA (Ley 2.148), OpenStreetMap, Mapillary y aportes comunitarios, los cuales pueden contener errores, desactualizaciones, cambios recientes de sentido o señalización, obras viales, operativos policiales/eventos, cordones amarillos recién pintados, reservas domiciliarias o entradas de garaje no relevadas. <strong>En todos los casos prevalecen la cartelería vial física en la cuadra, las indicaciones de agentes de tránsito y la normativa oficial vigente.</strong></p>
  <h2>2. Limitación de responsabilidad</h2>
  <p>El uso de Baquía Estacionar es bajo exclusiva responsabilidad de la persona conductora. <strong>Baquía Estacionar y HQ Solutions SRL no se hacen responsables</strong>, en la máxima medida permitida por la legislación aplicable, por actas de infracción, multas, acarreos o remociones de vehículos, daños o siniestros, diferencias de tarifación o cobro en Blinkay, ni por decisiones tomadas confiando únicamente en la información mostrada en la aplicación.</p>
  <h2>3. Recordatorios, alarmas y conectividad</h2>
  <p>Las alarmas y notificaciones locales son una ayuda complementaria y pueden verse demoradas o restringidas por modos de ahorro de batería del sistema operativo (Doze), permisos revocados, modo No Molestar, reinicios del equipo o falta de conectividad. No dependas exclusivamente de una notificación del teléfono para mover el vehículo o abonar estacionamiento medido.</p>
  <h2>4. Reportes comunitarios y uso responsable</h2>
  <p>Los reportes comunitarios reflejan observaciones de otros usuarios y no constituyen información oficial verificada. No operes la aplicación mientras el vehículo se encuentre en movimiento.</p>
  <h2>5. Ley aplicable, usuarios internacionales y divisibilidad</h2>
  <p>Estos términos se rigen por las leyes de la República Argentina, <strong>sin perjuicio de las normas imperativas de protección al consumidor del país o jurisdicción de residencia del usuario cuando resulten legalmente aplicables</strong>. Todas las limitaciones de responsabilidad rigen en la máxima medida permitida por la legislación aplicable. Si alguna cláusula fuera declarada nula o inaplicable en una jurisdicción específica, las restantes conservarán plena vigencia.</p>
  <h2>6. Privacidad y contacto</h2>
  <p>Consultá el tratamiento de datos en la <a href="/privacy">Política de Privacidad</a>. Para consultas o reclamos de datos, escribí a <a href="mailto:tomasvullo@gmail.com">tomasvullo@gmail.com</a>.</p>
  <h2>English summary · International users</h2>
  <p>Baquía Parking provides strictly informational maps, curb rules, metered estimates, and community reports (not 100% guaranteed). Local on-site road signs and traffic/parking laws of your jurisdiction always prevail. To the fullest extent permitted by applicable law, HQ Solutions SRL is not liable for fines, towing, billing differences, or missed alerts, without limiting non-waivable statutory consumer rights in your country of residence.</p>
  <h2>Resumo em Português · Usuários internacionais</h2>
  <p>O Baquía Estacionar fornece mapas, regras de calçada, estimativas e relatos estritamente orientativos (não 100% garantidos). Placas viárias e leis locais de trânsito sempre prevalecem. Na máxima extensão permitida pela lei aplicável, a HQ Solutions SRL não se responsabiliza por multas, guincho, diferenças de tarifa ou alertas atrasados, sem prejuízo dos direitos irrenunciáveis do consumidor em sua jurisdição.</p>
  <p><a href="/privacy">Política de Privacidad</a> · <a href="/">← Volver al mapa</a></p>
</body>
</html>`);
});

// Serve PMTiles with strong ETag, 7d cache + explicit byte-range support
app.use(
  '/data',
  express.static(path.join(DIST_DIR, 'data'), {
    acceptRanges: true,
    etag: false,
    setHeaders: (res, filePath) => {
      if (filePath.endsWith('.pmtiles')) {
        res.setHeader('Cache-Control', 'public, max-age=604800, stale-while-revalidate=86400');
        res.setHeader('Content-Type', 'application/octet-stream');
        if (PMTILES_ETAG) res.setHeader('ETag', PMTILES_ETAG);
      } else if (filePath.endsWith('.json')) {
        res.setHeader('Cache-Control', 'public, max-age=3600');
      }
    },
  }),
);

// Serve content-hashed Vite bundles as immutable (1 year)
app.use(
  '/assets',
  express.static(path.join(DIST_DIR, 'assets'), {
    immutable: true,
    maxAge: '1y',
  }),
);

// Serve built SPA static assets (sw.js revalidates with 304 support instead of no-store)
app.use(
  express.static(DIST_DIR, {
    index: false,
    maxAge: '1h',
    setHeaders: (res, filePath) => {
      if (filePath.endsWith('sw.js')) {
        res.setHeader('Cache-Control', 'no-cache, must-revalidate');
      }
    },
  }),
);

// Return explicit 404 for unknown API paths or missing static files instead of HTML fallback
app.use('/api', (_req, res) => {
  res.status(404).json({ error: 'NOT_FOUND' });
});

// SPA fallback (always revalidate index.html so clients pick up new hashed bundles immediately)
app.get('/{*splat}', (req, res) => {
  if (path.extname(req.path)) {
    return res.status(404).type('text/plain').send('Not Found');
  }
  res.setHeader('Cache-Control', 'no-cache, must-revalidate');
  return res.sendFile(path.join(DIST_DIR, 'index.html'));
});

app.listen(PORT, HOST, () => {
  console.log(`Baquia Estacionar escuchando en http://localhost:${PORT}`);
});
