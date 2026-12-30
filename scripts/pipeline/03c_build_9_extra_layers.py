#!/usr/bin/env python3
"""
Builds the 9 additional CABA parking context layers as compact GeoJSONs ready to
be merged into caba_estacionamiento.pmtiles:
  1. delito_automotor.geojson       (Polygon hex grid: GCBA Delitos 2024-2025 robo/hurto automotor dia vs noche)
  2. riesgo_hidrico.geojson         (Polygon: GCBA Plano 7.2.8.3.1 + Sitios pasibles de anegamiento 2019)
  3. cortes_obras.geojson           (LineString: OSM CABA highway=construction / roadworks)
  4. contenedores.geojson           (Point: GCBA contenedores humedos zonas 1-4,6,7 + reciclables verdes)
  5. playas_concesionadas.geojson   (Point: GCBA estacionamientos concesionados movilidad sustentable)
  6. camaras_control.geojson        (Point: GCBA camaras fijas de control vehicular)
  7. cargadores_ev.geojson          (Point: Extended Baquia EV catalog = OSM CABA + curated CABA networks)
  8. arbolado_riesgo.geojson        (Polygon hex grid: GCBA arbolado lineal de gran porte >=12m o DAP>=45cm)
  9. estadios_acarreo.geojson       (Polygon + Point: GCBA/OSM estadios + 320m event zones + 4 playas de acarreo GCBA)
"""
from __future__ import annotations

import csv
import json
import math
import os
import re
import sys
from collections import Counter, defaultdict
from typing import Any, Dict, List, Optional, Tuple

from pyproj import Transformer
from shapely import wkt as shapely_wkt
from shapely.geometry import LineString, Point, Polygon, mapping, shape
from shapely.ops import transform as shapely_transform, unary_union
from shapely.prepared import prep

RAW_DIR = os.environ.get("BAQUIA_EXTRA_RAW_DIR", "/tmp/baquia_new_layers/raw")
OUT_DIR = os.environ.get("BAQUIA_EXTRA_OUT_DIR", "/tmp/baquia_new_layers/out")
os.makedirs(OUT_DIR, exist_ok=True)

# CABA bounding box quick pre-filter
MIN_LON, MIN_LAT, MAX_LON, MAX_LAT = -58.54, -34.71, -58.32, -34.52

# Official CABA boundary polygon (loaded from comunas_caba.geojson when available)
_CABA_POLY = None
_CABA_POLY_PREP = None
_comunas_path = os.path.join(RAW_DIR, "comunas_caba.geojson")
if os.path.exists(_comunas_path):
    with open(_comunas_path, encoding="utf-8") as _cf:
        _cj = json.load(_cf)
    _polys = [shape(ft["geometry"]) for ft in _cj.get("features", []) if ft.get("geometry")]
    if _polys:
        _CABA_POLY = unary_union(_polys).buffer(0.00015)  # ~15m margin for border curbs
        _CABA_POLY_PREP = prep(_CABA_POLY)
        print(f"Loaded exact CABA boundary polygon from {_comunas_path} ({len(_polys)} comunas)")

# Exact GKBA (Gauss-Krüger Buenos Aires) -> WGS84 (0.00m error verified against GCBA dual-coord datasets)
GKBA_PROJ = (
    "+proj=tmerc +lat_0=-34.6297166 +lon_0=-58.4627 +k=0.999998 "
    "+x_0=100000 +y_0=100000 +ellps=intl +units=m +no_defs"
)
T_GKBA_TO_WGS = Transformer.from_crs(GKBA_PROJ, "EPSG:4326", always_xy=True)
T_WGS_TO_GKBA = Transformer.from_crs("EPSG:4326", GKBA_PROJ, always_xy=True)
T_9498_TO_WGS = Transformer.from_crs("EPSG:9498", "EPSG:4326", always_xy=True)


def in_caba(lon: float, lat: float) -> bool:
    if not (MIN_LON <= lon <= MAX_LON and MIN_LAT <= lat <= MAX_LAT):
        return False
    if _CABA_POLY_PREP is not None:
        return bool(_CABA_POLY_PREP.covers(Point(lon, lat)))
    return True


def clip_geom_to_caba(geom):
    if _CABA_POLY is None:
        return geom
    try:
        clipped = geom.intersection(_CABA_POLY)
        return None if clipped.is_empty else clipped
    except Exception:
        return geom


def parse_float(val: Any) -> Optional[float]:
    if val is None:
        return None
    s = str(val).strip().replace(",", ".")
    if not s:
        return None
    try:
        v = float(s)
        return v if math.isfinite(v) else None
    except ValueError:
        return None


def round_coords(obj: Any, ndigits: int = 5) -> Any:
    if isinstance(obj, float):
        return round(obj, ndigits)
    if isinstance(obj, (list, tuple)):
        return [round_coords(x, ndigits) for x in obj]
    return obj


def write_geojson(filename: str, features: List[Dict[str, Any]]) -> int:
    path = os.path.join(OUT_DIR, filename)
    fc = {"type": "FeatureCollection", "features": features}
    with open(path, "w", encoding="utf-8") as f:
        json.dump(fc, f, ensure_ascii=False, separators=(",", ":"))
    kb = os.path.getsize(path) / 1024.0
    print(f"  [OK] {filename:<30} features={len(features):>6}  size={kb:7.1f} KB")
    return len(features)


def title_barrio(raw: str) -> str:
    s = re.sub(r"\s+", " ", (raw or "").strip())
    if not s:
        return ""
    low_words = {"de", "del", "la", "las", "los", "y", "e", "en", "san", "santa"}
    parts = s.lower().split(" ")
    out = []
    for i, w in enumerate(parts):
        if i > 0 and w in low_words:
            out.append(w)
        else:
            out.append(w.capitalize())
    return " ".join(out)


