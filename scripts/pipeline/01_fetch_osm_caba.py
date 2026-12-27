#!/usr/bin/env python3
"""Extract full-CABA OSM parking ways, traffic signs, garages, and bus stops from BBBike BuenosAires.osm.pbf.

Downloads https://download.bbbike.org/osm/bbbike/BuenosAires/BuenosAires.osm.pbf if absent
and parses it locally with pyosmium in seconds (zero Overpass timeouts/rate limits).
"""
import json
import os
import re
import time
import urllib.request
import osmium

RAW_DIR = "/home/antigravity/caba_estacionamiento_pipeline/data/raw"
PBF_PATH = os.path.join(RAW_DIR, "BuenosAires.osm.pbf")
PBF_URL = "https://download.bbbike.org/osm/bbbike/BuenosAires/BuenosAires.osm.pbf"

SOUTH, WEST, NORTH, EAST = -34.706, -58.532, -34.526, -58.334
PARKING_KEYS = {
    "parking:left", "parking:right", "parking:both",
    "parking:lane:left", "parking:lane:right", "parking:lane:both",
}
SIGN_RE = re.compile(r"parking|stopping|estacionar|AR:R7|AR:R8", re.I)


def in_caba(lon: float, lat: float) -> bool:
    return WEST <= lon <= EAST and SOUTH <= lat <= NORTH


class CabaOsmExtractor(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.parking_ways = []
        self.pois_signs = []

    def node(self, n):
        if not n.location.valid() or not n.tags:
            return
        lon, lat = n.location.lon, n.location.lat
        if not in_caba(lon, lat):
            return
        t = dict(n.tags)
        ts = t.get("traffic_sign", "")
        if (ts and SIGN_RE.search(ts)) or t.get("amenity") == "parking" or t.get("highway") == "bus_stop":
            self.pois_signs.append({
                "type": "node",
                "id": n.id,
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "ts": str(n.timestamp)[:10] if n.timestamp else "",
                "tags": t,
            })

    def way(self, w):
        if not w.tags:
            return
        t = dict(w.tags)
        has_pk_lane = any(k in t for k in PARKING_KEYS)
        is_parking_poly = t.get("amenity") == "parking"
        if not has_pk_lane and not is_parking_poly:
            return
        coords = []
        for nd in w.nodes:
            if nd.location.valid():
                coords.append((nd.location.lon, nd.location.lat))
        if not coords:
            return
        # Check if any node inside CABA bbox
        if not any(in_caba(lon, lat) for lon, lat in coords):
            return
        if has_pk_lane and len(coords) >= 2:
            self.parking_ways.append({
                "type": "way",
                "id": w.id,
                "tags": t,
                "geometry": [{"lon": round(lon, 6), "lat": round(lat, 6)} for lon, lat in coords],
            })
        if is_parking_poly:
            clon = sum(c[0] for c in coords) / len(coords)
            clat = sum(c[1] for c in coords) / len(coords)
            if in_caba(clon, clat):
                self.pois_signs.append({
                    "type": "way",
                    "id": w.id,
                    "center": {"lat": round(clat, 6), "lon": round(clon, 6)},
                    "tags": t,
                })


def main():
    os.makedirs(RAW_DIR, exist_ok=True)
    if not os.path.exists(PBF_PATH) or os.path.getsize(PBF_PATH) < 10_000_000:
        print(f"Downloading {PBF_URL}...", flush=True)
        urllib.request.urlretrieve(PBF_URL, PBF_PATH)

    t0 = time.time()
    print(f"Parsing {PBF_PATH} with pyosmium...", flush=True)
    handler = CabaOsmExtractor()
    handler.apply_file(PBF_PATH, locations=True, idx="flex_mem")

    p1 = os.path.join(RAW_DIR, "osm_caba_parking_ways.json")
    with open(p1, "w", encoding="utf-8") as f:
        json.dump({"elements": handler.parking_ways}, f, ensure_ascii=False)

    p2 = os.path.join(RAW_DIR, "osm_caba_pois_signs.json")
    with open(p2, "w", encoding="utf-8") as f:
        json.dump({"elements": handler.pois_signs}, f, ensure_ascii=False)

    n_signs = sum(1 for e in handler.pois_signs if "traffic_sign" in e["tags"])
    n_gar = sum(1 for e in handler.pois_signs if e["tags"].get("amenity") == "parking")
    n_bus = sum(1 for e in handler.pois_signs if e["tags"].get("highway") == "bus_stop")

    print(
        f"DONE in {time.time()-t0:.1f}s | parking_ways={len(handler.parking_ways)} ({os.path.getsize(p1)/1024/1024:.2f} MB) "
        f"| pois_signs={len(handler.pois_signs)} (signs={n_signs}, parking={n_gar}, bus_stops={n_bus})",
        flush=True,
    )


if __name__ == "__main__":
    main()
