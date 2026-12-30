#!/usr/bin/env python3
"""Fetch all parking/stopping traffic sign detections across CABA via Mapillary API v4.

Uses Authorization: Bearer <MAPILLARY_ACCESS_TOKEN> against graph.mapillary.com,
clipped to CABA's official barrio boundary, with automatic quadrant subdivision if
any cell approaches Mapillary's 2000-feature page limit.
"""
import concurrent.futures
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from shapely.geometry import box, shape
from shapely.ops import unary_union

RAW_DIR = "/home/antigravity/caba_estacionamiento_pipeline/data/raw"
OUT_PATH = os.path.join(RAW_DIR, "mapillary_caba_signs.json")
BARRIOS_PATH = os.path.join(RAW_DIR, "barrios.geojson")

OBJECT_VALUES = ",".join([
    "regulatory--no-parking--g1",
    "regulatory--no-parking--g2",
    "regulatory--no-parking--g3",
    "regulatory--no-parking--g4",
    "regulatory--no-parking--g5",
    "regulatory--no-parking--g6",
    "regulatory--no-parking--g7",
    "regulatory--no-parking--g8",
    "regulatory--no-parking--g9",
    "regulatory--no-parking-or-no-stopping--g1",
    "regulatory--no-parking-or-no-stopping--g2",
    "regulatory--no-parking-or-no-stopping--g3",
    "regulatory--no-parking-or-no-stopping--g4",
    "regulatory--no-parking-or-no-stopping--g5",
    "regulatory--no-stopping--g2",
    "regulatory--no-stopping--g4",
    "regulatory--no-stopping--g5",
    "regulatory--no-stopping--g8",
    "regulatory--no-stopping--g15",
    "regulatory--no-parking-bicycles-or-motorcycles--g1",
    "regulatory--parking-restrictions--g1",
    "regulatory--parking-restrictions--g2",
    "regulatory--parking-restrictions--g3",
    "regulatory--reserved-parking--g1",
    "complementary--time-restrictions--g3",
    "complementary--tow-away-zone--g1",
    "information--parking--g1",
    "information--parking--g2",
    "information--parking--g3",
    "information--parking--g45",
    "information--parking-with-restrictions--g1",
    "information--disabled-persons--g1",
    "information--disabled-persons--g2",
    "information--disabled-persons--g3",
])

FIELDS = "id,object_value,aligned_direction,first_seen_at,last_seen_at,geometry"
STEP = 0.022  # ~2.4 km x 2.0 km (~0.00048 sq deg << 0.01 limit)
SUBDIVIDE_THRESHOLD = 1850


def get_token() -> str:
    tok = os.environ.get("MAPILLARY_ACCESS_TOKEN", "").strip()
    if not tok:
        print("ERROR: MAPILLARY_ACCESS_TOKEN env var is missing.", file=sys.stderr)
        sys.exit(1)
    return tok


def fetch_bbox(token: str, minx: float, miny: float, maxx: float, maxy: float, depth: int = 0):
    params = urllib.parse.urlencode({
        "fields": FIELDS,
        "object_values": OBJECT_VALUES,
        "bbox": f"{minx:.6f},{miny:.6f},{maxx:.6f},{maxy:.6f}",
        "limit": 2000,
    })
    url = f"https://graph.mapillary.com/map_features?{params}"
    headers = {
        "Authorization": f"Bearer {token}",
        "User-Agent": "caba-parking-pipeline/1.0",
    }
    data = None
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers=headers)
            with urllib.request.urlopen(req, timeout=45) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            break
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", errors="ignore")[:200]
            if e.code in (429, 500, 502, 503, 504):
                time.sleep(2 * (attempt + 1))
                continue
            raise RuntimeError(f"HTTP {e.code} on bbox ({minx:.4f},{miny:.4f}): {body}")
        except Exception:
            time.sleep(2 * (attempt + 1))
    if data is None:
        raise RuntimeError(f"Failed bbox ({minx:.4f},{miny:.4f},{maxx:.4f},{maxy:.4f})")

    feats = data.get("data", [])
    if len(feats) >= SUBDIVIDE_THRESHOLD and depth < 3:
        mx = (minx + maxx) / 2.0
        my = (miny + maxy) / 2.0
        out = []
        for sub in [
            (minx, miny, mx, my),
            (mx, miny, maxx, my),
            (minx, my, mx, maxy),
            (mx, my, maxx, maxy),
        ]:
            out.extend(fetch_bbox(token, *sub, depth + 1))
        return out
    return feats


def main():
    token = get_token()
    barrios_gj = json.load(open(BARRIOS_PATH, encoding="utf-8"))
    caba_poly = unary_union([shape(f["geometry"]) for f in barrios_gj["features"]]).buffer(0.003)
    minx, miny, maxx, maxy = caba_poly.bounds

    cells = []
    y = miny
    while y < maxy:
        x = minx
        while x < maxx:
            cbox = box(x, y, min(x + STEP, maxx), min(y + STEP, maxy))
            if caba_poly.intersects(cbox):
                cells.append((x, y, min(x + STEP, maxx), min(y + STEP, maxy)))
            x += STEP
        y += STEP

    print(f"Querying Mapillary v4 across {len(cells)} CABA grid cells...", flush=True)
    t0 = time.time()
    all_by_id = {}
    errors = 0

    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as ex:
        fut_map = {ex.submit(fetch_bbox, token, *c): c for c in cells}
        done = 0
        for fut in concurrent.futures.as_completed(fut_map):
            done += 1
            try:
                feats = fut.result()
                for f in feats:
                    fid = str(f.get("id"))
                    if fid:
                        all_by_id[fid] = f
            except Exception as e:
                errors += 1
                print(f"  WARN cell error: {e}", flush=True)
            if done % 15 == 0 or done == len(cells):
                print(
                    f"  Progress: {done}/{len(cells)} cells | unique signs: {len(all_by_id)} | {time.time()-t0:.1f}s",
                    flush=True,
                )

    # Filter strictly to CABA polygon (with small 200m buffer for border avenues like Gral Paz / Riachuelo)
    from shapely.geometry import Point
    kept = []
    for f in all_by_id.values():
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        if caba_poly.contains(Point(lon, lat)):
            kept.append(f)

    payload = {
        "fetched_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "grid_cells": len(cells),
        "cell_errors": errors,
        "total_signs": len(kept),
        "data": kept,
    }
    with open(OUT_PATH, "w", encoding="utf-8") as fp:
        json.dump(payload, fp, ensure_ascii=False)

    print(
        f"DONE Mapillary CABA: {len(kept)} signs saved to {OUT_PATH} ({os.path.getsize(OUT_PATH)/1024/1024:.2f} MB) in {time.time()-t0:.1f}s",
        flush=True,
    )


if __name__ == "__main__":
    main()
