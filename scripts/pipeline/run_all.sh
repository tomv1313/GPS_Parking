#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== [1/6] Extracting full-CABA OSM from BBBike BuenosAires.osm.pbf ==="
python3 "${DIR}/01_fetch_osm_caba.py"

echo "=== [1b/6] Fetching official BA Data extra restriction layers ==="
if [ ! -f "/home/antigravity/caba_estacionamiento_pipeline/data/raw/ba_extra/establecimientos-educativos.geojson" ]; then
  python3 "${DIR}/01b_fetch_ba_extra.py"
else
  echo "  (Using cached ba_extra datasets; delete to refresh)"
fi

echo "=== [2/6] Fetching full-CABA Mapillary v4 traffic signs ==="
if [ ! -f "/home/antigravity/caba_estacionamiento_pipeline/data/raw/mapillary_caba_signs.json" ]; then
  python3 "${DIR}/02_fetch_mapillary_caba.py"
else
  echo "  (Using cached mapillary_caba_signs.json; delete to refresh)"
fi

echo "=== [3/6] Running full-CABA fusion pipeline ==="
python3 "${DIR}/03_build_caba_fusion.py"

echo "=== [4/6] Building Entornos, Zonas Restringidas & Extras Urbanos ==="
python3 "${DIR}/03b_build_extra_zones.py"

echo "=== [5/6] Compiling 13-layer vector PMTiles (z10-z15) ==="
bash "${DIR}/04_build_pmtiles.sh"

echo "=== [6/6] Running QA validation ==="
python3 "${DIR}/05_validate_caba.py"