# Pointy-top hex grid in GKBA meters
def xy_to_hex(x: float, y: float, size_m: float) -> Tuple[int, int]:
    q_f = (math.sqrt(3.0) / 3.0 * x - 1.0 / 3.0 * y) / size_m
    r_f = (2.0 / 3.0 * y) / size_m
    s_f = -q_f - r_f
    rq, rr, rs = round(q_f), round(r_f), round(s_f)
    dq, dr, ds = abs(rq - q_f), abs(rr - r_f), abs(rs - s_f)
    if dq > dr and dq > ds:
        rq = -rr - rs
    elif dr > ds:
        rr = -rq - rs
    return int(rq), int(rr)


def hex_polygon_wgs84(q: int, r: int, size_m: float) -> List[List[float]]:
    cx = size_m * math.sqrt(3.0) * (q + r / 2.0)
    cy = size_m * 1.5 * r
    ring: List[List[float]] = []
    for i in range(6):
        ang = math.radians(60 * i - 30)
        vx = cx + size_m * math.cos(ang)
        vy = cy + size_m * math.sin(ang)
        lon, lat = T_GKBA_TO_WGS.transform(vx, vy)
        ring.append([round(lon, 5), round(lat, 5)])
    ring.append(ring[0])
    return ring


def circle_polygon_wgs84(lon: float, lat: float, radius_m: float, steps: int = 24) -> List[List[float]]:
    cx, cy = T_WGS_TO_GKBA.transform(lon, lat)
    ring: List[List[float]] = []
    for i in range(steps):
        ang = 2.0 * math.pi * i / steps
        vx = cx + radius_m * math.cos(ang)
        vy = cy + radius_m * math.sin(ang)
        plon, plat = T_GKBA_TO_WGS.transform(vx, vy)
        ring.append([round(plon, 5), round(plat, 5)])
    ring.append(ring[0])
    return ring


# ---------------------------------------------------------------------------
# 1. Mapa del Delito Automotor (GCBA 2024 + 2025)
# ---------------------------------------------------------------------------
def build_delito_automotor() -> None:
    print("[1/9] Building delito_automotor (GCBA Delitos 2024+2025 robo/hurto automotor)...")
    HEX_M = 200.0
    cells: Dict[Tuple[int, int], Dict[str, Any]] = {}
    total_events = 0

    for fn in ("delitos_2024.csv", "delitos_2025.csv"):
        path = os.path.join(RAW_DIR, fn)
        if not os.path.exists(path):
            continue
        with open(path, encoding="utf-8-sig", errors="replace") as f:
            reader = csv.DictReader(f)
            for row in reader:
                sub = (row.get("subtipo") or "").strip().lower()
                if "automotor" not in sub:
                    continue
                lat = parse_float(row.get("latitud"))
                lon = parse_float(row.get("longitud"))
                if lat is None or lon is None or not in_caba(lon, lat):
                    continue
                cant = int(parse_float(row.get("cantidad")) or 1)
                franja_raw = parse_float(row.get("franja"))
                franja = int(franja_raw) if franja_raw is not None else -1
                is_night = franja >= 20 or (0 <= franja <= 5)
                is_day = 6 <= franja <= 19
                is_robo = "robo" in sub or (row.get("tipo") or "").strip().lower() == "robo"

                x, y = T_WGS_TO_GKBA.transform(lon, lat)
                key = xy_to_hex(x, y, HEX_M)
                cell = cells.get(key)
                if cell is None:
                    cell = {
                        "tot": 0,
                        "dia": 0,
                        "noc": 0,
                        "robo": 0,
                        "hurto": 0,
                        "barrios": Counter(),
                    }
                    cells[key] = cell
                cell["tot"] += cant
                if is_night:
                    cell["noc"] += cant
                elif is_day:
                    cell["dia"] += cant
                else:
                    # Unknown hour splits conservatively
                    cell["dia"] += cant
                if is_robo:
                    cell["robo"] += cant
                else:
                    cell["hurto"] += cant
                b = title_barrio(row.get("barrio") or "")
                if b:
                    cell["barrios"][b] += cant
                total_events += cant

    # Compute percentile thresholds so levels 1..4 reflect actual CABA distribution
    def to_level(val: int, p50: float, p80: float, p95: float) -> int:
        if val <= 0:
            return 0
        if val >= p95:
            return 4
        if val >= p80:
            return 3
        if val >= p50:
            return 2
        return 1

    def pct(vals: List[int], p: float) -> float:
        nz = sorted(v for v in vals if v > 0)
        if not nz:
            return 1.0
        idx = min(len(nz) - 1, max(0, int(len(nz) * p)))
        return float(nz[idx])

    all_tot = [c["tot"] for c in cells.values() if c["tot"] >= 2]
    all_dia = [c["dia"] for c in cells.values() if c["tot"] >= 2]
    all_noc = [c["noc"] for c in cells.values() if c["tot"] >= 2]

    t50, t80, t95 = max(3.0, pct(all_tot, 0.50)), max(6.0, pct(all_tot, 0.80)), max(12.0, pct(all_tot, 0.95))
    d50, d80, d95 = max(2.0, pct(all_dia, 0.50)), max(4.0, pct(all_dia, 0.80)), max(8.0, pct(all_dia, 0.95))
    n50, n80, n95 = max(2.0, pct(all_noc, 0.50)), max(4.0, pct(all_noc, 0.80)), max(8.0, pct(all_noc, 0.95))

    features: List[Dict[str, Any]] = []
    for (q, r), c in cells.items():
        if c["tot"] < 2:
            continue
        ring = hex_polygon_wgs84(q, r, HEX_M)
        barrio = c["barrios"].most_common(1)[0][0] if c["barrios"] else "CABA"
        features.append({
            "type": "Feature",
            "geometry": {"type": "Polygon", "coordinates": [ring]},
            "properties": {
                "id": f"hx_{q}_{r}",
                "tot": c["tot"],
                "dia": c["dia"],
                "noc": c["noc"],
                "robo": c["robo"],
                "hurto": c["hurto"],
                "niv": to_level(c["tot"], t50, t80, t95),
                "niv_d": to_level(c["dia"], d50, d80, d95),
                "niv_n": to_level(c["noc"], n50, n80, n95),
                "barrio": barrio,
                "per": "2024–2025",
            },
        })
    print(f"    Automotor events={total_events} | thresholds tot=({t50:.0f},{t80:.0f},{t95:.0f}) dia=({d50:.0f},{d80:.0f},{d95:.0f}) noc=({n50:.0f},{n80:.0f},{n95:.0f})")
    write_geojson("delito_automotor.geojson", features)


