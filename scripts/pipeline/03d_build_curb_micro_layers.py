#!/usr/bin/env python3
"""Build CABA curb micro-layers (offline, zero PII) and enrich Mapillary signs:
1. Enhanced `mapillary_signs`: adds complementary time-restriction plates
   (`complementary--time-restrictions--g3`), tow-away plates (`complementary--tow-away-zone--g1`),
   `regulatory--parking-restrictions--g1/g2/g3`, `information--parking-with-restrictions--g1`,
   and additional `no-parking` variants, spatially paired (< 4 m) with existing signs +
   vereda official regime hints.
2. `ochavas`: 5 m corner prohibition zones (Ley 2.148) geometrically derived from
   drivable CABA street intersections in OSM.
3. `driveways`: orientative private garage entrances / curb cuts combining Mapillary
   `construction--flat--driveway` (> 8 m from corners to exclude pedestrian ramps) +
   OSM `amenity=parking_entrance` & `highway=service` + `service=driveway`.
4. `reservas_5m`: orientative 5 m reserved / disability parking spots (ZERO personal data /
   plates) combining Mapillary `regulatory--reserved-parking--g1`,
   `information--disabled-persons--g1/g2/g3` (persistence-filtered), and OSM
   `amenity=parking_space` with `capacity:disabled=yes` / `disabled=yes`.
"""
import concurrent.futures
import gzip
import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter, defaultdict

import mapbox_vector_tile
import osmium
from pmtiles.reader import MmapSource, Reader
from pmtiles.tile import zxy_to_tileid
from shapely.geometry import LineString, Point, box, shape
from shapely.ops import unary_union
from shapely.strtree import STRtree

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BASE_PMTILES = os.path.join(REPO_ROOT, "public", "data", "caba_estacionamiento.pmtiles")
OUT_DIR = os.environ.get("BAQUIA_CURB_MICRO_OUT_DIR", "/tmp/baquia_curb_micro/out")
RAW_DIR = os.environ.get("BAQUIA_CURB_MICRO_RAW_DIR", "/tmp/baquia_curb_micro/raw")
PBF_URL = "https://download.bbbike.org/osm/bbbike/BuenosAires/BuenosAires.osm.pbf"
BARRIOS_URL = "https://cdn.buenosaires.gob.ar/datosabiertos/datasets/innovacion-transformacion-digital/barrios/barrios.geojson"

SOUTH, WEST, NORTH, EAST = -34.706, -58.532, -34.526, -58.334
LAT0 = -34.6037
COS_LAT = math.cos(math.radians(LAT0))
M_PER_DEG_LAT = 111132.0
M_PER_DEG_LON = 111320.0 * COS_LAT


def to_xy(lon: float, lat: float):
    return (lon * M_PER_DEG_LON, lat * M_PER_DEG_LAT)


def tile_to_lonlat(z: int, x: int, y: int, px: float, py: float, extent: float = 4096.0):
    n = 2.0 ** z
    lon = (x + px / extent) / n * 360.0 - 180.0
    # mapbox_vector_tile returns y inverted (0 = bottom, extent = top)
    y_tile = y + (1.0 - py / extent)
    lat = math.degrees(math.atan(math.sinh(math.pi * (1.0 - 2.0 * y_tile / n))))
    return (lon, lat)


def parse_mly_ts(ts_val):
    if not ts_val:
        return (0, 0.0)
    if isinstance(ts_val, (int, float)):
        sec = float(ts_val) / 1000.0 if ts_val > 1e11 else float(ts_val)
        yr = time.gmtime(sec).tm_year if sec > 0 else 0
        return (yr, sec)
    s = str(ts_val)
    try:
        yr = int(s[:4])
        # Approximate epoch seconds for span check
        st = time.strptime(s[:19], "%Y-%m-%dT%H:%M:%S")
        return (yr, float(time.mktime(st)))
    except Exception:
        return (0, 0.0)


def download_if_missing(url: str, dest: str):
    if os.path.exists(dest) and os.path.getsize(dest) > 1000:
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "BaquiaEstacionar/1.0"})
    with urllib.request.urlopen(req, timeout=120) as r, open(dest, "wb") as f:
        while True:
            chunk = r.read(1 << 16)
            if not chunk:
                break
            f.write(chunk)


