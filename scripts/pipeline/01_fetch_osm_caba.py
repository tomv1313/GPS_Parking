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


EXTRA_AMENITIES = {
    "school",
    "kindergarten",
    "college",
    "university",
    "hospital",
    "clinic",
    "police",
    "fire_station",
    "bank",
}


DRIVABLE_HIGHWAYS = {
    "residential",
    "tertiary",
    "secondary",
    "primary",
    "trunk",
    "unclassified",
    "service",
    "motorway",
    "motorway_link",
    "trunk_link",
    "primary_link",
    "secondary_link",
    "tertiary_link",
}
PLAZA_LEISURE = {"park", "garden", "playground"}


class CabaOsmExtractor(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.parking_ways = []
        self.pois_signs = []
        self.level_crossings = []
        self.living_ped_ways = []
        self.bus_lane_ways = []
        self.extra_pois = []
        self.plaza_ped_polys = []
        self.drivable_ways = []

    def node(self, n):
        if not n.location.valid() or not n.tags:
            return
        lon, lat = n.location.lon, n.location.lat
        if not in_caba(lon, lat):
            return
        t = dict(n.tags)
        ts = t.get("traffic_sign", "")
        am = t.get("amenity", "")
        if (ts and SIGN_RE.search(ts)) or am == "parking" or t.get("highway") == "bus_stop":
            self.pois_signs.append({
                "type": "node",
                "id": n.id,
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "ts": str(n.timestamp)[:10] if n.timestamp else "",
                "tags": t,
            })
        if t.get("railway") == "level_crossing":
            self.level_crossings.append({
                "id": n.id,
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "name": t.get("name", ""),
            })
        if am in EXTRA_AMENITIES or t.get("office") == "diplomatic":
            self.extra_pois.append({
                "id": f"n{n.id}",
                "lat": round(lat, 6),
                "lon": round(lon, 6),
                "kind": "diplomatic" if t.get("office") == "diplomatic" else am,
                "name": t.get("name", ""),
                "addr": f"{t.get('addr:street', '')} {t.get('addr:housenumber', '')}".strip(),
            })

    def way(self, w):
        if not w.tags:
            return
        t = dict(w.tags)
        has_pk_lane = any(k in t for k in PARKING_KEYS)
        am = t.get("amenity", "")
        is_parking_poly = am == "parking"
        hw = t.get("highway", "")
        is_living_ped = hw in ("living_street", "pedestrian")
        is_drivable = hw in DRIVABLE_HIGHWAYS
        is_plaza_poly = (
            (hw == "pedestrian" and t.get("area") == "yes")
            or t.get("leisure") in PLAZA_LEISURE
            or t.get("landuse") == "village_green"
            or t.get("place") == "square"
        )
        is_bus_lane = bool(hw) and (
            any("bus" in k and "lane" in k for k in t)
            or any("designated" in str(v) and "bus" in k for k, v in t.items())
        )
        is_extra_poi = (am in EXTRA_AMENITIES) or (t.get("office") == "diplomatic")

        if not (has_pk_lane or is_parking_poly or is_living_ped or is_drivable or is_plaza_poly or is_bus_lane or is_extra_poi):
            return
        coords = []
        for nd in w.nodes:
            if nd.location.valid():
                coords.append((nd.location.lon, nd.location.lat))
        if not coords:
            return
        if not any(in_caba(lon, lat) for lon, lat in coords):
            return

        if has_pk_lane and len(coords) >= 2:
            self.parking_ways.append({
                "type": "way",
                "id": w.id,
                "tags": t,
                "geometry": [{"lon": round(lon, 6), "lat": round(lat, 6)} for lon, lat in coords],
            })
        if is_plaza_poly and len(coords) >= 4 and coords[0] == coords[-1]:
            kind = "ped_area" if hw == "pedestrian" else (t.get("leisure") or t.get("landuse") or t.get("place") or "park")
            self.plaza_ped_polys.append({
                "id": w.id,
                "kind": kind,
                "name": t.get("name", ""),
                "coords": [[round(lon, 5), round(lat, 5)] for lon, lat in coords],
            })
        if is_living_ped and len(coords) >= 2 and not (len(coords) >= 4 and coords[0] == coords[-1] and t.get("area") == "yes"):
            pk_tags = {k: v for k, v in t.items() if "parking" in k}
            entry = {
                "id": w.id,
                "highway": hw,
                "name": t.get("name", ""),
                "coords": [[round(lon, 5), round(lat, 5)] for lon, lat in coords],
            }
            if pk_tags:
                entry["parking_tags"] = pk_tags
            self.living_ped_ways.append(entry)
        if is_drivable and len(coords) >= 2:
            self.drivable_ways.append({
                "hw": hw,
                "name": t.get("name", ""),
                "coords": [[round(lon, 5), round(lat, 5)] for lon, lat in coords],
            })
        if is_bus_lane and len(coords) >= 2:
            nm = t.get("name", "")
            # Exclude Metrobus ways (already rendered in dedicated Metrobus layer)
            if "metrob" not in nm.lower():
                self.bus_lane_ways.append({
                    "id": w.id,
                    "name": nm,
                    "coords": [[round(lon, 5), round(lat, 5)] for lon, lat in coords],
                })
        if is_parking_poly or is_extra_poi:
            clon = sum(c[0] for c in coords) / len(coords)
            clat = sum(c[1] for c in coords) / len(coords)
            if in_caba(clon, clat):
                if is_parking_poly:
                    self.pois_signs.append({
                        "type": "way",
                        "id": w.id,
                        "center": {"lat": round(clat, 6), "lon": round(clon, 6)},
                        "tags": t,
                    })
                if is_extra_poi:
                    self.extra_pois.append({
                        "id": f"w{w.id}",
                        "lat": round(clat, 6),
                        "lon": round(clon, 6),
                        "kind": "diplomatic" if t.get("office") == "diplomatic" else am,
                        "name": t.get("name", ""),
                        "addr": f"{t.get('addr:street', '')} {t.get('addr:housenumber', '')}".strip(),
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

    p3 = os.path.join(RAW_DIR, "osm_caba_extra_zones.json")
    with open(p3, "w", encoding="utf-8") as f:
        json.dump(
            {
                "level_crossings": handler.level_crossings,
                "living_ped_ways": handler.living_ped_ways,
                "bus_lane_ways": handler.bus_lane_ways,
                "extra_pois": handler.extra_pois,
                "plaza_ped_polys": handler.plaza_ped_polys,
                "drivable_ways": handler.drivable_ways,
            },
            f,
            ensure_ascii=False,
        )

    n_signs = sum(1 for e in handler.pois_signs if "traffic_sign" in e["tags"])
    n_gar = sum(1 for e in handler.pois_signs if e["tags"].get("amenity") == "parking")
    n_bus = sum(1 for e in handler.pois_signs if e["tags"].get("highway") == "bus_stop")

    print(
        f"DONE in {time.time()-t0:.1f}s | parking_ways={len(handler.parking_ways)} ({os.path.getsize(p1)/1024/1024:.2f} MB) "
        f"| pois_signs={len(handler.pois_signs)} (signs={n_signs}, parking={n_gar}, bus_stops={n_bus}) "
        f"| extra: crossings={len(handler.level_crossings)}, living_ped={len(handler.living_ped_ways)}, "
        f"bus_lanes={len(handler.bus_lane_ways)}, pois={len(handler.extra_pois)}, "
        f"plaza_polys={len(handler.plaza_ped_polys)}, drivable={len(handler.drivable_ways)}",
        flush=True,
    )


if __name__ == "__main__":
    main()