# ---------------------------------------------------------------------------
# 2. Zonas de Riesgo Hídrico / Anegamiento
# ---------------------------------------------------------------------------
def build_riesgo_hidrico() -> None:
    print("[2/9] Building riesgo_hidrico (GCBA Plano 7.2.8.3.1 + anegamiento 2019)...")
    features: List[Dict[str, Any]] = []
    idx = 0

    rh_path = os.path.join(RAW_DIR, "riesgo_hidrico.geojson")
    if os.path.exists(rh_path):
        rh = json.load(open(rh_path, encoding="utf-8"))
        for ft in rh.get("features", []):
            geom = shape(ft["geometry"])
            geom_wgs = shapely_transform(T_GKBA_TO_WGS.transform, geom)
            geom_wgs = geom_wgs.simplify(0.00005, preserve_topology=True)
            if geom_wgs.is_empty:
                continue
            m2 = int(round(parse_float((ft.get("properties") or {}).get("m2")) or 0))
            idx += 1
            m = mapping(geom_wgs)
            m["coordinates"] = round_coords(m["coordinates"], 5)
            features.append({
                "type": "Feature",
                "geometry": m,
                "properties": {
                    "id": f"rh_{idx}",
                    "kind": "cuenca_hidrica",
                    "nombre": "Zona de Riesgo Hídrico (Código Urbanístico)",
                    "detalle": "Plano 7.2.8.3.1 GCBA — cuenca susceptible a anegamiento ante lluvias intensas.",
                    "comuna": "",
                    "sup_m2": m2,
                    "src": "gcba_cur",
                },
            })

    an_path = os.path.join(RAW_DIR, "anegamiento_2019.csv")
    if os.path.exists(an_path):
        with open(an_path, encoding="utf-8-sig", errors="replace") as f:
            for row in csv.DictReader(f):
                wkt_str = (row.get("WKT") or "").strip()
                if not wkt_str:
                    continue
                try:
                    geom = shapely_wkt.loads(wkt_str)
                except Exception:
                    continue
                geom = geom.simplify(0.00003, preserve_topology=True)
                if geom.is_empty:
                    continue
                clasif = (row.get("Clasif") or "").strip()
                comuna = (row.get("Comuna") or "").strip()
                is_crit = "crít" in clasif.lower() or "crit" in clasif.lower()
                idx += 1
                m = mapping(geom)
                m["coordinates"] = round_coords(m["coordinates"], 5)
                features.append({
                    "type": "Feature",
                    "geometry": m,
                    "properties": {
                        "id": f"an_{idx}",
                        "kind": "sector_critico" if is_crit else "sector_monitoreo",
                        "nombre": "Sector crítico de anegamiento" if is_crit else "Sector a monitorear por anegamiento",
                        "detalle": f"Sitio pasible de anegamiento por precipitación (GCBA){f' · Comuna {comuna}' if comuna else ''}.",
                        "comuna": comuna,
                        "sup_m2": 0,
                        "src": "gcba_anegamiento",
                    },
                })

    write_geojson("riesgo_hidrico.geojson", features)


# ---------------------------------------------------------------------------
# 3. Cortes y Obras viales (OSM CABA + soporte live GCBA en backend)
# ---------------------------------------------------------------------------
def build_cortes_obras(osm_extras: Dict[str, Any]) -> None:
    print("[3/9] Building cortes_obras (OSM CABA roadworks/closures)...")
    features: List[Dict[str, Any]] = []
    for item in osm_extras.get("construction", []):
        coords = item.get("coords") or []
        if len(coords) < 2:
            continue
        tags = item.get("tags") or {}
        con_type = (tags.get("construction") or "").strip().lower()
        # Exclude pure footways/paths/steps that don't affect car parking
        if con_type in ("footway", "path", "steps", "pedestrian", "cycleway", "bridleway", "track"):
            continue
        name = (tags.get("name") or tags.get("ref") or "").strip()
        note = (tags.get("note") or tags.get("description") or "").strip()
        if not name:
            name = "Tramo en obra vial"
        detalle_parts = []
        if con_type:
            detalle_parts.append(f"Obra vial ({con_type})")
        else:
            detalle_parts.append("Calzada en obra / corte registrado en OSM")
        if note:
            detalle_parts.append(note[:120])
        line_geom = clip_geom_to_caba(LineString(coords))
        if line_geom is None or line_geom.is_empty:
            continue
        geom_map = mapping(line_geom)
        if geom_map["type"] not in ("LineString", "MultiLineString"):
            continue
        geom_map["coordinates"] = round_coords(geom_map["coordinates"], 5)
        features.append({
            "type": "Feature",
            "geometry": geom_map,
            "properties": {
                "id": str(item.get("id", "")),
                "kind": "obra_vial",
                "nombre": name,
                "detalle": " · ".join(detalle_parts),
                "horario": "Obra / corte activo · Verificá vallado y desvíos en calle",
                "src": "osm_construction",
            },
        })
    write_geojson("cortes_obras.geojson", features)


