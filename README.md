# Baquía Estacionar (`GPS_Parking`)

Aplicación web progresiva (PWA) para consultar zonas de estacionamiento permitido en la **Ciudad Autónoma de Buenos Aires (CABA)** a nivel vereda, con cálculo real de ventanas horarias, tarifas de **Estacionamiento Medido (Blinkay)**, paradas de colectivo (±10 m), garajes pagos, recordatorios configurables y reportes comunitarios de carteles.

## Funcionalidades principales

- **Mapa vectorial completo de CABA (`public/data/caba_estacionamiento.pmtiles`, 6,08 MB, z10–z15):**
  - **50.407 veredas** con reglas actualizadas bajo **Ley 6594** (+6.429 veredas izquierdas liberadas), excepciones particulares GCBA, ciclovías (dic 2026) y Metrobus.
  - **Estacionamiento Medido Feb-25** (`604` veredas Tarifa Progresiva + `174` Tarifa Simple + 3 polígonos zonales).
  - **8.303 paradas de colectivo** (GCBA dic 2026 + OSM) con **7.896 franjas de exclusión de 20 m (±10 m, Art. 7.1.9)**.
  - **3.409 garajes pagos** (GCBA comerciales abiertos + subterráneos concesionados + OSM).
  - **2.310 zonas especiales** (1.935 cajones azules carga/descarga, 333 paradas de taxis dic 2026 y 42 cajones de motos).
  - **10.028 señales de tránsito validadas** vía Mapillary v4 (filtro angular ≤40°, guardia de esquinas de avenidas, remapeo de ciclovías y filtro anti-colectivos).
- **Motor horario oficial ART (`America/Argentina/Buenos_Aires`) + feriados nacionales (`feriados_ar.json`):**
  - Sincroniza hora oficial desde `/api/time` (y fallback GPS) anclada a reloj monotónico (`performance.now()`), advirtiendo si el dispositivo tiene la hora corrida (>90 s).
  - Evalúa todo el intervalo `[llegada, salida]` (1 h a 14 h), diferenciando visualmente **Libre 24 h** (verde sólido), **Libre temporal** (punteado) y **Cruce de prohibición / inicio de Blinkay** (alerta naranja/magenta).
- **Recordatorios configurables + acceso directo a Blinkay:**
  - Recordatorio opt-in con anticipación elegible (`15 min`, `30 min`, `45 min`, `1 h`, `2 h` o personalizada) programado por demora relativa.
  - Normalización automática de calle/altura para copiar al portapapeles antes de abrir **Blinkay Web / Android / iOS**.
- **Cuenta opcional (Google Sign-In) + comunidad:**
  - Guardar ubicación privada **"Dónde estacioné"** sincronizada por usuario.
  - Publicar y validar reportes comunitarios de carteles nuevos o cambios en la calle (*"Sigue ahí"* / *"Ya no está"*).

## Desarrollo local

```bash
bun install
npm run build
npm test
npm run lint:rules
npm start
```

## Regeneración de datos CABA

El pipeline reproducible de ingesta y compilación a PMTiles se encuentra en [`scripts/pipeline/run_all.sh`](scripts/pipeline/run_all.sh).
