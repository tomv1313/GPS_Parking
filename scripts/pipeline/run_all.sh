#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== [1/5] Extracting full-CABA OSM from BBBike BuenosAires.osm.pbf ==="
python3 "${DIR}/01_fetch_osm_caba.py"

echo "=== [2/5] Fetching full-CABA Mapillary v4 traffic signs ==="
if [ ! -f "${DIR}/../data/raw/mapillary_caba_signs.json" ]; then
  python3 "${DIR}/02_fetch_mapillary_caba.py"
else
  echo "  (Using cached mapillary_caba_signs.json; delete to refresh)"
fi

echo "=== [3/5] Running full-CABA fusion pipeline ==="
python3 "${DIR}/03_build_caba_fusion.py"

echo "=== [4/5] Compiling 11-layer vector PMTiles (z10-z15) ==="
bash "${DIR}/04_build_pmtiles.sh"

echo "=== [5/5] Running QA validation ==="
python3 "${DIR}/05_validate_caba.py"