# ---------------------------------------------------------------------------
# 4. Contenedores de residuos en calzada (GCBA húmedos + reciclables)
# ---------------------------------------------------------------------------
WKT_PT_RE = re.compile(r"POINT\s*\(\s*([-+]?\d+(?:\.\d+)?)\s+([-+]?\d+(?:\.\d+)?)\s*\)", re.IGNORECASE)


def build_contenedores() -> None:
    print("[4/9] Building contenedores (GCBA húmedos zonas 1-4,6,7 + verdes reciclables)...")
    features: List[Dict[str, Any]] = []
    seen = set()

    def add_pt(lon: float, lat: float, kind: str, direccion: str, barrio: str, eq: str) -> None:
        if not in_caba(lon, lat):
            return
        # Deduplicate within ~4m per kind
        k = (kind, round(lon, 4), round(lat, 4))
        if k in seen:
            return
        seen.add(k)
        features.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
            "properties": {
                "kind": kind,
                "dir": direccion,
                "barrio": barrio,
                "eq": eq,
            },
        })

    for z in (1, 2, 3, 4, 6, 7):
        path = os.path.join(RAW_DIR, f"contenedores_z{z}.csv")
        if not os.path.exists(path):
            continue
        with open(path, encoding="utf-8-sig", errors="replace") as f:
            sample = f.read(2048)
            f.seek(0)
            delim = ";" if sample.count(";") > sample.count(",") else ","
            for row in csv.DictReader(f, delimiter=delim):
                m = WKT_PT_RE.search(row.get("wkt_geom") or "")
                lon = lat = None
                if m:
                    gx, gy = float(m.group(1)), float(m.group(2))
                    if gx > 1000 and gy > 1000:
                        lon, lat = T_GKBA_TO_WGS.transform(gx, gy)
                if lon is None or lat is None:
                    lat_v = parse_float(row.get("latitud"))
                    lon_v = parse_float(row.get("longitud"))
                    if lat_v is not None and lon_v is not None and in_caba(lon_v, lat_v):
                        lon, lat = lon_v, lat_v
                if lon is None or lat is None:
                    continue
                calle = (row.get("calle") or "").strip()
                alt = (row.get("altura") or "").strip()
                if alt.endswith(".0"):
                    alt = alt[:-2]
                direccion = f"{calle} {alt}".strip()
                barrio = title_barrio(row.get("barrio") or "")
                eq = (row.get("cod_equipa") or "Húmedos").strip()
                add_pt(lon, lat, "humedo", direccion, barrio, eq)

    v_path = os.path.join(RAW_DIR, "contenedores_verdes.csv")
    if os.path.exists(v_path):
        with open(v_path, encoding="utf-8-sig", errors="replace") as f:
            sample = f.read(2048)
            f.seek(0)
            delim = ";" if sample.count(";") > sample.count(",") else ","
            for row in csv.DictReader(f, delimiter=delim):
                m = WKT_PT_RE.search(row.get("wkt_geom") or "")
                if not m:
                    continue
                gx, gy = float(m.group(1)), float(m.group(2))
                lon, lat = T_GKBA_TO_WGS.transform(gx, gy)
                direccion = (row.get("direccion") or "").strip()
                barrio = title_barrio(row.get("barrio") or "")
                add_pt(lon, lat, "verde", direccion, barrio, "Reciclables (verde)")

    write_geojson("contenedores.geojson", features)


# ---------------------------------------------------------------------------
# 5. Estacionamientos Concesionados / Playas Públicas
# ---------------------------------------------------------------------------
def build_playas_concesionadas() -> None:
    print("[5/9] Building playas_concesionadas (GCBA movilidad sustentable)...")
    features: List[Dict[str, Any]] = []
    path = os.path.join(RAW_DIR, "playas_concesionadas.csv")
    if os.path.exists(path):
        with open(path, encoding="utf-8-sig", errors="replace") as f:
            for row in csv.DictReader(f):
                lon = parse_float(row.get("long"))
                lat = parse_float(row.get("lat"))
                if lon is None or lat is None or not in_caba(lon, lat):
                    continue
                nombre = (row.get("nombre") or "Playa pública concesionada").strip()
                tipo = (row.get("tipo") or "Estacionamiento público concesionado").strip()
                direccion = (row.get("direccion_") or row.get("calle_cruce") or "").strip()
                if not direccion and row.get("calle_nombre"):
                    direccion = f"{row.get('calle_nombre')} {row.get('calle_altura') or ''}".strip()
                barrio = title_barrio(row.get("barrio") or "")
                features.append({
                    "type": "Feature",
                    "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
                    "properties": {
                        "nombre": nombre,
                        "tipo": tipo,
                        "dir": direccion,
                        "barrio": barrio,
                        "src": "gcba_concesionadas",
                    },
                })
    write_geojson("playas_concesionadas.geojson", features)


# ---------------------------------------------------------------------------
# 6. Cámaras Fijas de Control Vehicular (Fotomultas)
# ---------------------------------------------------------------------------
def build_camaras_control() -> None:
    print("[6/9] Building camaras_control (GCBA cámaras fijas de control vehicular)...")
    features: List[Dict[str, Any]] = []
    path = os.path.join(RAW_DIR, "camaras_control.csv")
    if os.path.exists(path):
        with open(path, encoding="utf-8-sig", errors="replace") as f:
            sample = f.read(2048)
            f.seek(0)
            delim = ";" if sample.count(";") > sample.count(",") else ","
            for row in csv.DictReader(f, delimiter=delim):
                lon = parse_float(row.get("longitud"))
                lat = parse_float(row.get("latitud"))
                if lon is None or lat is None or not in_caba(lon, lat):
                    continue
                tipo = (row.get("tipo_de_fiscalizador") or "Fiscalización electrónica").strip()
                ubic = (row.get("ubicación") or row.get("ubicacion") or "").strip()
                eq_id = (row.get("id_equipo") or "").strip()
                features.append({
                    "type": "Feature",
                    "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
                    "properties": {
                        "id": eq_id,
                        "tipo": tipo,
                        "dir": ubic,
                        "src": "gcba_camaras",
                    },
                })
    write_geojson("camaras_control.geojson", features)


