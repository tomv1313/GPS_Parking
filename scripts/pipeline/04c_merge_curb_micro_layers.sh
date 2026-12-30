#!/usr/bin/env bash
set -euo pipefail

# Merges enhanced `mapillary_signs` + 3 new curb micro-layers (`ochavas`, `driveways`, `reservas_5m`)
# into caba_estacionamiento.pmtiles (preserving all 21 other layers losslessly -> 25 vector layers total)
# and copies the resulting archive to both public/data/ and mobile/assets/data/.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MICRO_DIR="${BAQUIA_CURB_MICRO_OUT_DIR:-/tmp/baquia_curb_micro/out}"
TMP_DIR="/tmp/baquia_curb_micro/tmp_tiles"
BASE_PMTILES="${1:-${REPO_ROOT}/public/data/caba_estacionamiento.pmtiles}"
OUT_PMTILES="/tmp/baquia_curb_micro/caba_estacionamiento_merged.pmtiles"

rm -rf "${TMP_DIR}"
mkdir -p "${TMP_DIR}"

echo "=== [1/4] Extracting 21 unchanged layers from existing PMTiles ==="
tile-join \
  -o "${TMP_DIR}/base21.pmtiles" \
  --force \
  --no-tile-size-limit \
  -x mapillary_signs \
  -x ochavas \
  -x driveways \
  -x reservas_5m \
  "${BASE_PMTILES}"

echo "=== [2/4] Tiling enhanced mapillary_signs and reservas_5m (z14-z15) ==="
tippecanoe \
  -o "${TMP_DIR}/signs_reservas.pmtiles" \
  --force \
  -Z14 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  -L "mapillary_signs:${MICRO_DIR}/mapillary_signs.geojson" \
  -L "reservas_5m:${MICRO_DIR}/reservas_5m.geojson"

echo "=== [3/4] Tiling high-zoom curb micro-layers ochavas & driveways (z15 only for compact size) ==="
tippecanoe \
  -o "${TMP_DIR}/ochavas_driveways.pmtiles" \
  --force \
  -Z15 -z15 \
  --no-feature-limit \
  --no-tile-size-limit \
  -L "ochavas:${MICRO_DIR}/ochavas.geojson" \
  -L "driveways:${MICRO_DIR}/driveways.geojson"

echo "=== [4/4] Joining 21 base + 4 curb-micro/sign layers (25 vector layers total) ==="
tile-join \
  -o "${OUT_PMTILES}" \
  --force \
  --no-tile-size-limit \
  --name="CABA Estacionamiento Permitido" \
  --description="Mapa unificado de estacionamiento en CABA (25 capas vectoriales offline): GCBA Ley 6594 + Estacionamiento Medido + Entornos + 9 Capas Contexto + Ochavas 5m + Posibles Garajes/Rebajes + Reservas 5m (sin datos personales) + OSM + Mapillary v4" \
  --attribution="GCBA Datos Abiertos, OpenStreetMap, Mapillary" \
  "${TMP_DIR}/base21.pmtiles" \
  "${TMP_DIR}/signs_reservas.pmtiles" \
  "${TMP_DIR}/ochavas_driveways.pmtiles"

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
