#!/usr/bin/env bash
set -euo pipefail

# Merges the 9 extra CABA parking context GeoJSON layers into the existing
# caba_estacionamiento.pmtiles (preserving all 13 base layers losslessly)
# and copies the resulting archive to both public/data/ and mobile/assets/data/.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
EXTRA_DIR="${BAQUIA_EXTRA_OUT_DIR:-/tmp/baquia_new_layers/out}"
TMP_DIR="/tmp/baquia_new_layers/tmp_tiles"
BASE_PMTILES="${1:-${REPO_ROOT}/public/data/caba_estacionamiento.pmtiles}"
OUT_PMTILES="/tmp/baquia_new_layers/caba_estacionamiento_merged.pmtiles"

rm -rf "${TMP_DIR}"
mkdir -p "${TMP_DIR}"

# Backup clean base archive (without any previous merge of these 9 layers) by excluding their layer IDs
echo "=== [1/5] Extracting clean 13 base layers from existing PMTiles ==="
tile-join \
  -o "${TMP_DIR}/base13.pmtiles" \
  --force \
  --no-tile-size-limit \
  -x delito_automotor \
  -x riesgo_hidrico \
  -x cortes_obras \
  -x contenedores \
  -x playas_concesionadas \
  -x camaras_control \
  -x cargadores_ev \
  -x arbolado_riesgo \
  -x estadios_acarreo \
  "${BASE_PMTILES}"

echo "=== [2/5] Tiling overview extra layers (z10-z15): delito_automotor, riesgo_hidrico, estadios_acarreo, playas_concesionadas, cargadores_ev ==="
tippecanoe \
  -o "${TMP_DIR}/extra_overview.pmtiles" \
  --force \
  -Z10 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  --detect-shared-borders \
  -L "delito_automotor:${EXTRA_DIR}/delito_automotor.geojson" \
  -L "riesgo_hidrico:${EXTRA_DIR}/riesgo_hidrico.geojson" \
  -L "estadios_acarreo:${EXTRA_DIR}/estadios_acarreo.geojson" \
  -L "playas_concesionadas:${EXTRA_DIR}/playas_concesionadas.geojson" \
  -L "cargadores_ev:${EXTRA_DIR}/cargadores_ev.geojson"

echo "=== [3/5] Tiling mid-zoom extra layers (z12-z15): camaras_control, cortes_obras, arbolado_riesgo ==="
tippecanoe \
  -o "${TMP_DIR}/extra_mid.pmtiles" \
  --force \
  -Z12 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  --detect-shared-borders \
  -L "camaras_control:${EXTRA_DIR}/camaras_control.geojson" \
  -L "cortes_obras:${EXTRA_DIR}/cortes_obras.geojson" \
  -L "arbolado_riesgo:${EXTRA_DIR}/arbolado_riesgo.geojson"

echo "=== [4/5] Tiling curb-level contenedores (z15 only to keep archive compact) ==="
tippecanoe \
  -o "${TMP_DIR}/extra_curb.pmtiles" \
  --force \
  -Z15 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  -L "contenedores:${EXTRA_DIR}/contenedores.geojson"

echo "=== [5/5] Joining 13 base + 9 new layers (22 vector layers total) ==="
tile-join \
  -o "${OUT_PMTILES}" \
  --force \
  --no-tile-size-limit \
  --name="CABA Estacionamiento Permitido" \
  --description="Mapa unificado de estacionamiento en CABA (22 capas vectoriales offline): GCBA Ley 6594 + Estacionamiento Medido + Entornos + Delito Automotor + Riesgo Hidrico + Cortes/Obras + Contenedores + Playas Concesionadas + Camaras Control + Cargadores EV + Arbolado + Estadios/Playas Acarreo + OSM + Mapillary v4" \
  --attribution="GCBA Datos Abiertos, OpenStreetMap, Mapillary" \
  "${TMP_DIR}/base13.pmtiles" \
  "${TMP_DIR}/extra_overview.pmtiles" \
  "${TMP_DIR}/extra_mid.pmtiles" \
  "${TMP_DIR}/extra_curb.pmtiles"

cp "${OUT_PMTILES}" "${REPO_ROOT}/public/data/caba_estacionamiento.pmtiles"
cp "${OUT_PMTILES}" "${REPO_ROOT}/mobile/assets/data/caba_estacionamiento.pmtiles"

rm -rf "${TMP_DIR}"
ls -lh "${REPO_ROOT}/public/data/caba_estacionamiento.pmtiles" "${REPO_ROOT}/mobile/assets/data/caba_estacionamiento.pmtiles"

python3 - "${REPO_ROOT}/public/data/caba_estacionamiento.pmtiles" << 'EOF'
import os, sys
from pmtiles.reader import Reader, MmapSource
p = sys.argv[1]
with open(p, "rb") as f:
    r = Reader(MmapSource(f))
    hdr = r.header()
    meta = r.metadata()
    layers = [(l["id"], l.get("minzoom"), l.get("maxzoom")) for l in meta.get("vector_layers", [])]
    print(f"MERGED PMTiles: {os.path.getsize(p)/1024/1024:.2f} MB | z{hdr['min_zoom']}-z{hdr['max_zoom']} | tiles={hdr['addressed_tiles_count']} | layers={len(layers)}")
    for lid, mn, mx in layers:
        print(f"  - {lid:<26} z{mn}-z{mx}")
EOF