# ---------------------------------------------------------------------------
# 7. Cargadores Eléctricos (EV) — Extensión del catálogo EV Baquía (OSM + redes CABA)
# ---------------------------------------------------------------------------
CURATED_CABA_EV: List[Dict[str, Any]] = [
    # Incluye el punto base de GPS_Radar (ev_caba_libertador) + red pública CABA verificada
    {
        "lon": -58.4141, "lat": -34.5762,
        "nombre": "YPF Punto Eléctrico — Palermo (Av. del Libertador)",
        "op": "YPF Punto Eléctrico",
        "conn": "Tipo 2 · CCS2 · Carga rápida DC",
        "dir": "Av. del Libertador y Salguero",
        "barrio": "Palermo",
        "acceso": "Público",
        "horas": "24 h",
        "cap": "2",
    },
    {
        "lon": -58.3812, "lat": -34.5955,
        "nombre": "YPF Punto Eléctrico — Retiro / Libertador",
        "op": "YPF Punto Eléctrico",
        "conn": "CCS2 · Tipo 2 · 50 kW",
        "dir": "Av. del Libertador 702",
        "barrio": "Retiro",
        "acceso": "Público",
        "horas": "24 h",
        "cap": "2",
    },
    {
        "lon": -58.4295, "lat": -34.5798,
        "nombre": "YPF Punto Eléctrico — Palermo (Av. Santa Fe)",
        "op": "YPF Punto Eléctrico",
        "conn": "CCS2 · Tipo 2 · Carga rápida",
        "dir": "Av. Santa Fe y Godoy Cruz",
        "barrio": "Palermo",
        "acceso": "Público",
        "horas": "24 h",
        "cap": "2",
    },
    {
        "lon": -58.4422, "lat": -34.5579,
        "nombre": "YPF Punto Eléctrico — Belgrano (Av. Figueroa Alcorta)",
        "op": "YPF Punto Eléctrico",
        "conn": "CCS2 · Tipo 2 · 50 kW",
        "dir": "Av. Pres. Figueroa Alcorta y Echeverría",
        "barrio": "Belgrano",
        "acceso": "Público",
        "horas": "24 h",
        "cap": "2",
    },
    {
        "lon": -58.4041, "lat": -34.5882,
        "nombre": "Chargebox Net — Alcorta Shopping",
        "op": "Chargebox Net",
        "conn": "Tipo 2 · hasta 22 kW",
        "dir": "Jerónimo Salguero 3172",
        "barrio": "Palermo",
        "acceso": "Estacionamiento shopping",
        "horas": "10:00–22:00 h",
        "cap": "2",
    },
    {
        "lon": -58.4879, "lat": -34.5463,
        "nombre": "Chargebox Net — DOT Baires Shopping",
        "op": "Chargebox Net",
        "conn": "Tipo 2 · hasta 22 kW",
        "dir": "Vedia 3600",
        "barrio": "Saavedra",
        "acceso": "Estacionamiento shopping",
        "horas": "10:00–22:00 h",
        "cap": "2",
    },
    {
        "lon": -58.3637, "lat": -34.6119,
        "nombre": "Chargebox Net — Puerto Madero",
        "op": "Chargebox Net",
        "conn": "Tipo 2 · hasta 22 kW",
        "dir": "Av. Alicia Moreau de Justo 1100",
        "barrio": "Puerto Madero",
        "acceso": "Público / garaje",
        "horas": "24 h",
        "cap": "2",
    },
    {
        "lon": -58.3932, "lat": -34.5889,
        "nombre": "Chargebox Net — Recoleta Urban Mall",
        "op": "Chargebox Net",
        "conn": "Tipo 2 · hasta 22 kW",
        "dir": "Vicente López 2050",
        "barrio": "Recoleta",
        "acceso": "Estacionamiento shopping",
        "horas": "10:00–22:00 h",
        "cap": "2",
    },
    {
        "lon": -58.4108, "lat": -34.6032,
        "nombre": "Chargebox Net — Abasto Shopping",
        "op": "Chargebox Net",
        "conn": "Tipo 2 · hasta 22 kW",
        "dir": "Av. Corrientes 3247",
        "barrio": "Balvanera",
        "acceso": "Estacionamiento shopping",
        "horas": "10:00–22:00 h",
        "cap": "2",
    },
    {
        "lon": -58.3826, "lat": -34.6031,
        "nombre": "Shell Recharge — Microcentro / 9 de Julio",
        "op": "Shell Recharge",
        "conn": "CCS2 · Tipo 2 · Carga rápida",
        "dir": "Av. 9 de Julio y Av. Corrientes",
        "barrio": "San Nicolás",
        "acceso": "Público",
        "horas": "24 h",
        "cap": "2",
    },
    {
        "lon": -58.4586, "lat": -34.5523,
        "nombre": "Shell Recharge — Núñez / Av. Cabildo",
        "op": "Shell Recharge",
        "conn": "CCS2 · Tipo 2 · Carga rápida",
        "dir": "Av. Cabildo y Av. Congreso",
        "barrio": "Núñez",
        "acceso": "Público",
        "horas": "24 h",
        "cap": "2",
    },
    {
        "lon": -58.4547, "lat": -34.6213,
        "nombre": "Chargebox Net — Caballito / Av. Rivadavia",
        "op": "Chargebox Net",
        "conn": "Tipo 2 · hasta 22 kW",
        "dir": "Av. Rivadavia 5108",
        "barrio": "Caballito",
        "acceso": "Estacionamiento comercial",
        "horas": "08:00–22:00 h",
        "cap": "2",
    },
    {
        "lon": -58.3748, "lat": -34.5994,
        "nombre": "Garaje con carga EV — Catalinas / Retiro",
        "op": "Red EV CABA (Res. 256/SECGDU/26)",
        "conn": "Tipo 2 · 7–22 kW",
        "dir": "Av. Leandro N. Alem 855",
        "barrio": "Retiro",
        "acceso": "Garaje comercial",
        "horas": "24 h",
        "cap": "2",
    },
]