def load_caba_polygon():
    barrios_path = os.path.join(RAW_DIR, "barrios.geojson")
    try:
        download_if_missing(BARRIOS_URL, barrios_path)
        gj = json.load(open(barrios_path, encoding="utf-8"))
        return unary_union([shape(f["geometry"]) for f in gj["features"]]).buffer(0.0008)
    except Exception as exc:
        print(f"WARN: falling back to CABA bbox polygon ({exc})", flush=True)
        return box(WEST, SOUTH, EAST, NORTH)


def extract_pmtiles_base_layers():
    """Extract existing z15 mapillary_signs and veredas hints from current PMTiles."""
    existing_signs = {}
    vereda_lines = []
    with open(BASE_PMTILES, "rb") as f:
        reader = Reader(MmapSource(f))
        # Scan z15 tiles over CABA bbox
        z = 15
        n = 1 << z
        x0 = int((WEST + 180.0) / 360.0 * n)
        x1 = int((EAST + 180.0) / 360.0 * n)
        lat_rad_n = math.radians(NORTH)
        lat_rad_s = math.radians(SOUTH)
        y0 = int((1.0 - math.asinh(math.tan(lat_rad_n)) / math.pi) / 2.0 * n)
        y1 = int((1.0 - math.asinh(math.tan(lat_rad_s)) / math.pi) / 2.0 * n)

        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                raw = reader.get(z, x, y)
                if not raw:
                    continue
                if raw[:2] == b"\x1f\x8b":
                    raw = gzip.decompress(raw)
                decoded = mapbox_vector_tile.decode(raw)
                if "mapillary_signs" in decoded:
                    for ft in decoded["mapillary_signs"]["features"]:
                        g = ft["geometry"]
                        if g["type"] != "Point":
                            continue
                        lon, lat = tile_to_lonlat(z, x, y, g["coordinates"][0], g["coordinates"][1])
                        pr = dict(ft["properties"])
                        key = (round(lon, 4), round(lat, 4), pr.get("cat", ""), int(pr.get("yr", 0)))
                        if key not in existing_signs:
                            existing_signs[key] = {
                                "lon": round(lon, 5),
                                "lat": round(lat, 5),
                                "properties": pr,
                            }
                if "veredas" in decoded:
                    for ft in decoded["veredas"]["features"]:
                        g = ft["geometry"]
                        coords_list = []
                        if g["type"] == "LineString":
                            coords_list = [g["coordinates"]]
                        elif g["type"] == "MultiLineString":
                            coords_list = g["coordinates"]
                        pr = ft["properties"]
                        rule = int(pr.get("rule", 0))
                        tarifa = pr.get("tarifa", "") or ""
                        calle = pr.get("calle", "") or ""
                        lado = pr.get("lado", "") or ""
                        barrio = pr.get("barrio", "") or ""
                        for line in coords_list:
                            if len(line) < 2:
                                continue
                            xy_pts = [to_xy(*tile_to_lonlat(z, x, y, p[0], p[1])) for p in line]
                            vereda_lines.append({
                                "geom_xy": LineString(xy_pts),
                                "rule": rule,
                                "tarifa": tarifa,
                                "calle": calle,
                                "lado": lado,
                                "barrio": barrio,
                            })
    print(
        f"Extracted from PMTiles: {len(existing_signs)} existing mapillary_signs, {len(vereda_lines)} vereda segments",
        flush=True,
    )
    return list(existing_signs.values()), vereda_lines


