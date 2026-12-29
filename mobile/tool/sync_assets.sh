#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOBILE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SRC_DIR="${MOBILE_DIR}/../public/data"
DST_DIR="${MOBILE_DIR}/assets/data"

mkdir -p "${DST_DIR}"
for f in caba_estacionamiento.pmtiles feriados_ar.json barrios_index.json; do
  cp -v "${SRC_DIR}/${f}" "${DST_DIR}/${f}"
done