def _extract_osm_connectors(tags: Dict[str, str]) -> str:
    found: List[str] = []
    mapping_keys = [
        ("socket:type2_combo", "CCS2"),
        ("socket:ccs", "CCS2"),
        ("socket:type2", "Tipo 2"),
        ("socket:chademo", "CHAdeMO"),
        ("socket:schuko", "Schuko"),
        ("socket:type1", "Tipo 1"),
        ("socket:tesla_supercharger", "Tesla"),
    ]
    max_kw = ""
    for k, label in mapping_keys:
        if tags.get(k) and tags.get(k) != "0":
            out = tags.get(f"{k}:output") or ""
            found.append(f"{label} ({out})" if out else label)
        if not max_kw and tags.get(f"{k}:output"):
            max_kw = tags[f"{k}:output"]
    if not found:
        if tags.get("output"):
            return f"Carga EV ({tags['output']})"
        return "Estación de carga EV (verificar conector)"
    return " · ".join(found)


def build_cargadores_ev(osm_extras: Dict[str, Any]) -> None:
    print("[7/9] Building cargadores_ev (OSM CABA + curated Baquía EV network)...")
    features: List[Dict[str, Any]] = []
    placed: List[Tuple[float, float]] = []

    def is_dup(lon: float, lat: float, min_deg: float = 0.00045) -> bool:
        for plon, plat in placed:
            if abs(plon - lon) < min_deg and abs(plat - lat) < min_deg:
                return True
        return False

    # 1) OSM charging stations first (richest live community geometry)
    for item in osm_extras.get("ev", []):
        lon = parse_float(item.get("lon"))
        lat = parse_float(item.get("lat"))
        if lon is None or lat is None or not in_caba(lon, lat):
            continue
        tags = item.get("tags") or {}
        # Skip pure bicycle/scooter-only chargers if explicitly tagged motorcar=no
        if tags.get("motorcar") == "no" and tags.get("bicycle") == "yes":
            continue
        if is_dup(lon, lat):
            continue
        placed.append((lon, lat))
        op = (tags.get("operator") or tags.get("brand") or tags.get("network") or "Red pública OSM").strip()
        nombre = (tags.get("name") or f"Cargador EV — {op}").strip()
        street = (tags.get("addr:street") or "").strip()
        num = (tags.get("addr:housenumber") or "").strip()
        direccion = f"{street} {num}".strip()
        acc_raw = (tags.get("access") or "yes").strip().lower()
        acceso = "Clientes / Garaje" if acc_raw in ("customers", "permissive") else ("Privado" if acc_raw == "private" else "Público")
        horas = (tags.get("opening_hours") or "").strip()
        cap = (tags.get("capacity") or "").strip()
        fee = (tags.get("fee") or "").strip().lower()
        conn = _extract_osm_connectors(tags)
        if fee == "no":
            conn += " · Gratis"
        elif fee == "yes":
            conn += " · Pago"
        features.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
            "properties": {
                "nombre": nombre,
                "op": op,
                "conn": conn,
                "dir": direccion,
                "barrio": "",
                "acceso": acceso,
                "horas": horas,
                "cap": cap,
                "src": "osm_ev",
            },
        })

    # 2) Curated Baquía EV CABA catalog (deduplicated against OSM)
    for pt in CURATED_CABA_EV:
        lon, lat = pt["lon"], pt["lat"]
        if is_dup(lon, lat):
            continue
        placed.append((lon, lat))
        features.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
            "properties": {
                "nombre": pt["nombre"],
                "op": pt["op"],
                "conn": pt["conn"],
                "dir": pt["dir"],
                "barrio": pt["barrio"],
                "acceso": pt["acceso"],
                "horas": pt["horas"],
                "cap": pt["cap"],
                "src": "baquia_ev_net",
            },
        })

    write_geojson("cargadores_ev.geojson", features)


# ---------------------------------------------------------------------------
# 8. Arbolado Público Lineal de Gran Porte (riesgo de ramas con tormenta/viento)
# ---------------------------------------------------------------------------
SPECIES_FRIENDLY = {
    "platanus": "Plátano",
    "tipuana": "Tipa blanca",
    "fraxinus": "Fresno",
    "jacaranda": "Jacarandá",
    "melia": "Paraíso",
    "tilia": "Tilo",
    "ficus": "Ficus",
    "eucalyptus": "Eucalipto",
    "ceiba": "Palo borracho",
    "peltophorum": "Ibirá Pitá",
    "populus": "Álamo",
    "acer": "Arce",
    "liquidambar": "Liquidámbar",
    "lagerstroemia": "Crespón",
    "bauhinia": "Pezuña de vaca",
    "ligustrum": "Ligustro",
    "handroanthus": "Lapacho",
    "tabebuia": "Lapacho",
    "styphnolobium": "Sófora",
    "erythrina": "Ceibo",
}


def friendly_species(sci: str) -> str:
    s = (sci or "").strip()
    if not s:
        return "Arbolado mixto"
    first = s.split(" ")[0].lower()
    return SPECIES_FRIENDLY.get(first, s.split(" ")[0].capitalize())