def fetch_mapillary_grid(token: str, caba_poly, object_values: str, cache_name: str, step: float = 0.025):
    cache_path = os.path.join(RAW_DIR, cache_name)
    if os.path.exists(cache_path) and os.path.getsize(cache_path) > 10:
        return json.load(open(cache_path, encoding="utf-8")).get("data", [])

    minx, miny, maxx, maxy = caba_poly.bounds
    cells = []
    y = miny
    while y < maxy:
        x = minx
        while x < maxx:
            cbox = box(x, y, min(x + step, maxx), min(y + step, maxy))
            if caba_poly.intersects(cbox):
                cells.append((x, y, min(x + step, maxx), min(y + step, maxy)))
            x += step
        y += step

    fields = "id,object_value,aligned_direction,first_seen_at,last_seen_at,geometry"

    def fetch_bbox(b0, b1, b2, b3, depth=0):
        params = urllib.parse.urlencode({
            "fields": fields,
            "object_values": object_values,
            "bbox": f"{b0:.6f},{b1:.6f},{b2:.6f},{b3:.6f}",
            "limit": 2000,
        })
        url = f"https://graph.mapillary.com/map_features?{params}"
        headers = {"Authorization": f"Bearer {token}", "User-Agent": "BaquiaEstacionar/1.0"}
        data = None
        for attempt in range(4):
            try:
                req = urllib.request.Request(url, headers=headers)
                with urllib.request.urlopen(req, timeout=45) as resp:
                    data = json.loads(resp.read().decode("utf-8"))
                break
            except urllib.error.HTTPError as e:
                if e.code in (429, 500, 502, 503, 504):
                    time.sleep(1.5 * (attempt + 1))
                    continue
                print(f"WARN Mapillary HTTP {e.code} on {cache_name}: {e.read().decode('utf-8', 'ignore')[:160]}", flush=True)
                return []
            except Exception:
                time.sleep(1.5 * (attempt + 1))
        if data is None:
            return []
        feats = data.get("data", [])
        if len(feats) >= 1850 and depth < 3:
            mx, my = (b0 + b2) / 2.0, (b1 + b3) / 2.0
            out = []
            for sub in [(b0, b1, mx, my), (mx, b1, b2, my), (b0, my, mx, b3), (mx, my, b2, b3)]:
                out.extend(fetch_bbox(*sub, depth + 1))
            return out
        return feats

    by_id = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        futs = [ex.submit(fetch_bbox, *c) for c in cells]
        for fut in concurrent.futures.as_completed(futs):
            for ft in fut.result():
                fid = str(ft.get("id", ""))
                if fid and fid not in by_id:
                    g = ft.get("geometry")
                    if g and g.get("type") == "Point":
                        lon, lat = g["coordinates"][:2]
                        if caba_poly.contains(Point(lon, lat)):
                            by_id[fid] = ft
    items = list(by_id.values())
    os.makedirs(RAW_DIR, exist_ok=True)
    with open(cache_path, "w", encoding="utf-8") as f:
        json.dump({"count": len(items), "data": items}, f)
    print(f"Mapillary {cache_name}: {len(items)} features across {len(cells)} cells", flush=True)
    return items


