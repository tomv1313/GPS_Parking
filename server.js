import compression from 'compression';
import crypto from 'node:crypto';
import express from 'express';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { validateParkingReportWithMapillary } from './server/mapillaryValidator.mjs';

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

const adminRateBuckets = new Map();
function rateLimitAdmin(req, res, next) {
  const ip = String(req.headers['x-forwarded-for'] || req.socket?.remoteAddress || 'unknown')
    .split(',')[0]
    .trim();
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

  const authHeader = String(req.header('authorization') || '');
  const idToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
  const apiKey = firebaseCfg.apiKey || process.env.FIREBASE_API_KEY || '';
  if (!idToken || !apiKey) return { ok: false };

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
    const email = String(user?.email || '').trim().toLowerCase();
    if (user?.emailVerified && email && ADMIN_EMAILS.has(email)) {
      return { ok: true, actor: email };
    }
  } catch {
    return { ok: false };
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
  "connect-src 'self' data: blob: https://tiles.openfreemap.org https://nominatim.openstreetmap.org https://*.googleapis.com https://*.firebaseapp.com https://*.firebaseio.com wss://*.firebaseio.com",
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

// Privacy policy page
app.get('/privacy', (_req, res) => {
  res.setHeader('Cache-Control', 'public, max-age=86400');
  res.type('html').send(`<!doctype html>
<html lang="es-AR">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>Política de Privacidad · Baquía Estacionar</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 720px; margin: 2rem auto; padding: 0 1rem; line-height: 1.6; color: #0f172a; }
    h1 { font-size: 1.5rem; } h2 { font-size: 1.1rem; margin-top: 1.5rem; }
    a { color: #2563eb; }
  </style>
</head>
<body>
  <h1>Política de Privacidad · Baquía Estacionar</h1>
  <p>Última actualización: diciembre 2026.</p>
  <h2>1. Ubicación</h2>
  <p>La ubicación GPS se usa únicamente en el dispositivo para centrar el mapa y ayudarte a identificar la cuadra donde estacionaste. Solo se guarda la posición de tu estacionamiento si decidís pulsar "Guardar dónde estacioné" con tu cuenta iniciada.</p>
  <h2>2. Cuenta y reportes comunitarios</h2>
  <p>El inicio de sesión con Google es opcional y solo se solicita si querés guardar tu ubicación de estacionamiento en la nube, enviar reportes de carteles de tránsito o confirmar reportes de otros conductores. En los reportes públicos únicamente se muestra tu nombre visible (nunca tu correo electrónico).</p>
  <h2>3. Datos oficiales y exención</h2>
  <p>La información de normativa se construye a partir de datos abiertos del GCBA, OpenStreetMap y Mapillary. Verificá siempre la señalización vigente en la calle y confirmá la cuadra antes de abonar en Blinkay.</p>
  <p><a href="/">← Volver al mapa</a></p>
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