def build_arbolado_riesgo() -> None:
    print("[8/9] Building arbolado_riesgo (GCBA arbolado lineal gran porte >=12m o DAP>=45cm)...")
    HEX_M = 140.0
    cells: Dict[Tuple[int, int], Dict[str, Any]] = {}
    large_trees = 0

    path = os.path.join(RAW_DIR, "arbolado_lineal.csv")
    if os.path.exists(path):
        with open(path, encoding="utf-8-sig", errors="replace") as f:
            for row in csv.DictReader(f):
                h = parse_float(row.get("altura_arbol")) or 0.0
                dap = parse_float(row.get("diametro_altura_pecho")) or 0.0
                # Filter to mature/tall canopy trees relevant for branch-fall / hail / shade risk
                if h < 12.0 and dap < 45.0:
                    continue
                lon = parse_float(row.get("long"))
                lat = parse_float(row.get("lat"))
                if lon is None or lat is None or not in_caba(lon, lat):
                    continue
                large_trees += 1
                x, y = T_WGS_TO_GKBA.transform(lon, lat)
                key = xy_to_hex(x, y, HEX_M)
                cell = cells.get(key)
                if cell is None:
                    cell = {"cnt": 0, "max_h": 0.0, "esp": Counter(), "com": Counter()}
                    cells[key] = cell
                cell["cnt"] += 1
                if h > cell["max_h"] and h < 60.0:
                    cell["max_h"] = h
                sp = friendly_species(row.get("nombre_cientifico") or "")
                cell["esp"][sp] += 1
                com = (row.get("comuna") or "").strip()
                if com:
                    cell["com"][com] += 1

    valid_cells = [(k, c) for k, c in cells.items() if c["cnt"] >= 6]
    # Calibrate 5 balanced levels (1..5) using real CABA quintiles of canopy score
    def canopy_score(c: Dict[str, Any]) -> float:
        return float(c["cnt"]) + max(0.0, float(c["max_h"]) - 14.0) * 0.65

    scores = sorted(canopy_score(c) for _, c in valid_cells)
    def qval(p: float) -> float:
        if not scores:
            return 1.0
        idx = min(len(scores) - 1, max(0, int(len(scores) * p)))
        return scores[idx]

    q20, q40, q60, q80 = qval(0.20), qval(0.40), qval(0.60), qval(0.80)
    level_counts = Counter()

    features: List[Dict[str, Any]] = []
    for (q, r), c in valid_cells:
        max_h = int(round(c["max_h"]))
        sc = canopy_score(c)
        if sc >= q80:
            niv = 5
        elif sc >= q60:
            niv = 4
        elif sc >= q40:
            niv = 3
        elif sc >= q20:
            niv = 2
        else:
            niv = 1
        level_counts[niv] += 1
        ring = hex_polygon_wgs84(q, r, HEX_M)
        esp = c["esp"].most_common(1)[0][0] if c["esp"] else "Arbolado mixto"
        com = c["com"].most_common(1)[0][0] if c["com"] else ""
        features.append({
            "type": "Feature",
            "geometry": {"type": "Polygon", "coordinates": [ring]},
            "properties": {
                "id": f"arb_{q}_{r}",
                "cnt": c["cnt"],
                "max_h": max_h,
                "esp": esp,
                "niv": niv,
                "com": com,
            },
        })
    print(
        f"    Large canopy trees counted={large_trees} -> hex cells={len(features)} "
        f"| quintiles=({q20:.1f},{q40:.1f},{q60:.1f},{q80:.1f}) | levels={dict(sorted(level_counts.items()))}"
    )
    write_geojson("arbolado_riesgo.geojson", features)


# ---------------------------------------------------------------------------
# 9. Estadios / Polos de Eventos Masivos + Playas Oficiales de Acarreo GCBA
# ---------------------------------------------------------------------------
PLAYAS_ACARREO_GCBA = [
    {
        "id": "acarreo_9julio",
        "nombre": "Playa de Acarreo — 9 de Julio y Sarmiento",
        "dir": "Av. 9 de Julio y Sarmiento (playa subterránea)",
        "barrio": "San Nicolás",
        "horario": "24 h todos los días · WhatsApp +54 11 4025-9298 · Línea 147",
        "lon": -58.38165,
        "lat": -34.60485,
    },
    {
        "id": "acarreo_tacuari",
        "nombre": "Playa de Acarreo — Constitución / Tacuarí",
        "dir": "Tacuarí 1277",
        "barrio": "Constitución",
        "horario": "24 h todos los días · WhatsApp +54 11 4025-9298 · Línea 147",
        "lon": -58.37885,
        "lat": -34.62310,
    },
    {
        "id": "acarreo_derecho",
        "nombre": "Playa de Acarreo — Facultad de Derecho",
        "dir": "Eduardo Couture esq. Juan A. Bibiloni (ingreso por Figueroa Alcorta)",
        "barrio": "Recoleta",
        "horario": "24 h todos los días · WhatsApp +54 11 4025-9298 · Línea 147",
        "lon": -58.39135,
        "lat": -34.58185,
    },
    {
        "id": "acarreo_villaluro",
        "nombre": "Playa de Acarreo — Villa Luro",
        "dir": "Av. Ramón Falcón 4785",
        "barrio": "Villa Luro",
        "horario": "24 h todos los días · WhatsApp +54 11 4025-9298 · Línea 147",
        "lon": -58.49455,
        "lat": -34.63660,
    },
]

MAJOR_EVENT_VENUES_EXTRA = [
    {
        "nombre": "Movistar Arena",
        "dir": "Humboldt 450",
        "barrio": "Villa Crespo",
        "lon": -58.44785,
        "lat": -34.59436,
    },
    {
        "nombre": "Predio Ferial La Rural",
        "dir": "Av. Sarmiento 2704",
        "barrio": "Palermo",
        "lon": -58.42110,
        "lat": -34.57865,
    },
    {
        "nombre": "Estadio Obras Sanitarias",
        "dir": "Av. del Libertador 7395",
        "barrio": "Núñez",
        "lon": -58.45735,
        "lat": -34.54492,
    },
]