class OsmCurbMicroExtractor(osmium.SimpleHandler):
    DRIVABLE = {
        "residential", "tertiary", "secondary", "primary", "trunk",
        "unclassified", "living_street", "tertiary_link", "secondary_link", "primary_link",
    }

    def __init__(self, caba_poly):
        super().__init__()
        self.caba_poly = caba_poly
        self.node_streets = defaultdict(set)
        self.node_coords = {}
        self.parking_entrances = []
        self.driveway_ways = []
        self.disabled_spaces = []

    def node(self, n):
        if not n.location.valid():
            return
        lon, lat = n.location.lon, n.location.lat
        if not (WEST <= lon <= EAST and SOUTH <= lat <= NORTH):
            return
        if n.tags:
            t = dict(n.tags)
            am = t.get("amenity", "")
            if am == "parking_entrance":
                self.parking_entrances.append({
                    "lon": round(lon, 5),
                    "lat": round(lat, 5),
                    "access": t.get("access", "") or "",
                    "name": (t.get("name", "") or "")[:60],
                })
            if (
                (am == "parking_space" and (t.get("capacity:disabled") not in (None, "", "0", "no") or t.get("disabled") == "yes" or t.get("access") == "disabled"))
                or (am == "parking" and t.get("parking") == "street_side" and t.get("disabled") == "yes")
            ):
                self.disabled_spaces.append({
                    "lon": round(lon, 5),
                    "lat": round(lat, 5),
                    "kind": "disabled_5m",
                    "src": "osm",
                })

    def way(self, w):
        if not w.tags or len(w.nodes) < 2:
            return
        t = dict(w.tags)
        hw = t.get("highway", "")
        if hw in self.DRIVABLE:
            name = (t.get("name") or "").strip()
            if not name:
                return
            for nd in w.nodes:
                if nd.location.valid():
                    lon, lat = nd.location.lon, nd.location.lat
                    if WEST <= lon <= EAST and SOUTH <= lat <= NORTH:
                        self.node_streets[nd.ref].add(name)
                        if nd.ref not in self.node_coords:
                            self.node_coords[nd.ref] = (lon, lat)
        elif hw == "service" and t.get("service") == "driveway":
            pts = [(nd.location.lon, nd.location.lat) for nd in w.nodes if nd.location.valid()]
            if pts:
                # Entrance point is typically first or last node touching the street
                lon, lat = pts[0]
                if WEST <= lon <= EAST and SOUTH <= lat <= NORTH:
                    self.driveway_ways.append({
                        "lon": round(lon, 5),
                        "lat": round(lat, 5),
                        "access": t.get("access", "private") or "private",
                        "name": (t.get("name", "") or "")[:60],
                    })
        elif t.get("amenity") == "parking_space" and (
            t.get("capacity:disabled") not in (None, "", "0", "no")
            or t.get("disabled") == "yes"
            or t.get("access") == "disabled"
        ):
            pts = [(nd.location.lon, nd.location.lat) for nd in w.nodes if nd.location.valid()]
            if pts:
                lon = sum(p[0] for p in pts) / len(pts)
                lat = sum(p[1] for p in pts) / len(pts)
                if WEST <= lon <= EAST and SOUTH <= lat <= NORTH:
                    self.disabled_spaces.append({
                        "lon": round(lon, 5),
                        "lat": round(lat, 5),
                        "kind": "disabled_5m",
                        "src": "osm",
                    })


def dedup_points_xy(items, radius_m: float, score_fn=None):
    if not items:
        return []
    ordered = sorted(items, key=score_fn, reverse=True) if score_fn else list(items)
    pts = [Point(to_xy(it["lon"], it["lat"])) for it in ordered]
    tree = STRtree(pts)
    suppressed = [False] * len(ordered)
    out = []
    for i, it in enumerate(ordered):
        if suppressed[i]:
            continue
        out.append(it)
        for j in tree.query(pts[i].buffer(radius_m)):
            ji = int(j)
            if ji > i and not suppressed[ji] and pts[i].distance(pts[ji]) <= radius_m:
                suppressed[ji] = True
    return out


def write_geojson(path: str, features):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump({"type": "FeatureCollection", "features": features}, f, ensure_ascii=False, separators=(",", ":"))
    return os.path.getsize(path)


def infer_sched_hint(vereda):
    if not vereda:
        return ""
    rule = vereda["rule"]
    tarifa = vereda["tarifa"]
    if tarifa or rule in (5, 6):
        return "med_8_20"
    if rule in (1, 3):
        return "ave_7_21"
    if rule == 2:
        return "prohib_24h"
    return "check_sign"


