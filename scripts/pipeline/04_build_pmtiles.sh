#!/usr/bin/env bash
set -euo pipefail

OUT_DIR="/home/antigravity/caba_estacionamiento_pipeline/data/out"
TMP_DIR="/home/antigravity/caba_estacionamiento_pipeline/data/tmp_tiles"
PMTILES_OUT="${OUT_DIR}/caba_estacionamiento.pmtiles"

rm -rf "${TMP_DIR}"
mkdir -p "${TMP_DIR}"

echo "=== [1/4] Overview layers (z10-z15): zonas_tarifadas, zonas_restringidas, metrobus, ciclovias ==="
tippecanoe \
  -o "${TMP_DIR}/overview.pmtiles" \
  --force \
  -Z10 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  --detect-shared-borders \
  -y tarifa -y kind -y nombre -y horario -y ley -y sched \
  -L "zonas_tarifadas:${OUT_DIR}/zonas_tarifadas.geojson" \
  -L "zonas_restringidas:${OUT_DIR}/zonas_restringidas.geojson" \
  -L "metrobus:${OUT_DIR}/metrobus.geojson" \
  -L "ciclovias:${OUT_DIR}/ciclovias.geojson"

echo "=== [2/4] Street-level layers (z13-z15): veredas, garajes, vias_restringidas, pasos_nivel_zonas ==="
tippecanoe \
  -o "${TMP_DIR}/streets.pmtiles" \
  --force \
  -Z13 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  --simplification=2 \
  -y calle -y alt -y lado -y barrio -y rule -y tar -y bus -y caj -y mnp -y mcic -y mcnf -y conv \
  -y nombre -y dir -y tipo -y horas \
  -y kind -y horario -y ley -y sched \
  -L "veredas:${OUT_DIR}/veredas.geojson" \
  -L "garajes:${OUT_DIR}/garajes.geojson" \
  -L "vias_restringidas:${OUT_DIR}/vias_restringidas.geojson" \
  -L "pasos_nivel_zonas:${OUT_DIR}/pasos_nivel_zonas.geojson"

echo "=== [3/4] Curb-detail layers (z14-z15): paradas, cajones, mapillary, entornos, extras_urbanos ==="
# Pre-filter mapillary_signs to recent == 1 (older signs are never rendered by the client)
python3 - "${OUT_DIR}/mapillary_signs.geojson" "${TMP_DIR}/mapillary_signs_recent.geojson" << 'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    fc = json.load(f)
fc["features"] = [ft for ft in fc.get("features", []) if ft.get("properties", {}).get("recent") == 1]
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(fc, f, separators=(",", ":"))
PY

tippecanoe \
  -o "${TMP_DIR}/details.pmtiles" \
  --force \
  -Z14 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  -y calle -y altura -y lineas -y src -y verif -y mly_yr -y osm_yr -y kind -y label -y horario -y cat -y recent -y yr -y dir -y ang \
  -y nombre -y barrio -y sub -y sched -y rad -y mly -y dia -y dow -y h0 -y h1 -y cap \
  -L "paradas_colectivo_zonas:${OUT_DIR}/paradas_colectivo_zonas.geojson" \
  -L "cajones_especiales:${OUT_DIR}/cajones_especiales.geojson" \
  -L "mapillary_signs:${TMP_DIR}/mapillary_signs_recent.geojson" \
  -L "entornos_restriccion:${OUT_DIR}/entornos_restriccion.geojson" \
  -L "extras_urbanos:${OUT_DIR}/extras_urbanos.geojson"

echo "=== [4/4] Joining 13 active vector layers into compact PMTiles archive ==="
tile-join \
  -o "${PMTILES_OUT}" \
  --force \
  --no-tile-size-limit \
  --name="CABA Estacionamiento Permitido" \
  --description="Mapa unificado de estacionamiento en CABA: GCBA Ley 6594 + Estacionamiento Medido Feb-25 + Ciclovias/Paradas + Entornos (Escuelas/Sube y Baja, Salud, Comisarias, Pasos a Nivel, Subte, Bancos, Embajadas) + Area Ambiental Centro Ley 5786 + Ferias/Decks/Ecobici + OSM + Mapillary v4" \
  --attribution="GCBA Datos Abiertos, OpenStreetMap, Mapillary" \
  "${TMP_DIR}/overview.pmtiles" \
  "${TMP_DIR}/streets.pmtiles" \
  "${TMP_DIR}/details.pmtiles"

rm -rf "${TMP_DIR}"
ls -lh "${PMTILES_OUT}"

python3 - << 'EOF'
import math, os
from pmtiles.reader import Reader, MmapSource

p = "/home/antigravity/caba_estacionamiento_pipeline/data/out/caba_estacionamiento.pmtiles"
def deg2tile(lat, lon, z):
    n = 2 ** z
    x = int((lon + 180.0) / 360.0 * n)
    y = int((1.0 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2.0 * n)
    return x, y

spots = [
    ("Microcentro", -34.6037, -58.3816),
    ("Palermo", -34.5880, -58.4290),
    ("Recoleta", -34.5917, -58.4027),
    ("Almagro", -34.6061, -58.4258),
    ("Caballito", -34.6186, -58.4426),
    ("Belgrano", -34.5618, -58.4563),
]
with open(p, "rb") as f:
    r = Reader(MmapSource(f))
    hdr = r.header()
    meta = r.metadata()
    print(f"\nFINAL PMTiles: {os.path.getsize(p)/1024/1024:.2f} MB | z{hdr['min_zoom']}-z{hdr['max_zoom']} | tiles={hdr['addressed_tiles_count']}")
    print("Layers:", [(l["id"], l.get("minzoom"), l.get("maxzoom")) for l in meta.get("vector_layers", [])])
    for z in (10, 11, 12, 13, 14, 15):
        szs = [(nm, len(r.get(z, *deg2tile(lat, lon, z)) or b"")) for nm, lat, lon in spots]
        avg_kb = sum(s[1] for s in szs) / len(szs) / 1024
        max_nm, max_b = max(szs, key=lambda x: x[1])
        print(f"  z{z}: avg={avg_kb:5.1f} KB  max={max_b/1024:5.1f} KB ({max_nm})")
EOF