def build_estadios_acarreo(osm_extras: Dict[str, Any]) -> None:
    print("[9/9] Building estadios_acarreo (GCBA estadios + OSM arenas strictly inside CABA + 4 playas de acarreo)...")
    features: List[Dict[str, Any]] = []
    stadium_pts: List[Tuple[float, float]] = []

    def add_stadium(nombre: str, direccion: str, barrio: str, lon: float, lat: float, src: str) -> None:
        if not in_caba(lon, lat):
            return
        for plon, plat in stadium_pts:
            if abs(plon - lon) < 0.0014 and abs(plat - lat) < 0.0014:
                return
        stadium_pts.append((lon, lat))
        # 1) 320m event operational zone polygon (clipped strictly to CABA)
        ring = circle_polygon_wgs84(lon, lat, 320.0, steps=24)
        z_poly = clip_geom_to_caba(Polygon(ring))
        if z_poly is not None and not z_poly.is_empty:
            z_map = mapping(z_poly)
            z_map["coordinates"] = round_coords(z_map["coordinates"], 5)
            features.append({
                "type": "Feature",
                "geometry": z_map,
                "properties": {
                    "kind": "estadio_zona",
                    "nombre": f"Entorno operativo: {nombre}",
                    "dir": direccion,
                    "barrio": barrio,
                    "horario": "Operativos de corte, prohibición temporal y acarreo en días de partidos o recitales.",
                    "src": src,
                },
            })
        # 2) Stadium center point
        features.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
            "properties": {
                "kind": "estadio",
                "nombre": nombre,
                "dir": direccion,
                "barrio": barrio,
                "horario": "Zona con operativos de tránsito y acarreo en días de eventos masivos.",
                "src": src,
            },
        })

    # GCBA estadios.csv (clean columns + EPSG:9498)
    csv_path = os.path.join(RAW_DIR, "estadios.csv")
    if os.path.exists(csv_path):
        with open(csv_path, encoding="utf-8-sig", errors="replace") as f:
            for row in csv.DictReader(f, delimiter=";"):
                m = WKT_PT_RE.search(row.get("geometry") or "")
                if not m:
                    continue
                gx, gy = float(m.group(1)), float(m.group(2))
                lon, lat = T_9498_TO_WGS.transform(gx, gy)
                nombre = (row.get("fna") or row.get("nam") or "Estadio").strip()
                direccion = (row.get("dir") or "").strip()
                barrio = title_barrio(row.get("bar") or "")
                add_stadium(nombre, direccion, barrio, lon, lat, "gcba_estadios")

    # Major curated arenas not in GCBA football stadium list
    for v in MAJOR_EVENT_VENUES_EXTRA:
        add_stadium(v["nombre"], v["dir"], v["barrio"], v["lon"], v["lat"], "baquia_eventos")

    # OSM stadiums fallback (strictly filtered to CABA polygon via in_caba)
    for item in osm_extras.get("stadiums", []):
        lon = parse_float(item.get("lon"))
        lat = parse_float(item.get("lat"))
        tags = item.get("tags") or {}
        nombre = (tags.get("name") or "").strip()
        if lon is None or lat is None or not nombre:
            continue
        street = (tags.get("addr:street") or "").strip()
        num = (tags.get("addr:housenumber") or "").strip()
        add_stadium(nombre, f"{street} {num}".strip(), "", lon, lat, "osm_estadios")

    # Official GCBA tow yards (Playas de Acarreo)
    for p in PLAYAS_ACARREO_GCBA:
        features.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(p["lon"], 5), round(p["lat"], 5)]},
            "properties": {
                "kind": "playa_acarreo",
                "nombre": p["nombre"],
                "dir": p["dir"],
                "barrio": p["barrio"],
                "horario": p["horario"],
                "src": "gcba_acarreo",
            },
        })

    write_geojson("estadios_acarreo.geojson", features)


def main() -> None:
    only_set = set()
    if "--only" in sys.argv:
        idx = sys.argv.index("--only")
        if idx + 1 < len(sys.argv):
            only_set = {x.strip() for x in sys.argv[idx + 1].split(",") if x.strip()}

    def wanted(name: str) -> bool:
        return not only_set or name in only_set

    osm_path = os.path.join(RAW_DIR, "osm_caba_extras.json")
    osm_extras: Dict[str, Any] = {}
    if os.path.exists(osm_path):
        osm_extras = json.load(open(osm_path, encoding="utf-8"))
        print(
            f"Loaded OSM CABA extras: ev={len(osm_extras.get('ev', []))}, "
            f"construction={len(osm_extras.get('construction', []))}, "
            f"stadiums={len(osm_extras.get('stadiums', []))}"
        )
    else:
        print("WARN: osm_caba_extras.json not found yet; OSM-derived features will be empty", file=sys.stderr)

    if wanted("delito_automotor"):
        build_delito_automotor()
    if wanted("riesgo_hidrico"):
        build_riesgo_hidrico()
    if wanted("cortes_obras"):
        build_cortes_obras(osm_extras)
    if wanted("contenedores"):
        build_contenedores()
    if wanted("playas_concesionadas"):
        build_playas_concesionadas()
    if wanted("camaras_control"):
        build_camaras_control()
    if wanted("cargadores_ev"):
        build_cargadores_ev(osm_extras)
    if wanted("arbolado_riesgo"):
        build_arbolado_riesgo()
    if wanted("estadios_acarreo"):
        build_estadios_acarreo(osm_extras)
    print("Selected extra layers built successfully.")


if __name__ == "__main__":
    main()