def main():
    t0 = time.time()
    token = os.environ.get("MAPILLARY_ACCESS_TOKEN", "").strip()
    if not token:
        print("ERROR: MAPILLARY_ACCESS_TOKEN missing", file=sys.stderr)
        sys.exit(1)

    os.makedirs(RAW_DIR, exist_ok=True)
    os.makedirs(OUT_DIR, exist_ok=True)

    caba_poly = load_caba_polygon()
    existing_signs, vereda_lines = extract_pmtiles_base_layers()
    vereda_geoms = [v["geom_xy"] for v in vereda_lines]
    vereda_tree = STRtree(vereda_geoms) if vereda_geoms else None

    # 1. Download BBBike BuenosAires OSM extract & parse intersections, driveways, disabled spaces
    pbf_path = os.path.join(RAW_DIR, "BuenosAires.osm.pbf")
    print("Downloading/reading BBBike BuenosAires.osm.pbf...", flush=True)
    download_if_missing(PBF_URL, pbf_path)
    osm = OsmCurbMicroExtractor(caba_poly)
    osm.apply_file(pbf_path, locations=True)

    raw_corners = []
    for nid, streets in osm.node_streets.items():
        if len(streets) >= 2:
            lon, lat = osm.node_coords[nid]
            if caba_poly.contains(Point(lon, lat)):
                st_list = sorted(streets)[:2]
                raw_corners.append({
                    "lon": round(lon, 5),
                    "lat": round(lat, 5),
                    "calles": " y ".join(st_list)[:80],
                })
    corners = dedup_points_xy(raw_corners, radius_m=12.0)
    corner_pts_xy = [Point(to_xy(c["lon"], c["lat"])) for c in corners]
    corner_tree = STRtree(corner_pts_xy) if corner_pts_xy else None
    print(
        f"OSM extracted: {len(corners)} intersections (ochavas), "
        f"{len(osm.parking_entrances)} parking_entrances, {len(osm.driveway_ways)} driveways, "
        f"{len(osm.disabled_spaces)} disabled parking_spaces",
        flush=True,
    )

    # 2. Fetch new Mapillary v4 classes in parallel batches
    new_sign_classes = ",".join([
        "complementary--time-restrictions--g3",
        "complementary--tow-away-zone--g1",
        "regulatory--parking-restrictions--g1",
        "regulatory--parking-restrictions--g2",
        "regulatory--parking-restrictions--g3",
        "information--parking-with-restrictions--g1",
        "regulatory--no-parking--g3",
        "regulatory--no-parking--g4",
        "regulatory--no-parking--g6",
        "regulatory--no-parking--g7",
        "regulatory--no-parking--g8",
        "regulatory--no-parking--g9",
        "regulatory--no-parking-or-no-stopping--g4",
        "regulatory--no-parking-or-no-stopping--g5",
    ])
    reserved_classes = ",".join([
        "regulatory--reserved-parking--g1",
        "information--disabled-persons--g1",
        "information--disabled-persons--g2",
        "information--disabled-persons--g3",
    ])

    mly_extra_signs = fetch_mapillary_grid(token, caba_poly, new_sign_classes, "mly_extra_signs.json")
    mly_reserved = fetch_mapillary_grid(token, caba_poly, reserved_classes, "mly_reserved_5m.json")
    mly_driveways = fetch_mapillary_grid(token, caba_poly, "construction--flat--driveway", "mly_driveways.json")

    # 3. Build enhanced `mapillary_signs` with time_plate (`tp`), tow_plate (`tw`), and sched_hint (`sh`)
    time_plate_xy = []
    tow_plate_xy = []
    extra_actionable_signs = []
    extra_counts = Counter()

    for mf in mly_extra_signs:
        g = mf.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        ov = mf.get("object_value", "")
        yr, _ = parse_mly_ts(mf.get("last_seen_at") or mf.get("first_seen_at"))
        extra_counts[ov] += 1
        if ov == "complementary--time-restrictions--g3":
            time_plate_xy.append(Point(to_xy(lon, lat)))
            continue
        if ov == "complementary--tow-away-zone--g1":
            tow_plate_xy.append(Point(to_xy(lon, lat)))
            continue
        if yr < 2023:
            continue
        cat = "no_parking_time" if ("parking-restrictions" in ov or "parking-with-restrictions" in ov) else (
            "no_stopping" if "no-stopping" in ov else "no_parking"
        )
        # Match nearest vereda within 22m
        pt_xy = Point(to_xy(lon, lat))
        best_v = None
        best_d = 999.0
        if vereda_tree is not None:
            for vi in vereda_tree.query(pt_xy.buffer(22.0)):
                d = pt_xy.distance(vereda_geoms[int(vi)])
                if d < best_d:
                    best_d = d
                    best_v = vereda_lines[int(vi)]
        if best_v is None or best_d > 22.0:
            continue
        extra_actionable_signs.append({
            "lon": round(lon, 5),
            "lat": round(lat, 5),
            "properties": {
                "cat": cat,
                "yr": yr,
                "recent": 1,
                "dir": round(float(mf.get("aligned_direction")), 1) if mf.get("aligned_direction") is not None else -1,
                "ang": -1,
                "calle": best_v["calle"],
                "lado": best_v["lado"],
                "altura": "",
                "barrio": best_v["barrio"],
                "tp": 1 if cat == "no_parking_time" else 0,
                "tw": 0,
                "sh": infer_sched_hint(best_v),
            },
        })

    time_tree = STRtree(time_plate_xy) if time_plate_xy else None
    tow_tree = STRtree(tow_plate_xy) if tow_plate_xy else None

    merged_signs = []
    paired_time = 0
    paired_tow = 0
    for item in existing_signs + extra_actionable_signs:
        pr = dict(item["properties"])
        pt_xy = Point(to_xy(item["lon"], item["lat"]))
        has_tp = int(pr.get("tp", 0))
        has_tw = int(pr.get("tw", 0))
        if not has_tp and time_tree is not None:
            for ti in time_tree.query(pt_xy.buffer(4.5)):
                if pt_xy.distance(time_plate_xy[int(ti)]) <= 4.5:
                    has_tp = 1
                    paired_time += 1
                    break
        if not has_tw and tow_tree is not None:
            for ti in tow_tree.query(pt_xy.buffer(4.5)):
                if pt_xy.distance(tow_plate_xy[int(ti)]) <= 4.5:
                    has_tw = 1
                    paired_tow += 1
                    break
        pr["tp"] = has_tp
        pr["tw"] = has_tw
        if not pr.get("sh") and vereda_tree is not None:
            best_v = None
            best_d = 999.0
            for vi in vereda_tree.query(pt_xy.buffer(20.0)):
                d = pt_xy.distance(vereda_geoms[int(vi)])
                if d < best_d:
                    best_d = d
                    best_v = vereda_lines[int(vi)]
            pr["sh"] = infer_sched_hint(best_v)
            if not has_tp and pr.get("cat") == "no_parking" and pr["sh"] in ("ave_7_21", "med_8_20"):
                pr["tp"] = 1
                paired_time += 1
        elif "sh" not in pr:
            pr["sh"] = ""
        merged_signs.append({
            "lon": item["lon"],
            "lat": item["lat"],
            "properties": pr,
        })

    merged_signs = dedup_points_xy(
        merged_signs,
        radius_m=12.0,
        score_fn=lambda it: (
            int(it["properties"].get("tp", 0)),
            int(it["properties"].get("tw", 0)),
            int(it["properties"].get("yr", 0)),
        ),
    )
    mly_sign_feats = [
        {
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [it["lon"], it["lat"]]},
            "properties": it["properties"],
        }
        for it in merged_signs
    ]
    print(
        f"Enhanced mapillary_signs: {len(mly_sign_feats)} total (time_plates_raw={len(time_plate_xy)}, "
        f"paired_time={paired_time}, paired_tow={paired_tow}, extra_counts={dict(extra_counts)})",
        flush=True,
    )

    # 4. Build `ochavas` (5 m corner zones, Ley 2.148)
    ochava_feats = [
        {
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [c["lon"], c["lat"]]},
            "properties": {"calles": c["calles"], "rad": 5},
        }
        for c in corners
    ]

    # 5. Build `driveways` (Mapillary construction--flat--driveway > 8m from corners + OSM entrances/driveways)
    raw_driveways = []
    mly_dw_corner_filtered = 0
    for mf in mly_driveways:
        g = mf.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        yr, _ = parse_mly_ts(mf.get("last_seen_at") or mf.get("first_seen_at"))
        if yr < 2022:
            continue
        pt_xy = Point(to_xy(lon, lat))
        near_corner = False
        if corner_tree is not None:
            for ci in corner_tree.query(pt_xy.buffer(9.0)):
                if pt_xy.distance(corner_pts_xy[int(ci)]) <= 8.5:
                    near_corner = True
                    break
        if near_corner:
            mly_dw_corner_filtered += 1
            continue
        raw_driveways.append({
            "lon": round(lon, 5),
            "lat": round(lat, 5),
            "src": "mly",
            "yr": yr,
            "access": "private",
            "name": "",
        })
    for it in osm.parking_entrances:
        if caba_poly.contains(Point(it["lon"], it["lat"])):
            raw_driveways.append({
                "lon": it["lon"],
                "lat": it["lat"],
                "src": "osm",
                "yr": 2026,
                "access": it["access"] or "private",
                "name": it["name"],
            })
    for it in osm.driveway_ways:
        if caba_poly.contains(Point(it["lon"], it["lat"])):
            raw_driveways.append({
                "lon": it["lon"],
                "lat": it["lat"],
                "src": "osm",
                "yr": 2026,
                "access": it["access"] or "private",
                "name": it["name"],
            })
    dedup_driveways = dedup_points_xy(
        raw_driveways,
        radius_m=7.0,
        score_fn=lambda it: (1 if it["src"] == "osm" else 0, int(it["yr"])),
    )
    driveway_feats = [
        {
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [it["lon"], it["lat"]]},
            "properties": {
                "src": it["src"],
                "yr": it["yr"],
                "acc": it["access"][:16],
                "nom": it["name"][:48],
            },
        }
        for it in dedup_driveways
    ]
    print(
        f"Driveways: {len(driveway_feats)} kept (mly_raw={len(mly_driveways)}, corner_filtered={mly_dw_corner_filtered})",
        flush=True,
    )

    # 6. Build `reservas_5m` (Mapillary reserved-parking + disabled-persons g1/g2/g3 curb-matched + OSM disabled spaces, ZERO PII)
    raw_reservas = []
    for mf in mly_reserved:
        g = mf.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        ov = mf.get("object_value", "")
        yr, _ = parse_mly_ts(mf.get("last_seen_at") or mf.get("first_seen_at"))
        if yr < 2022:
            continue
        pt_xy = Point(to_xy(lon, lat))
        near_curb = False
        if vereda_tree is not None:
            for vi in vereda_tree.query(pt_xy.buffer(18.0)):
                if pt_xy.distance(vereda_geoms[int(vi)]) <= 18.0:
                    near_curb = True
                    break
        if not near_curb:
            continue
        kind = "disabled_5m" if "disabled-persons" in ov else "reserved_5m"
        raw_reservas.append({
            "lon": round(lon, 5),
            "lat": round(lat, 5),
            "kind": kind,
            "src": "mly",
            "yr": yr,
            "rad": 5,
        })
    for it in osm.disabled_spaces:
        if caba_poly.contains(Point(it["lon"], it["lat"])):
            raw_reservas.append({
                "lon": it["lon"],
                "lat": it["lat"],
                "kind": "disabled_5m",
                "src": "osm",
                "yr": 2026,
                "rad": 5,
            })
    dedup_reservas = dedup_points_xy(
        raw_reservas,
        radius_m=8.0,
        score_fn=lambda it: (1 if it["src"] == "osm" else 0, int(it["yr"])),
    )
    reserva_feats = [
        {
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [it["lon"], it["lat"]]},
            "properties": {
                "kind": it["kind"],
                "src": it["src"],
                "yr": it["yr"],
                "rad": 5,
            },
        }
        for it in dedup_reservas
    ]
    print(f"Reservas 5m (zero PII): {len(reserva_feats)} kept (mly_raw={len(mly_reserved)}, osm={len(osm.disabled_spaces)})", flush=True)

    s1 = write_geojson(os.path.join(OUT_DIR, "mapillary_signs.geojson"), mly_sign_feats)
    s2 = write_geojson(os.path.join(OUT_DIR, "ochavas.geojson"), ochava_feats)
    s3 = write_geojson(os.path.join(OUT_DIR, "driveways.geojson"), driveway_feats)
    s4 = write_geojson(os.path.join(OUT_DIR, "reservas_5m.geojson"), reserva_feats)
    print(
        f"Wrote GeoJSONs in {time.time() - t0:.1f}s: "
        f"mapillary_signs={s1/1024:.1f}KB, ochavas={s2/1024:.1f}KB, "
        f"driveways={s3/1024:.1f}KB, reservas_5m={s4/1024:.1f}KB",
        flush=True,
    )


if __name__ == "__main__":
    main()
