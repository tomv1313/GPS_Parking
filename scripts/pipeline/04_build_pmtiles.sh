#!/usr/bin/env bash
set -euo pipefail

OUT_DIR="/home/antigravity/caba_estacionamiento_pipeline/data/out"
TMP_DIR="/home/antigravity/caba_estacionamiento_pipeline/data/tmp_tiles"
PMTILES_OUT="${OUT_DIR}/caba_estacionamiento.pmtiles"

rm -rf "${TMP_DIR}"
mkdir -p "${TMP_DIR}"

echo "=== [1/4] Overview layers (z10-z15): barrios, zonas_tarifadas, metrobus, ciclovias ==="
tippecanoe \
  -o "${TMP_DIR}/overview.pmtiles" \
  --force \
  -Z10 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  --detect-shared-borders \
  -L "barrios:${OUT_DIR}/barrios.geojson" \
  -L "zonas_tarifadas:${OUT_DIR}/zonas_tarifadas.geojson" \
  -L "metrobus:${OUT_DIR}/metrobus.geojson" \
  -L "ciclovias:${OUT_DIR}/ciclovias.geojson"

echo "=== [2/4] Street-level layers (z13-z15): veredas (50,407) + garajes (3,409) ==="
# Exclude redundant verbose labels (-x rtxt -x thor) since rule (0..6) & tar encode them compactly
tippecanoe \
  -o "${TMP_DIR}/streets.pmtiles" \
  --force \
  -Z13 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  --simplification=2 \
  -x rtxt -x thor \
  -L "veredas:${OUT_DIR}/veredas.geojson" \
  -L "garajes:${OUT_DIR}/garajes.geojson"

echo "=== [3/4] Curb-detail layers (z14-z15): paradas_colectivo, cajones, mapillary_signs, osm_signs ==="
tippecanoe \
  -o "${TMP_DIR}/details.pmtiles" \
  --force \
  -Z14 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  -x regla \
  -L "paradas_colectivo_zonas:${OUT_DIR}/paradas_colectivo_zonas.geojson" \
  -L "paradas_colectivo_pts:${OUT_DIR}/paradas_colectivo_pts.geojson" \
  -L "cajones_especiales:${OUT_DIR}/cajones_especiales.geojson" \
  -L "mapillary_signs:${OUT_DIR}/mapillary_signs.geojson" \
  -L "osm_signs:${OUT_DIR}/osm_signs.geojson"

echo "=== [4/4] Joining all 11 vector layers into single PMTiles archive ==="
tile-join \
  -o "${PMTILES_OUT}" \
  --force \
  --no-tile-size-limit \
  --name="CABA Estacionamiento Permitido" \
  --description="Mapa unificado de estacionamiento en CABA: GCBA Ley 6594 + Estacionamiento Medido Feb-25 + Ciclovias/Paradas Dic-26 + Garajes + OSM + Mapillary v4" \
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
