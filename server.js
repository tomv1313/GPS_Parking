import compression from 'compression';
import express from 'express';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DIST_DIR = path.join(__dirname, 'dist');
const PORT = Number(process.env.PORT) || 8080;
const HOST = process.env.K_SERVICE ? '0.0.0.0' : '127.0.0.1';

const app = express();
app.disable('x-powered-by');

// Compress responses EXCEPT .pmtiles (HTTP Range requests require byte-exact uncompressed archives)
app.use(
  compression({
    filter: (req, res) => {
      if (req.path.endsWith('.pmtiles')) return false;
      return compression.filter(req, res);
    },
  }),
);

// Expose Date & Range headers so clients can sync official ART time from any request
app.use((_req, res, next) => {
  res.setHeader('Access-Control-Expose-Headers', 'Date, Accept-Ranges, Content-Range, Content-Length');
  next();
});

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

// Privacy policy page
app.get('/privacy', (_req, res) => {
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

// Serve PMTiles with long cache + explicit byte-range support
app.use(
  '/data',
  express.static(path.join(DIST_DIR, 'data'), {
    acceptRanges: true,
    setHeaders: (res, filePath) => {
      if (filePath.endsWith('.pmtiles')) {
        res.setHeader('Cache-Control', 'public, max-age=86400');
        res.setHeader('Content-Type', 'application/octet-stream');
      } else if (filePath.endsWith('.json')) {
        res.setHeader('Cache-Control', 'public, max-age=3600');
      }
    },
  }),
);

// Serve built SPA static assets
app.use(
  express.static(DIST_DIR, {
    index: false,
    maxAge: '1h',
  }),
);

// SPA fallback
app.get('/{*splat}', (_req, res) => {
  res.sendFile(path.join(DIST_DIR, 'index.html'));
});

app.listen(PORT, HOST, () => {
  console.log(`Baquia Estacionar escuchando en http://localhost:${PORT}`);
});
