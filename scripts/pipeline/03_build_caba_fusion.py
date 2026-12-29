#!/usr/bin/env python3
"""Full-CABA Parking Fusion Pipeline (GCBA + OSM + Mapillary v4).

Fuses:
  1. GCBA Callejero (31,961 centerlines: sentido, tipo_c, barrio, comuna, heights)
  2. GCBA Estacionamiento en Vía Pública (50,356 sidewalk segments + particular exceptions)
  3. Ley 6594 (effective Apr 2023): streets permitted both sides 24h unless exception/pasaje/ciclovía
  4. GCBA Ciclovías (Dec 2026, 2,764 segments) + Metrobus (710 segments)
  5. GCBA Estacionamiento Medido (Feb 2025 official KML: 775 blocks Simple vs Progresiva + 3 polygons)
  6. GCBA Paradas de Colectivo (Dec 2026, 7,011 stops) + OSM bus stops -> 20m curb prohibition zones
  7. GCBA Garajes Comerciales (2,726 open) + Concesionados (49) + OSM amenity=parking (deduplicated)
  8. GCBA Cajones Carga/Descarga (1,935), Paradas de Taxis (333, Dec 2026), Cajones Motos (42)
  9. OSM parking:left/right/both ways (with geometric signed-side matching!) + OSM traffic_sign nodes
 10. Mapillary API v4 traffic signs across all CABA with:
       - Angular bearing filter (aligned_direction vs street bearing <= 40 deg)
       - Avenue-intersection corner guard
       - CABA ciclovía sign remapping (no-parking-bicycles-or-motorcycles--g1 -> ciclovia_sign)
       - Persistence filter for disabled-persons--g1 (eliminates moving bus stickers!)
"""
import csv
import json
import math
import os
import re
import time
import unicodedata
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from datetime import datetime, timezone

from shapely.geometry import LineString, MultiLineString, Point, Polygon, mapping, shape
from shapely.ops import substring, unary_union
from shapely.strtree import STRtree


def parse_mly_ts(val) -> tuple[int, float]:
    """Return (year, epoch_seconds) from Mapillary ISO-8601 string or epoch ms."""
    if not val:
        return (0, 0.0)
    if isinstance(val, (int, float)):
        sec = val / 1000.0 if val > 1e11 else float(val)
        return (time.gmtime(sec).tm_year, sec)
    s = str(val).strip()
    try:
        # Handle +0000 or Z
        if s.endswith("Z"):
            s = s[:-1] + "+0000"
        dt = datetime.strptime(s[:24], "%Y-%m-%dT%H:%M:%S%z")
        return (dt.year, dt.timestamp())
    except Exception:
        m = re.match(r"(\d{4})", s)
        return (int(m.group(1)) if m else 0, 0.0)

RAW_DIR = "/home/antigravity/caba_estacionamiento_pipeline/data/raw"
OUT_DIR = "/home/antigravity/caba_estacionamiento_pipeline/data/out"

# Local metric projection centered on Obelisco, CABA
LAT0 = -34.6037
LON0 = -58.3816
KX = 111320.0 * math.cos(math.radians(LAT0))  # ~91620 m/deg lon
KY = 110540.0  # m/deg lat


def to_xy(lon: float, lat: float):
    return ((lon - LON0) * KX, (lat - LAT0) * KY)


def to_ll(x: float, y: float):
    return (round(LON0 + x / KX, 5), round(LAT0 + y / KY, 5))


def geom_to_xy(g):
    gt = g["type"]
    c = g["coordinates"]
    if gt == "Point":
        return Point(to_xy(c[0], c[1]))
    if gt == "LineString":
        pts = [to_xy(p[0], p[1]) for p in c]
        return LineString(pts) if len(pts) >= 2 else None
    if gt == "MultiLineString":
        lines = []
        for part in c:
            if len(part) >= 2:
                lines.append([to_xy(p[0], p[1]) for p in part])
        if not lines:
            return None
        return LineString(lines[0]) if len(lines) == 1 else MultiLineString(lines)
    if gt == "Polygon":
        rings = [[to_xy(p[0], p[1]) for p in ring] for ring in c if len(ring) >= 4]
        return Polygon(rings[0], rings[1:]) if rings else None
    return None


def round_coords(coords):
    if isinstance(coords, (int, float)):
        return round(coords, 5)
    if isinstance(coords, (list, tuple)):
        if coords and isinstance(coords[0], (int, float)):
            return [round(coords[0], 5), round(coords[1], 5)]
        return [round_coords(x) for x in coords]
    return coords


def fix_mojibake(s):
    if not s or not isinstance(s, str):
        return ""
    s = s.strip()
    if any(ch in s for ch in ("Ã", "Â", "â€")):
        try:
            fixed = s.encode("latin1").decode("utf-8")
            s = fixed
        except Exception:
            pass
    # Common residual fixes
    s = s.replace("Â°", "°").replace("Ã‘", "Ñ").replace("Ãš", "Ú").replace("Ã‰", "É").replace("Ã“", "Ó").replace("Ã", "Á").replace("Ã", "Í")
    return re.sub(r"\s+", " ", s).strip()


def norm_street(s: str) -> str:
    s = fix_mojibake(s).upper()
    s = "".join(ch for ch in unicodedata.normalize("NFD", s) if unicodedata.category(ch) != "Mn")
    s = re.sub(r"\b(AV\.?|AVENIDA|DR\.?|GRAL\.?|GENERAL|TTE\.?|CNEL\.?|PTE\.?|PRESIDENTE|ING\.?|INT\.?|PJE\.?|PASAJE|BVD\.?|BOULEVARD)\b", " ", s)
    s = re.sub(r"[^A-Z0-9 ]+", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def line_bearing_deg(line_xy) -> float:
    if isinstance(line_xy, MultiLineString):
        line_xy = max(line_xy.geoms, key=lambda g: g.length)
    coords = list(line_xy.coords)
    dx = coords[-1][0] - coords[0][0]
    dy = coords[-1][1] - coords[0][1]
    if abs(dx) < 1e-9 and abs(dy) < 1e-9:
        return 0.0
    return (math.degrees(math.atan2(dx, dy)) + 360.0) % 360.0


def ang_diff_180(a: float, b: float) -> float:
    d = abs((a - b) % 180.0)
    return min(d, 180.0 - d)


STREET_STOPWORDS = {"DE", "DEL", "LA", "LAS", "LOS", "EL", "Y", "E", "SAN", "SANTA"}


def street_tokens(s: str) -> set[str]:
    norm = norm_street(s)
    return {tok for tok in norm.split() if len(tok) >= 2 and tok not in STREET_STOPWORDS}


def street_names_match(a: str, b: str) -> bool:
    ta = street_tokens(a)
    tb = street_tokens(b)
    if not ta or not tb:
        return False
    inter = ta & tb
    if not inter:
        return False
    return len(inter) >= min(len(ta), len(tb)) or len(inter) / max(len(ta), len(tb)) >= 0.5


def local_line_bearing(ls: LineString, pt: Point) -> float:
    proj = ls.project(pt)
    p0 = ls.interpolate(max(0.0, proj - 2.0))
    p1 = ls.interpolate(min(ls.length, proj + 2.0))
    if p0.distance(p1) > 0.2:
        return line_bearing_deg(LineString([p0, p1]))
    return line_bearing_deg(ls)


def longest_linestring(g):
    if isinstance(g, LineString):
        return g
    if isinstance(g, MultiLineString):
        return max(g.geoms, key=lambda x: x.length)
    return None


def parse_kml_tarifado(kml_path: str):
    tree = ET.parse(kml_path)
    root = tree.getroot()
    ns = {"k": "http://www.opengis.net/kml/2.2"}
    zones = []
    tramos = []

    def parse_coord_str(txt):
        pts = []
        for tok in txt.strip().split():
            parts = tok.split(",")
            if len(parts) >= 2:
                pts.append([round(float(parts[0]), 5), round(float(parts[1]), 5)])
        return pts

    for folder in root.findall(".//k:Folder", ns):
        fname = folder.findtext("k:name", default="", namespaces=ns)
        for pm in folder.findall("k:Placemark", ns):
            ed = {
                d.attrib.get("name"): fix_mojibake(d.findtext("k:value", default="", namespaces=ns) or "")
                for d in pm.findall(".//k:Data", ns)
            }
            poly_el = pm.find(".//k:Polygon/k:outerBoundaryIs/k:LinearRing/k:coordinates", ns)
            line_el = pm.find(".//k:LineString/k:coordinates", ns)
            if poly_el is not None and "Zona" in fname:
                pts = parse_coord_str(poly_el.text or "")
                if len(pts) >= 4:
                    zona_type = (ed.get("ZONA") or "").upper()
                    zones.append({
                        "type": "Feature",
                        "geometry": {"type": "Polygon", "coordinates": [pts]},
                        "properties": {
                            "tarifa": "progresiva" if "PROGRESIVA" in zona_type else "simple",
                            "zona_raw": zona_type,
                            "horario": "Lun-Vie 8-20 / Sab 8-13",
                            "tarifa_h1": 1000,
                            "tarifa_escala": "$1000 / +$1300 / +$1690 / +$2197" if "PROGRESIVA" in zona_type else "$1000/h fija",
                            "fuente": "GCBA Estacionamiento Medido Feb-25",
                        },
                    })
            elif line_el is not None and "Tramos" in fname:
                pts = parse_coord_str(line_el.text or "")
                if len(pts) >= 2:
                    zt = (ed.get("Zona Tar") or "").upper()
                    rt = (ed.get("rates") or "").upper()
                    is_prog = ("PROGRESIVA" in rt) or ("PROGRESIVA" in zt)
                    tarifa = "progresiva" if is_prog else "simple"
                    line_xy = LineString([to_xy(p[0], p[1]) for p in pts])
                    tramos.append({
                        "geom_xy": line_xy,
                        "coords": pts,
                        "street": fix_mojibake(ed.get("street", "")),
                        "street_norm": norm_street(ed.get("street", "")),
                        "side": (ed.get("side") or "").lower(),
                        "zone": fix_mojibake(ed.get("zone", "")),
                        "no_from": ed.get("no_from", ""),
                        "no_to": ed.get("no_to", ""),
                        "rule": fix_mojibake(ed.get("rule", "")),
                        "tarifa": tarifa,
                        "tarifa_zona": ed.get("Zona Tar") or ("Progresiva" if is_prog else "Simple"),
                        "rates": ed.get("rates", ""),
                        "layer": ed.get("layer", ""),
                    })
    return zones, tramos


def write_geojson(path: str, features: list):
    fc = {"type": "FeatureCollection", "features": features}
    with open(path, "w", encoding="utf-8") as f:
        json.dump(fc, f, ensure_ascii=False, separators=(",", ":"))
    sz = os.path.getsize(path)
    print(f"  Wrote {os.path.basename(path):32s} features={len(features):6d}  size={sz/1024/1024:6.2f} MB", flush=True)
    return sz


def main():
    t0 = time.time()
    os.makedirs(OUT_DIR, exist_ok=True)
    print("=== [1/8] Loading official GCBA datasets ===", flush=True)

    cal_gj = json.load(open(os.path.join(RAW_DIR, "callejero.geojson"), encoding="utf-8"))
    evp_gj = json.load(open(os.path.join(RAW_DIR, "estacionamiento_via_publica.geojson"), encoding="utf-8"))
    cic_gj = json.load(open(os.path.join(RAW_DIR, "ciclovias.geojson"), encoding="utf-8"))
    mb_gj = json.load(open(os.path.join(RAW_DIR, "metrobus_recorrido.geojson"), encoding="utf-8"))
    barrios_gj = json.load(open(os.path.join(RAW_DIR, "barrios.geojson"), encoding="utf-8"))
    bus_gj = json.load(open(os.path.join(RAW_DIR, "paradas_colectivo.geojson"), encoding="utf-8"))
    gar_gj = json.load(open(os.path.join(RAW_DIR, "garajes_comerciales.geojson"), encoding="utf-8"))
    taxi_gj = json.load(open(os.path.join(RAW_DIR, "paradas_taxis.geojson"), encoding="utf-8"))
    carga_gj = json.load(open(os.path.join(RAW_DIR, "cajones_carga_descarga.geojson"), encoding="utf-8"))
    motos_gj = json.load(open(os.path.join(RAW_DIR, "cajones_motos.geojson"), encoding="utf-8"))
    tarif_zones, tarif_tramos = parse_kml_tarifado(os.path.join(RAW_DIR, "mapa_tarifado_gcba.kml"))

    print(
        f"  Loaded: callejero={len(cal_gj['features'])}, evp={len(evp_gj['features'])}, "
        f"ciclovias={len(cic_gj['features'])}, metrobus={len(mb_gj['features'])}, "
        f"tarif_tramos={len(tarif_tramos)}, bus={len(bus_gj['features'])}, garages={len(gar_gj['features'])}",
        flush=True,
    )

    # Index callejero by id, ciclovias by id, metrobus spatially, barrios spatially
    cal_by_id = {str(f["properties"]["id"]): f["properties"] for f in cal_gj["features"]}
    cic_ids = {str(f["properties"]["id"]): fix_mojibake(f["properties"].get("tipo", "Ciclovías")) for f in cic_gj["features"]}

    # Spatial index for barrios (fallback when id_eje missing)
    barrio_polys = []
    barrio_meta = []
    barrios_clean_feats = []
    for f in barrios_gj["features"]:
        g_xy = geom_to_xy(f["geometry"])
        if g_xy is None:
            continue
        p = f["properties"]
        bn = fix_mojibake(p.get("nombre") or p.get("BARRIO") or "")
        com = int(float(p.get("comuna") or 0))
        barrio_polys.append(g_xy)
        barrio_meta.append((bn, com))
        barrios_clean_feats.append({
            "type": "Feature",
            "geometry": {"type": f["geometry"]["type"], "coordinates": round_coords(f["geometry"]["coordinates"])},
            "properties": {"barrio": bn, "comuna": com},
        })
    barrio_tree = STRtree(barrio_polys)
    caba_poly_xy = unary_union(barrio_polys).buffer(60.0)

    # Spatial index for metrobus (clipped strictly to CABA so corridors like Vicente López are excluded)
    mb_geoms = []
    mb_names = []
    mb_clean_feats = []
    for f in mb_gj["features"]:
        g_xy = geom_to_xy(f["geometry"])
        if g_xy is None:
            continue
        g_clip = g_xy.intersection(caba_poly_xy)
        if g_clip.is_empty:
            continue
        lines_xy = []
        if g_clip.geom_type == "LineString":
            lines_xy.append(g_clip)
        elif g_clip.geom_type == "MultiLineString":
            lines_xy.extend(g_clip.geoms)
        elif g_clip.geom_type == "GeometryCollection":
            for sub in g_clip.geoms:
                if sub.geom_type == "LineString":
                    lines_xy.append(sub)
                elif sub.geom_type == "MultiLineString":
                    lines_xy.extend(sub.geoms)
        lines_ll = [
            [[round(lon, 5), round(lat, 5)] for lon, lat in (to_ll(x, y) for x, y in ln.coords)]
            for ln in lines_xy
            if len(ln.coords) >= 2 and ln.length >= 2.0
        ]
        if not lines_ll:
            continue
        mb_geoms.append(g_clip)
        mb_names.append(fix_mojibake(f["properties"].get("METROBUS", "Metrobus")))
        out_geom = (
            {"type": "LineString", "coordinates": lines_ll[0]}
            if len(lines_ll) == 1
            else {"type": "MultiLineString", "coordinates": lines_ll}
        )
        mb_clean_feats.append({
            "type": "Feature",
            "geometry": out_geom,
            "properties": {
                "metrobus": fix_mojibake(f["properties"].get("METROBUS", "")),
                "calle": fix_mojibake(f["properties"].get("NOM_MAPA", "")),
            },
        })
    mb_tree = STRtree(mb_geoms)

    # Spatial index for ciclovias (for Mapillary proximity check & fallback)
    cic_geoms = []
    cic_clean_feats = []
    for f in cic_gj["features"]:
        g_xy = geom_to_xy(f["geometry"])
        if g_xy is None:
            continue
        cic_geoms.append(g_xy)
        p = f["properties"]
        cic_clean_feats.append({
            "type": "Feature",
            "geometry": {"type": f["geometry"]["type"], "coordinates": round_coords(f["geometry"]["coordinates"])},
            "properties": {
                "id_eje": str(p.get("id", "")),
                "calle": fix_mojibake(p.get("nombre", "")),
                "tipo": fix_mojibake(p.get("tipo", "")),
                "barrio": fix_mojibake(p.get("barrio", "")),
            },
        })
    cic_tree = STRtree(cic_geoms)

    # Spatial index for metered tramos (Feb 2025 KML)
    tarif_geoms = [t["geom_xy"] for t in tarif_tramos]
    tarif_tree = STRtree(tarif_geoms)

    # === [2/8] Build base veredas table from EVP + Callejero + Ciclovías + Metrobus + Tarifado ===
    print("=== [2/8] Building base veredas + Ley 6594 + Tarifado Feb-25 ===", flush=True)
    veredas = []
    vereda_geoms = []
    veredas_by_eje = defaultdict(list)
    matched_tarif_idx = set()

    for idx, f in enumerate(evp_gj["features"]):
        g_xy = geom_to_xy(f["geometry"])
        if g_xy is None:
            continue
        ls = longest_linestring(g_xy)
        if ls is None or ls.length < 0.5:
            continue
        p = f["properties"]
        id_eje = str(p.get("id_eje") or "")
        cal_p = cal_by_id.get(id_eje)

        calle = fix_mojibake(p.get("calle") or (cal_p.get("nom_mapa") if cal_p else "") or "")
        calle_norm = norm_street(calle)
        tipo = fix_mojibake(p.get("tipo_calle") or (cal_p.get("tipo_c") if cal_p else "CALLE") or "CALLE").upper()
        if "PASAJE" in tipo:
            tipo = "PASAJE"
        elif "PEATONAL" in tipo:
            tipo = "PEATONAL"
        elif "AVENIDA" in tipo:
            tipo = "AVENIDA"
        elif "BOULEVARD" in tipo:
            tipo = "BOULEVARD"
        else:
            tipo = "CALLE"

        sentido = fix_mojibake((cal_p.get("sentido") if cal_p else "") or "").upper()
        if sentido == "PEATONAL":
            tipo = "PEATONAL"

        barrio = ""
        comuna = 0
        if cal_p:
            barrio = fix_mojibake(cal_p.get("barrio") or cal_p.get("barrio_par") or cal_p.get("barrio_imp") or "")
            try:
                comuna = int(float(cal_p.get("comuna") or 0))
            except Exception:
                comuna = 0
        if not barrio:
            mid_pt = ls.interpolate(0.5, normalized=True)
            for bi in barrio_tree.query(mid_pt):
                if barrio_polys[bi].contains(mid_pt):
                    barrio, comuna = barrio_meta[bi]
                    break

        lado_raw = (p.get("lado") or "").lower()
        lado = "I" if lado_raw.startswith("izq") else "D"
        altura = fix_mojibake(str(p.get("altura") or ""))
        paridad = fix_mojibake(str(p.get("paridad") or "")).upper()

        normativa = fix_mojibake(p.get("normativa") or "").upper()
        hor_norm = fix_mojibake(p.get("horario_normativa") or "").upper()
        regla_gen_2020 = fix_mojibake(p.get("regla_general") or "").upper()

        has_cic = id_eje in cic_ids
        if not has_cic:
            # Fallback spatial check within 12m + parallel bearing
            for ci in cic_tree.query(ls.buffer(12.0)):
                if ls.distance(cic_geoms[ci]) <= 10.0 and ang_diff_180(line_bearing_deg(ls), line_bearing_deg(cic_geoms[ci])) <= 20.0:
                    has_cic = True
                    break

        has_mb = False
        for mi in mb_tree.query(ls.buffer(18.0)):
            if ls.distance(mb_geoms[mi]) <= 15.0 and ang_diff_180(line_bearing_deg(ls), line_bearing_deg(mb_geoms[mi])) <= 20.0:
                has_mb = True
                break

        # Compute base rule under Ley 6594 + GCBA exceptions
        has_exc = bool(normativa)
        flipped_6594 = 0
        rule = 0  # 0=Permitido 24h

        if tipo in ("PASAJE", "PEATONAL"):
            rule = 2
        elif has_mb:
            rule = 2
        elif has_exc:
            if "PROHIBIDO" in normativa:
                if "7 A 21" in hor_norm:
                    rule = 3
                else:
                    rule = 2
            elif "45" in normativa or "90" in normativa or "PARALELO A CICLOVIA" in normativa:
                rule = 4
            else:
                rule = 0
        else:
            if tipo == "AVENIDA":
                rule = 1  # Prohibido días hábiles 7-21 hs (permitido 21-7, sáb/dom/feriados)
            else:
                # Ley 6594: Calles permitted both sides 24h!
                rule = 0
                if lado == "I" and "PROHIBIDO" in regla_gen_2020:
                    flipped_6594 = 1

        # Match against GCBA Feb-25 Estacionamiento Medido KML tramos
        tarifa = ""
        tarifa_zona = ""
        tarifa_hor = ""
        mid_pt = ls.interpolate(0.5, normalized=True)
        seg_b = line_bearing_deg(ls)
        best_t = None
        best_ti = None
        best_td = 18.0
        for ti in tarif_tree.query(ls.buffer(18.0)):
            tr = tarif_tramos[ti]
            d = mid_pt.distance(tr["geom_xy"])
            if d > best_td:
                continue
            tb = line_bearing_deg(tr["geom_xy"])
            if ang_diff_180(seg_b, tb) > 28.0:
                continue
            side_ok = (tr["side"].startswith("izq") and lado == "I") or (tr["side"].startswith("der") and lado == "D")
            name_ok = (tr["street_norm"] == calle_norm) or (tr["street_norm"][:6] and tr["street_norm"][:6] == calle_norm[:6])
            if side_ok and (name_ok or d <= 8.0):
                best_td = d
                best_t = tr
                best_ti = ti
            elif not tr["side"] and name_ok and d <= 12.0:
                best_td = d
                best_t = tr
                best_ti = ti

        if best_t is not None:
            matched_tarif_idx.add(best_ti)
            tarifa = best_t["tarifa"]
            tarifa_zona = best_t["tarifa_zona"]
            tarifa_hor = "Lun-Vie 8-20 / Sab 8-13"
            if rule in (0, 1, 3, 4) or (rule == 2 and "PERMITIDO" in best_t["rule"].upper()):
                rule = 6 if tarifa == "progresiva" else 5

        rec = {
            "vidx": len(veredas),
            "id": p.get("id"),
            "id_eje": id_eje,
            "calle": calle,
            "calle_norm": calle_norm,
            "tipo": tipo,
            "sentido": sentido,
            "lado": lado,
            "altura": altura,
            "paridad": paridad,
            "barrio": barrio,
            "comuna": comuna,
            "normativa": normativa,
            "hor_norm": hor_norm,
            "rule": rule,
            "tarifa": tarifa,
            "tarifa_zona": tarifa_zona,
            "tarifa_hor": tarifa_hor,
            "exc": 1 if has_exc else 0,
            "cic": 1 if has_cic else 0,
            "cic_side": 0,
            "mb": 1 if has_mb else 0,
            "flipped_6594": flipped_6594,
            "bearing": seg_b,
            "geom_xy": ls,
            "geom_raw": {"type": f["geometry"]["type"], "coordinates": round_coords(f["geometry"]["coordinates"])},
            "bus_n": 0,
            "cajon_n": 0,
            "taxi_n": 0,
            "osm": "",
            "osm_votes": Counter(),
            "conflict": 0,
            "mly_np": 0,
            "mly_ns": 0,
            "mly_cic": 0,
            "mly_conf": 0,
            "conv": 2 if tipo == "PEATONAL" else 0,
        }
        veredas.append(rec)
        vereda_geoms.append(ls)
        if id_eje:
            veredas_by_eje[id_eje].append(rec["vidx"])

    # Append any Feb-25 metered curbs not present in 2020 EVP (e.g., newer Puerto Madero / Costanera curbs)
    added_kml_tramos = 0
    for ti, tr in enumerate(tarif_tramos):
        if ti in matched_tarif_idx:
            continue
        ls = tr["geom_xy"]
        if ls.length < 0.5:
            continue
        lado = "I" if tr["side"].startswith("izq") else "D"
        alt = f"{tr['no_from']} - {tr['no_to']}".strip(" -")
        tar = tr["tarifa"]
        rec = {
            "vidx": len(veredas),
            "id": f"kml_{ti}",
            "id_eje": "",
            "calle": tr["street"],
            "calle_norm": tr["street_norm"],
            "tipo": "AVENIDA" if "AV" in tr["street"].upper() else "CALLE",
            "sentido": "",
            "lado": lado,
            "altura": alt,
            "paridad": "",
            "barrio": tr["zone"].title(),
            "comuna": 0,
            "normativa": tr["rule"],
            "hor_norm": "24 HORAS",
            "rule": 6 if tar == "progresiva" else 5,
            "tarifa": tar,
            "tarifa_zona": tr["tarifa_zona"],
            "tarifa_hor": "Lun-Vie 8-20 / Sab 8-13",
            "exc": 1,
            "cic": 0,
            "cic_side": 0,
            "mb": 0,
            "flipped_6594": 0,
            "bearing": line_bearing_deg(ls),
            "geom_xy": ls,
            "geom_raw": {"type": "LineString", "coordinates": tr["coords"]},
            "bus_n": 0,
            "cajon_n": 0,
            "taxi_n": 0,
            "osm": "",
            "osm_votes": Counter(),
            "conflict": 0,
            "mly_np": 0,
            "mly_ns": 0,
            "mly_cic": 0,
            "mly_conf": 0,
            "conv": 0,
        }
        veredas.append(rec)
        vereda_geoms.append(ls)
        added_kml_tramos += 1

    vereda_tree = STRtree(vereda_geoms)
    print(f"  Built {len(veredas)} veredas (+{added_kml_tramos} new Feb-25 metered curbs). Metered: simple={sum(1 for v in veredas if v['tarifa']=='simple')}, progresiva={sum(1 for v in veredas if v['tarifa']=='progresiva')}", flush=True)

    # Pre-index Avenue segments for Mapillary corner guard
    ave_indices = [v["vidx"] for v in veredas if v["tipo"] == "AVENIDA"]
    ave_geoms = [vereda_geoms[i] for i in ave_indices]
    ave_tree = STRtree(ave_geoms)

    # === [3/8] Load & match OSM parking ways (geometric signed-side matching!) ===
    print("=== [3/8] Matching full-CABA OSM parking ways & signs ===", flush=True)
    osm_ways_path = os.path.join(RAW_DIR, "osm_caba_parking_ways.json")
    osm_pois_path = os.path.join(RAW_DIR, "osm_caba_pois_signs.json")
    osm_ways = json.load(open(osm_ways_path, encoding="utf-8")).get("elements", [])
    osm_pois = json.load(open(osm_pois_path, encoding="utf-8")).get("elements", [])

    def norm_osm_parking(val: str) -> str:
        if not val:
            return ""
        v = val.lower().strip()
        if v in ("no", "prohibited", "no_parking", "no_stopping"):
            return "no"
        if v in ("lane", "parallel", "diagonal", "perpendicular", "marked", "yes", "on_street"):
            return "lane"
        if v in ("street_side", "layby"):
            return "street_side"
        if v in ("half_on_kerb", "on_kerb", "shoulder"):
            return "half_on_kerb"
        if "separate" in v:
            return ""
        return v

    osm_matched_ways = 0
    for el in osm_ways:
        tags = el.get("tags") or {}
        geom = el.get("geometry") or []
        if len(geom) < 2:
            continue
        p_both = norm_osm_parking(tags.get("parking:both") or tags.get("parking:lane:both") or "")
        p_left = norm_osm_parking(tags.get("parking:left") or tags.get("parking:lane:left") or "") or p_both
        p_right = norm_osm_parking(tags.get("parking:right") or tags.get("parking:lane:right") or "") or p_both
        if not p_left and not p_right:
            continue

        pts_xy = [to_xy(pt["lon"], pt["lat"]) for pt in geom]
        wline = LineString(pts_xy)
        if wline.length < 2.0:
            continue
        wb = line_bearing_deg(wline)

        # Query nearby veredas
        for vi in vereda_tree.query(wline.buffer(16.0)):
            v = veredas[vi]
            if ang_diff_180(wb, v["bearing"]) > 25.0:
                continue
            vmid = v["geom_xy"].interpolate(0.5, normalized=True)
            dist = wline.distance(vmid)
            if dist > 14.0:
                continue
            # Determine which side (left vs right) of the OSM way's directed vector vmid lies on!
            proj = wline.project(vmid)
            p0 = wline.interpolate(max(0.0, proj - 1.5))
            p1 = wline.interpolate(min(wline.length, proj + 1.5))
            tx = p1.x - p0.x
            ty = p1.y - p0.y
            # Cross product (t x (vmid - p0)): > 0 is LEFT of directed way, < 0 is RIGHT of directed way
            cross = tx * (vmid.y - p0.y) - ty * (vmid.x - p0.x)
            tag_val = p_left if cross > 0 else p_right
            if tag_val:
                v["osm_votes"][tag_val] += 1
                osm_matched_ways += 1

    for v in veredas:
        if v["osm_votes"]:
            v["osm"] = v["osm_votes"].most_common(1)[0][0]

    print(f"  OSM parking tags matched to {sum(1 for v in veredas if v['osm'])} / {len(veredas)} veredas ({sum(1 for v in veredas if v['osm'])/len(veredas)*100:.1f}%)", flush=True)

    # === [3b/8] Reconcile stale 2020 curbs against OSM living_street / pedestrian / plaza expansions ===
    print("=== [3b/8] Reconciling convivencia, pedestrian streets, and plaza-overwritten ghost curbs ===", flush=True)
    conv_stats = Counter()
    osm_extra_path = os.path.join(RAW_DIR, "osm_caba_extra_zones.json")
    if os.path.exists(osm_extra_path):
        osm_extra = json.load(open(osm_extra_path, encoding="utf-8"))

        lp_records = []
        for w in osm_extra.get("living_ped_ways", []):
            pts = w.get("coords") or []
            if len(pts) < 2:
                continue
            ls_w = LineString([to_xy(p[0], p[1]) for p in pts])
            if ls_w.length >= 4.0:
                lp_records.append((w.get("highway", ""), w.get("name", ""), ls_w))
        lp_tree = STRtree([r[2] for r in lp_records]) if lp_records else None

        drv_records = []
        for w in osm_extra.get("drivable_ways", []):
            pts = w.get("coords") or []
            if len(pts) < 2:
                continue
            ls_d = LineString([to_xy(p[0], p[1]) for p in pts])
            if ls_d.length >= 2.0:
                drv_records.append((w.get("hw", ""), w.get("name", ""), ls_d))
        drv_tree = STRtree([r[2] for r in drv_records]) if drv_records else None

        plaza_polys = []
        for pp in osm_extra.get("plaza_ped_polys", []):
            pts = pp.get("coords") or []
            if len(pts) < 4:
                continue
            try:
                poly = Polygon([to_xy(p[0], p[1]) for p in pts])
                if poly.is_valid and poly.area > 5.0:
                    plaza_polys.append(poly)
            except Exception:
                pass
        plaza_tree = STRtree(plaza_polys) if plaza_polys else None

        kept_veredas = []
        for v in veredas:
            ls = v["geom_xy"]
            if ls.length < 2.0:
                kept_veredas.append(v)
                continue
            vb = v["bearing"]
            vmid = ls.interpolate(0.5, normalized=True)
            calle = v["calle"]
            is_av = v["tipo"] == "AVENIDA"

            # Distance & overlap to nearest parallel normal drivable OSM road
            best_drv_d = 999.0
            best_drv_ov = 0.0
            if drv_tree is not None:
                for di in drv_tree.query(ls.buffer(25.0)):
                    _, d_nm, d_ls = drv_records[di]
                    ang = ang_diff_180(vb, local_line_bearing(d_ls, vmid))
                    nm = street_names_match(calle, d_nm)
                    if ang <= 25.0 or (nm and ang <= 40.0):
                        d = vmid.distance(d_ls)
                        if d < best_drv_d:
                            best_drv_d = d
                        if d <= 14.0:
                            ov = ls.intersection(d_ls.buffer(11.0)).length / ls.length
                            if ov > best_drv_ov:
                                best_drv_ov = ov

            # Strict match to OSM living_street / pedestrian way
            best_lp = None
            best_lp_score = -1.0
            if lp_tree is not None:
                for li in lp_tree.query(ls.buffer(15.0)):
                    hw, wnm, wls = lp_records[li]
                    nm = street_names_match(calle, wnm)
                    ang = ang_diff_180(vb, local_line_bearing(wls, vmid))
                    d = vmid.distance(wls)
                    ov = ls.intersection(wls.buffer(11.0)).length / ls.length
                    ok = (nm and ang <= 32.0 and d <= 12.5 and ov >= 0.45) or (
                        not wnm and not is_av and ang <= 18.0 and d <= 8.5 and ov >= 0.65
                    )
                    if ok:
                        score = ov * 10.0 - d * 0.2 + (2.0 if nm else 0.0)
                        if score > best_lp_score:
                            best_lp_score = score
                            best_lp = (hw, d, ov)

            # Overlap with OSM park / plaza / pedestrian-area polygons
            park_frac = 0.0
            if plaza_tree is not None:
                for pi in plaza_tree.query(ls, predicate="intersects"):
                    fr = ls.intersection(plaza_polys[pi]).length / ls.length
                    if fr > park_frac:
                        park_frac = fr

            # Apply reconciliation: ignore LP match if a normal drivable road clearly dominates
            if best_lp is not None and not (best_drv_ov >= 0.65 and best_drv_d + 1.5 < best_lp[1]):
                hw, d_lp, _ = best_lp
                # Prune ghost curb whose side was replaced by a plaza/sidewalk expansion (e.g. VERA 201-299)
                if park_frac >= 0.50 and d_lp >= 6.5 and best_drv_d > 14.0:
                    conv_stats["pruned_lp_park_shifted"] += 1
                    continue

                prev_rule = v["rule"]
                if hw == "pedestrian":
                    v["conv"] = 2
                    v["rule"] = 2
                    v["tarifa"] = ""
                    v["tarifa_zona"] = ""
                    v["tarifa_hor"] = ""
                    v["flipped_6594"] = 0
                    conv_stats["peatonal"] += 1
                    if prev_rule != 2:
                        conv_stats["reconciled_from_non_prohib"] += 1
                else:
                    # living_street (Ley 2.148 Art. 7.1.9 inc. a: prohibido 24h salvo dársenas demarcadas)
                    if v["rule"] in (5, 6):
                        # Preserve explicit Feb-2025 GCBA Estacionamiento Medido bays (e.g. Casco Histórico San Telmo)
                        v["conv"] = 3
                        conv_stats["convivencia_medido_darsenas"] += 1
                    elif v["osm"] == "street_side":
                        v["rule"] = 2
                        v["conv"] = 3
                        v["flipped_6594"] = 0
                        conv_stats["convivencia_osm_darsenas"] += 1
                        if prev_rule != 2:
                            conv_stats["reconciled_from_non_prohib"] += 1
                    else:
                        v["rule"] = 2
                        v["conv"] = 1
                        v["flipped_6594"] = 0
                        conv_stats["convivencia"] += 1
                        if prev_rule != 2:
                            conv_stats["reconciled_from_non_prohib"] += 1
            else:
                # Prune stale 2020 ghost curbs sitting inside a park/plaza with no drivable road nearby
                min_thresh = 28.0 if is_av else 18.0
                if park_frac >= 0.65 and best_drv_d > min_thresh and not v["tarifa"]:
                    conv_stats["pruned_plaza_no_road"] += 1
                    continue

            kept_veredas.append(v)

        if len(kept_veredas) != len(veredas):
            veredas = kept_veredas
            vereda_geoms = []
            veredas_by_eje = defaultdict(list)
            for new_idx, v in enumerate(veredas):
                v["vidx"] = new_idx
                vereda_geoms.append(v["geom_xy"])
                if v["id_eje"]:
                    veredas_by_eje[v["id_eje"]].append(new_idx)
            vereda_tree = STRtree(vereda_geoms)
            ave_indices = [v["vidx"] for v in veredas if v["tipo"] == "AVENIDA"]
            ave_geoms = [vereda_geoms[i] for i in ave_indices]
            ave_tree = STRtree(ave_geoms)

    print(f"  Reconciliation stats: {dict(conv_stats)} | surviving veredas={len(veredas)}", flush=True)

    # === [4/8] Mapillary API v4 Signs with Angular Filter + Corner Guard + Ciclovía Remap + Persistence Filter ===
    print("=== [4/8] Processing full-CABA Mapillary v4 signs with audit filters ===", flush=True)
    mly_raw = json.load(open(os.path.join(RAW_DIR, "mapillary_caba_signs.json"), encoding="utf-8"))
    mly_feats_in = mly_raw.get("data", [])

    mly_stats = Counter()
    mly_out_feats = []

    def classify_mly(ov: str):
        if ov == "regulatory--no-parking-bicycles-or-motorcycles--g1":
            return "ciclovia_remapped"
        if "no-stopping" in ov:
            return "no_stopping"
        if "no-parking" in ov:
            return "no_parking"
        if "disabled-persons" in ov:
            return "disabled_parking"
        if "information--parking" in ov:
            return "parking_info"
        return "other"

    for mf in mly_feats_in:
        g = mf.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        pt_xy = Point(to_xy(lon, lat))
        ov = mf.get("object_value", "")
        cat = classify_mly(ov)
        fid = str(mf.get("id", ""))
        adir = mf.get("aligned_direction")
        yr_first, fs_sec = parse_mly_ts(mf.get("first_seen_at"))
        yr_last, ls_sec = parse_mly_ts(mf.get("last_seen_at") or mf.get("first_seen_at"))
        seen_span_sec = max(0.0, ls_sec - fs_sec)
        recent = 1 if yr_last >= 2023 else 0

        mly_stats[f"raw_{cat}"] += 1

        # Filter 1: Moving-vehicle false positive on disabled-persons (e.g. bus wheelchair sticker)
        status = "valid"
        if cat == "disabled_parking" and seen_span_sec < 86400:
            status = "filtered_single_pass_dp"
            mly_stats["filtered_single_pass_dp"] += 1

        # Filter 2: Angle-aware multi-candidate street matching
        best_v = None
        best_score = 1e9
        best_dist = 999.0
        best_ang = 999.0

        cands = vereda_tree.query(pt_xy.buffer(25.0))
        for vi in cands:
            v = veredas[vi]
            d = pt_xy.distance(v["geom_xy"])
            if d > 25.0:
                continue
            if adir is not None:
                adiff = ang_diff_180(v["bearing"], float(adir))
                if adiff > 40.0:
                    continue
                score = d + 0.35 * adiff
            else:
                adiff = 0.0
                score = d
            if score < best_score:
                best_score = score
                best_v = v
                best_dist = d
                best_ang = adiff

        # Check avenue corner guard
        near_ave_corner = 0
        if best_v is not None and best_v["tipo"] != "AVENIDA":
            for ai in ave_tree.query(pt_xy.buffer(16.0)):
                if pt_xy.distance(ave_geoms[ai]) <= 15.0:
                    near_ave_corner = 1
                    break

        if status == "valid":
            if best_v is None:
                status = "filtered_angle_or_dist"
                mly_stats["filtered_angle_or_dist"] += 1
            elif near_ave_corner and best_ang > 25.0:
                status = "filtered_ave_corner"
                mly_stats["filtered_ave_corner"] += 1
            elif not recent:
                status = "old_pre2023"
                mly_stats["old_pre2023"] += 1
            else:
                mly_stats[f"valid_recent_{cat}"] += 1

        # Extra check for remapped ciclovia sign: is it actually near a GCBA Dec 2026 ciclovia?
        near_gcba_cic = 0
        if cat == "ciclovia_remapped":
            for ci in cic_tree.query(pt_xy.buffer(25.0)):
                if pt_xy.distance(cic_geoms[ci]) <= 22.0:
                    near_gcba_cic = 1
                    break

        # Attach valid recent detections to matched vereda
        if status == "valid" and best_v is not None:
            if cat == "no_parking":
                best_v["mly_np"] += 1
            elif cat == "no_stopping":
                best_v["mly_ns"] += 1
            elif cat == "ciclovia_remapped":
                best_v["mly_cic"] += 1

        # Only include actionable / non-filtered-noise signs in vector tile output (keep valid + old_pre2023)
        if status in ("valid", "old_pre2023"):
            mly_out_feats.append({
                "type": "Feature",
                "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
                "properties": {
                    "id": fid,
                    "cat": cat,
                    "ov": ov,
                    "yr": yr_last,
                    "yr0": yr_first,
                    "recent": recent,
                    "dir": round(float(adir), 1) if adir is not None else -1,
                    "ang": round(best_ang, 1) if best_ang < 900 else -1,
                    "dist": round(best_dist, 1) if best_dist < 900 else -1,
                    "calle": best_v["calle"] if best_v else "",
                    "lado": best_v["lado"] if best_v else "",
                    "altura": best_v["altura"] if best_v else "",
                    "barrio": best_v["barrio"] if best_v else "",
                    "near_cic": near_gcba_cic,
                    "ave_crn": near_ave_corner,
                    "status": status,
                },
            })

    # Spatial deduplication of Mapillary signs from consecutive frames/passes (same category within 15m)
    mly_before_dedup = len(mly_out_feats)
    if mly_out_feats:
        def _mly_rank(ft):
            pr = ft["properties"]
            ang = pr.get("ang", -1)
            dist = pr.get("dist", -1)
            return (
                int(pr.get("recent", 0)),
                int(pr.get("yr", 0)),
                -(ang if ang >= 0 else 999.0),
                -(dist if dist >= 0 else 999.0),
            )

        ranked = sorted(mly_out_feats, key=_mly_rank, reverse=True)
        pts_xy = [Point(to_xy(ft["geometry"]["coordinates"][0], ft["geometry"]["coordinates"][1])) for ft in ranked]
        dedup_tree = STRtree(pts_xy)
        suppressed = [False] * len(ranked)
        deduped = []
        for idx, ft in enumerate(ranked):
            if suppressed[idx]:
                continue
            deduped.append(ft)
            cat_i = ft["properties"].get("cat")
            for cand in dedup_tree.query(pts_xy[idx].buffer(15.0)):
                j = int(cand)
                if j <= idx or suppressed[j]:
                    continue
                if ranked[j]["properties"].get("cat") == cat_i and pts_xy[idx].distance(pts_xy[j]) <= 15.0:
                    suppressed[j] = True
        mly_out_feats = deduped
        mly_stats["dedup_nearby_15m"] = mly_before_dedup - len(mly_out_feats)

    print(f"  Mapillary raw={len(mly_feats_in)}, kept={len(mly_out_feats)} (deduped={mly_before_dedup - len(mly_out_feats)}), stats={dict(mly_stats)}", flush=True)

    # === [5/8] Resolve Ciclovía curb side & finalize vereda rules + GCBA<->OSM<->Mapillary audit ===
    print("=== [5/8] Resolving ciclovía sides and cross-referencing GCBA/OSM/Mapillary ===", flush=True)
    cic_side_resolved_by = Counter()
    for id_eje, v_list in veredas_by_eje.items():
        if not any(veredas[i]["cic"] for i in v_list):
            continue
        # Group by lado
        izqs = [veredas[i] for i in v_list if veredas[i]["lado"] == "I"]
        ders = [veredas[i] for i in v_list if veredas[i]["lado"] == "D"]
        if not izqs or not ders:
            continue

        # Evidence score for which side carries the bike lane
        izq_mly = sum(v["mly_cic"] + v["mly_ns"] for v in izqs)
        der_mly = sum(v["mly_cic"] + v["mly_ns"] for v in ders)
        izq_gcba_p = sum(1 for v in izqs if v["exc"] and v["rule"] == 2)
        der_gcba_p = sum(1 for v in ders if v["exc"] and v["rule"] == 2)
        izq_osm_no = sum(1 for v in izqs if v["osm"] == "no")
        der_osm_no = sum(1 for v in ders if v["osm"] == "no")

        chosen_side = None
        if izq_gcba_p > der_gcba_p:
            chosen_side = "I"
            cic_side_resolved_by["gcba_exc"] += 1
        elif der_gcba_p > izq_gcba_p:
            chosen_side = "D"
            cic_side_resolved_by["gcba_exc"] += 1
        elif izq_mly > der_mly:
            chosen_side = "I"
            cic_side_resolved_by["mapillary_cic"] += 1
        elif der_mly > izq_mly:
            chosen_side = "D"
            cic_side_resolved_by["mapillary_cic"] += 1
        elif izq_osm_no > der_osm_no:
            chosen_side = "I"
            cic_side_resolved_by["osm"] += 1
        elif der_osm_no > izq_osm_no:
            chosen_side = "D"
            cic_side_resolved_by["osm"] += 1
        else:
            # CABA default: ciclovías on one-way streets sit predominantly on the left curb
            chosen_side = "I"
            cic_side_resolved_by["caba_left_default"] += 1

        for v in (izqs if chosen_side == "I" else ders):
            v["cic_side"] = 1
            # Prohibido 24h on ciclovia curb unless explicitly PERMITIDO PARALELO A CICLOVIA (rule==4) or metered
            if v["rule"] not in (4, 5, 6):
                v["rule"] = 2
                v["flipped_6594"] = 0

    # Compute GCBA<->OSM conflicts & Mapillary corroboration
    for v in veredas:
        gcba_allows = v["rule"] in (0, 4, 5, 6)
        gcba_prohib_24 = v["rule"] == 2
        if v["osm"] == "no" and gcba_allows:
            v["conflict"] = 1
        elif v["osm"] in ("lane", "street_side", "half_on_kerb") and gcba_prohib_24:
            v["conflict"] = 1

        mly_prohib = v["mly_np"] + v["mly_ns"]
        if mly_prohib > 0:
            if gcba_allows:
                v["mly_conf"] = 2  # Mapillary detects no-parking on a street GCBA treats as allowed!
            else:
                v["mly_conf"] = 1  # Mapillary confirms GCBA prohibition!

    print(f"  Ciclovía side resolution: {dict(cic_side_resolved_by)}", flush=True)

    # === [6/8] Bus Stops (GCBA 2019-08-08 + OSM + Mapillary post-2019 corroboration) & 20m Curb Exclusion Zones ===
    print("=== [6/8] Building bus stops & 20m curb prohibition zones (with post-2019 corroboration) ===", flush=True)
    GCBA_BUS_CUTOFF_ISO = "2019-08-08"

    # Index post-2019-08-08 Mapillary curb prohibition signs (no_parking / no_stopping, excluding ciclovía remap)
    mly_bus_corrob = []
    for mf in mly_feats_in:
        g = mf.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        ov = mf.get("object_value", "")
        cat = classify_mly(ov)
        if cat not in ("no_parking", "no_stopping"):
            continue
        ls_raw = str(mf.get("last_seen_at") or mf.get("first_seen_at") or "")
        yr_last, _ = parse_mly_ts(ls_raw)
        if ls_raw[:10] <= GCBA_BUS_CUTOFF_ISO or yr_last < 2019:
            continue
        lon_m, lat_m = g["coordinates"][:2]
        mly_bus_corrob.append((Point(to_xy(lon_m, lat_m)), yr_last, mf.get("aligned_direction")))
    mly_bus_tree = STRtree([x[0] for x in mly_bus_corrob]) if mly_bus_corrob else None

    # Pre-scan OSM bus_stop nodes (with node timestamps from BBBike PBF) for corroboration & OSM-only stops
    osm_bus_nodes = []
    osm_signs_feats = []
    osm_garages_raw = []
    for el in osm_pois:
        tags = el.get("tags") or {}
        lat = el.get("lat") if el.get("type") == "node" else (el.get("center") or {}).get("lat")
        lon = el.get("lon") if el.get("type") == "node" else (el.get("center") or {}).get("lon")
        if lat is None or lon is None:
            continue
        pt_xy_chk = Point(to_xy(lon, lat))
        if not caba_poly_xy.contains(pt_xy_chk):
            continue
        if tags.get("highway") == "bus_stop":
            ts_iso = str(el.get("ts") or "")[:10]
            ts_yr = int(ts_iso[:4]) if len(ts_iso) >= 4 and ts_iso[:4].isdigit() else 0
            osm_bus_nodes.append((pt_xy_chk, lon, lat, tags, ts_iso, ts_yr))
        elif tags.get("amenity") == "parking":
            osm_garages_raw.append((lon, lat, tags))
        elif "traffic_sign" in tags:
            osm_signs_feats.append({
                "type": "Feature",
                "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
                "properties": {
                    "src": "osm",
                    "sign": fix_mojibake(tags.get("traffic_sign", "")),
                    "desc": fix_mojibake(tags.get("description") or tags.get("note") or ""),
                },
            })
    osm_bus_tree = STRtree([x[0] for x in osm_bus_nodes]) if osm_bus_nodes else None

    bus_pts_xy = []
    bus_pts_feats = []
    bus_zones_feats = []
    bus_verif_counts = Counter()

    def add_bus_stop(lon, lat, calle, altura, barrio, lineas, src, own_osm_yr=0):
        pt_xy = Point(to_xy(lon, lat))
        bus_pts_xy.append(pt_xy)
        # Snap to nearest vereda within 24m (preferring matching street name & parity)
        c_norm = norm_street(calle)
        alt_num = None
        m_alt = re.search(r"\d+", str(altura or ""))
        if m_alt:
            alt_num = int(m_alt.group(0))
        par_want = ("PAR" if alt_num % 2 == 0 else "IMPAR") if alt_num is not None else ""

        best_v = None
        best_score = 1e9
        for vi in vereda_tree.query(pt_xy.buffer(24.0)):
            v = veredas[vi]
            d = pt_xy.distance(v["geom_xy"])
            if d > 24.0:
                continue
            sc = d
            if c_norm and v["calle_norm"] == c_norm:
                sc -= 8.0
            if par_want and v["paridad"] == par_want:
                sc -= 5.0
            if sc < best_score:
                best_score = sc
                best_v = v

        matched_calle = best_v["calle"] if best_v else calle
        matched_lado = best_v["lado"] if best_v else ""
        matched_barrio = best_v["barrio"] if (best_v and not barrio) else barrio

        # Corroboration 1: Post-2019-08-08 Mapillary curb signs within <=22m aligned with street (<=45 deg)
        mly_yr = 0
        if mly_bus_tree is not None:
            for mi in mly_bus_tree.query(pt_xy.buffer(22.0)):
                mpt, yr_m, adir_m = mly_bus_corrob[mi]
                if pt_xy.distance(mpt) > 22.0:
                    continue
                if best_v is not None and adir_m is not None:
                    if ang_diff_180(best_v["bearing"], float(adir_m)) > 45.0:
                        continue
                if yr_m > mly_yr:
                    mly_yr = yr_m

        # Corroboration 2: Post-2019-08-08 OSM bus_stop node within <=25m
        osm_yr = own_osm_yr
        if src == "gcba_2019" and osm_bus_tree is not None:
            for oi in osm_bus_tree.query(pt_xy.buffer(25.0)):
                opt, _, _, _, ts_iso, ts_yr = osm_bus_nodes[oi]
                if pt_xy.distance(opt) <= 25.0 and ts_iso > GCBA_BUS_CUTOFF_ISO and ts_yr > osm_yr:
                    osm_yr = ts_yr

        if src == "gcba_2019":
            if mly_yr > 0 and osm_yr > 0:
                verif = "mly_osm"
            elif mly_yr > 0:
                verif = "mly"
            elif osm_yr > 0:
                verif = "osm"
            else:
                verif = "gcba_2019"
        else:
            verif = "osm_mly" if mly_yr > 0 else "osm_only"
        bus_verif_counts[verif] += 1

        bus_pts_feats.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
            "properties": {
                "calle": matched_calle,
                "altura": str(altura or ""),
                "lado": matched_lado,
                "barrio": matched_barrio,
                "lineas": lineas,
                "src": src,
                "verif": verif,
                "mly_yr": mly_yr,
                "osm_yr": osm_yr,
            },
        })

        if best_v is not None:
            best_v["bus_n"] += 1
            # Generate 20m curb exclusion LineString (+/-10m along vereda, Art. 7.1.9)
            ls = best_v["geom_xy"]
            proj = ls.project(pt_xy)
            s0 = max(0.0, proj - 10.0)
            s1 = min(ls.length, proj + 10.0)
            if s1 - s0 >= 3.0:
                sub = substring(ls, s0, s1)
                if isinstance(sub, LineString) and len(sub.coords) >= 2:
                    coords_ll = [list(to_ll(x, y)) for x, y in sub.coords]
                    bus_zones_feats.append({
                        "type": "Feature",
                        "geometry": {"type": "LineString", "coordinates": coords_ll},
                        "properties": {
                            "calle": matched_calle,
                            "altura": str(altura or ""),
                            "lado": matched_lado,
                            "barrio": matched_barrio,
                            "lineas": lineas,
                            "long_m": round(s1 - s0, 1),
                            "src": src,
                            "verif": verif,
                            "mly_yr": mly_yr,
                            "osm_yr": osm_yr,
                            "regla": "Prohibido estacionar 24h (Parada Colectivo ±10m, Art. 7.1.9)",
                        },
                    })

    for f in bus_gj["features"]:
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        p = f["properties"]
        lns = [str(p.get(f"L{k}")).strip() for k in range(1, 7) if p.get(f"L{k}")]
        lineas = ",".join(dict.fromkeys(lns))
        add_bus_stop(
            lon,
            lat,
            fix_mojibake(p.get("CALLE") or ""),
            fix_mojibake(str(p.get("ALT PLANO") or "")),
            fix_mojibake(p.get("BARRIO") or ""),
            lineas,
            "gcba_2019",
        )

    # Add OSM-only bus stops (>25m from any GCBA stop)
    gcba_bus_tree = STRtree(bus_pts_xy)
    osm_bus_added = 0
    for pt_xy, lon, lat, tags, ts_iso, ts_yr in osm_bus_nodes:
        hits = gcba_bus_tree.query(pt_xy.buffer(25.0))
        if not any(pt_xy.distance(bus_pts_xy[h]) <= 25.0 for h in hits):
            add_bus_stop(
                lon,
                lat,
                fix_mojibake(tags.get("name") or ""),
                "",
                "",
                fix_mojibake(tags.get("route_ref") or ""),
                "osm",
                own_osm_yr=ts_yr if ts_iso > GCBA_BUS_CUTOFF_ISO else 0,
            )
            osm_bus_added += 1

    print(
        f"  Bus stops: GCBA(2019-08-08)={len(bus_gj['features'])}, OSM-only={osm_bus_added}, "
        f"20m curb zones={len(bus_zones_feats)}, verif={dict(bus_verif_counts)}",
        flush=True,
    )

    # === [7/8] Paid Garages (GCBA Comerciales + Concesionados + OSM amenity=parking) & Special Curb Zones ===
    print("=== [7/8] Merging paid garages & special curb zones ===", flush=True)
    gar_records = []
    gar_pts_xy = []

    # 1) GCBA Municipal Concesionados (underground & concessioned public paid parking)
    conc_path = os.path.join(RAW_DIR, "estacionamientos_concesionados.csv")
    if os.path.exists(conc_path):
        with open(conc_path, encoding="utf-8", errors="ignore") as cf:
            for row in csv.DictReader(cf):
                try:
                    lon = float(row["long"])
                    lat = float(row["lat"])
                except Exception:
                    continue
                gar_pts_xy.append(Point(to_xy(lon, lat)))
                gar_records.append({
                    "lon": lon,
                    "lat": lat,
                    "nombre": fix_mojibake(row.get("nombre") or "Estacionamiento Concesionado"),
                    "direccion": fix_mojibake(row.get("direccion_") or ""),
                    "barrio": fix_mojibake(row.get("barrio") or ""),
                    "tipo": fix_mojibake(row.get("tipo") or "Subterráneo / Concesionado"),
                    "pisos": 0,
                    "fee": "yes",
                    "horas": "",
                    "capacidad": "",
                    "src": "gcba_concesionado",
                })

    # 2) GCBA Garajes Comerciales (exclude CERRADO)
    for f in gar_gj["features"]:
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        p = f["properties"]
        if str(p.get("TIPO2_16") or "").upper() == "CERRADO":
            continue
        lon, lat = g["coordinates"][:2]
        calle = fix_mojibake(p.get("CALLE") or "")
        num = str(p.get("NUM") or "").strip()
        gar_pts_xy.append(Point(to_xy(lon, lat)))
        gar_records.append({
            "lon": lon,
            "lat": lat,
            "nombre": fix_mojibake(p.get("NOMBRE") or "") or f"Garage {calle} {num}".strip(),
            "direccion": f"{calle} {num}".strip(),
            "barrio": fix_mojibake(p.get("BARRIO") or ""),
            "tipo": "Garage comercial",
            "pisos": int(p.get("PISOS_16") or 1),
            "fee": "yes",
            "horas": "",
            "capacidad": "",
            "src": "gcba_comercial",
        })

    gar_tree = STRtree(gar_pts_xy)
    osm_gar_enriched = 0
    osm_gar_added = 0
    for lon, lat, tags in osm_garages_raw:
        # Exclude private/residents-only/customers-only lots unless explicitly fee=yes or public
        access = (tags.get("access") or "").lower()
        if access in ("private", "no", "residents"):
            continue
        pt_xy = Point(to_xy(lon, lat))
        # Match existing GCBA garage within 28m to enrich name/hours/capacity
        best_i = None
        best_d = 28.0
        for gi in gar_tree.query(pt_xy.buffer(28.0)):
            d = pt_xy.distance(gar_pts_xy[gi])
            if d < best_d:
                best_d = d
                best_i = gi
        osm_name = fix_mojibake(tags.get("name") or "")
        osm_hours = fix_mojibake(tags.get("opening_hours") or "")
        osm_cap = str(tags.get("capacity") or "").strip()
        osm_fee = (tags.get("fee") or "").lower()
        osm_pt = (tags.get("parking") or "").lower()

        if best_i is not None:
            rec = gar_records[best_i]
            if osm_name and rec["nombre"].startswith("Garage "):
                rec["nombre"] = osm_name
            if osm_hours and not rec["horas"]:
                rec["horas"] = osm_hours
            if osm_cap and not rec["capacidad"]:
                rec["capacidad"] = osm_cap
            if osm_pt == "underground":
                rec["tipo"] = "Subterráneo"
            elif osm_pt == "multi-storey":
                rec["tipo"] = "Garage multinivel"
            rec["src"] += "+osm"
            osm_gar_enriched += 1
        else:
            # Skip tiny street-side or bicycle parking mis-tagged as amenity=parking
            if osm_pt in ("street_side", "lane"):
                continue
            tipo_lbl = {
                "underground": "Subterráneo",
                "multi-storey": "Garage multinivel",
                "surface": "Playa de estacionamiento",
                "rooftop": "Garage terraza",
            }.get(osm_pt, "Estacionamiento / Garage")
            addr = f"{fix_mojibake(tags.get('addr:street', ''))} {tags.get('addr:housenumber', '')}".strip()
            gar_records.append({
                "lon": lon,
                "lat": lat,
                "nombre": osm_name or tipo_lbl,
                "direccion": addr,
                "barrio": "",
                "tipo": tipo_lbl,
                "pisos": 0,
                "fee": osm_fee or ("yes" if osm_pt in ("underground", "multi-storey") else "unknown"),
                "horas": osm_hours,
                "capacidad": osm_cap,
                "src": "osm",
            })
            osm_gar_added += 1

    gar_out_feats = [
        {
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(r["lon"], 5), round(r["lat"], 5)]},
            "properties": {
                "nombre": r["nombre"],
                "dir": r["direccion"],
                "barrio": r["barrio"],
                "tipo": r["tipo"],
                "pisos": r["pisos"],
                "fee": r["fee"],
                "horas": r["horas"],
                "cap": r["capacidad"],
                "src": r["src"],
            },
        }
        for r in gar_records
    ]
    print(f"  Garages merged: total={len(gar_out_feats)} (enriched={osm_gar_enriched}, osm_new={osm_gar_added})", flush=True)

    # Special curb zones: Carga y Descarga + Paradas Taxis + Cajones Motos
    cajones_feats = []

    def snap_special(lon, lat, kind, label, horario, src):
        pt_xy = Point(to_xy(lon, lat))
        best_v = None
        best_d = 20.0
        for vi in vereda_tree.query(pt_xy.buffer(20.0)):
            d = pt_xy.distance(vereda_geoms[vi])
            if d < best_d:
                best_d = d
                best_v = veredas[vi]
        if best_v is not None:
            if kind == "carga_descarga":
                best_v["cajon_n"] += 1
            elif kind == "parada_taxi":
                best_v["taxi_n"] += 1
        cajones_feats.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
            "properties": {
                "kind": kind,
                "label": label,
                "horario": horario,
                "calle": best_v["calle"] if best_v else "",
                "barrio": best_v["barrio"] if best_v else "",
                "src": src,
            },
        })

    for f in carga_gj["features"]:
        g = f.get("geometry")
        if g and g.get("type") == "Point":
            snap_special(g["coordinates"][0], g["coordinates"][1], "carga_descarga", fix_mojibake(f["properties"].get("DIRECCION") or "Cajón Azul"), "Lun-Vie 8-20 / Sab 8-13", "gcba_carga")
    for f in taxi_gj["features"]:
        g = f.get("geometry")
        if g and g.get("type") == "Point":
            snap_special(g["coordinates"][0], g["coordinates"][1], "parada_taxi", fix_mojibake(f["properties"].get("dirreccion") or "Parada Taxis"), "24 horas", "gcba_taxi_2026")
    for f in motos_gj["features"]:
        g = f.get("geometry")
        if g and g.get("type") == "Point":
            snap_special(g["coordinates"][0], g["coordinates"][1], "cajon_motos", fix_mojibake(f["properties"].get("DIRECCION") or f["properties"].get("CALLE") or "Cajón Motos"), "24 horas (exclusivo motos)", "gcba_motos")

    # === [8/8] Export compact GeoJSON layers + comprehensive audit report ===
    print("=== [8/8] Writing GeoJSON outputs & CABA audit report ===", flush=True)
    RULE_LABELS = {
        0: "Permitido 24h (Gratis)",
        1: "Avenida: Prohibido hábiles 7-21h",
        2: "Prohibido 24h",
        3: "Prohibido hábiles 7-21h (excepción)",
        4: "Permitido 24h (45°/90°/paralelo ciclovía)",
        5: "Medido — Tarifa Simple (Lun-Vie 8-20 / Sáb 8-13)",
        6: "Medido — Tarifa Progresiva (Lun-Vie 8-20 / Sáb 8-13)",
    }

    veredas_out_feats = []
    rule_counts = Counter()
    barrio_stats = defaultdict(lambda: Counter())

    for v in veredas:
        rule_counts[v["rule"]] += 1
        b = v["barrio"] or "SIN_BARRIO"
        barrio_stats[b]["veredas"] += 1
        barrio_stats[b][f"rule_{v['rule']}"] += 1
        if v["osm"]:
            barrio_stats[b]["osm_cov"] += 1
        if v["conflict"]:
            barrio_stats[b]["conflicts"] += 1
        if v["mly_np"] + v["mly_ns"] > 0:
            barrio_stats[b]["mly_prohib_veredas"] += 1
        if v["mly_conf"] == 2:
            barrio_stats[b]["mly_undoc_flags"] += 1
        if v["bus_n"] > 0:
            barrio_stats[b]["veredas_with_bus"] += 1
        if v["tarifa"]:
            barrio_stats[b][f"tarifa_{v['tarifa']}"] += 1

        props = {
            "id": v["id"],
            "calle": v["calle"],
            "tipo": v["tipo"],
            "sent": v["sentido"],
            "lado": v["lado"],
            "alt": v["altura"],
            "par": v["paridad"],
            "barrio": v["barrio"],
            "com": v["comuna"],
            "rule": v["rule"],
            "rtxt": RULE_LABELS[v["rule"]],
            "tar": v["tarifa"],
            "tzon": v["tarifa_zona"],
            "thor": v["tarifa_hor"],
            "exc": v["exc"],
            "cic": v["cic"],
            "cics": v["cic_side"],
            "mb": v["mb"],
            "f6594": v["flipped_6594"],
            "bus": v["bus_n"],
            "caj": v["cajon_n"],
            "tax": v["taxi_n"],
            "osm": v["osm"],
            "conf": v["conflict"],
            "mnp": v["mly_np"] + v["mly_ns"],
            "mcic": v["mly_cic"],
            "mcnf": v["mly_conf"],
            "conv": v["conv"],
        }
        veredas_out_feats.append({
            "type": "Feature",
            "geometry": v["geom_raw"],
            "properties": props,
        })

    sizes = {}
    sizes["veredas.geojson"] = write_geojson(os.path.join(OUT_DIR, "veredas.geojson"), veredas_out_feats)
    sizes["zonas_tarifadas.geojson"] = write_geojson(os.path.join(OUT_DIR, "zonas_tarifadas.geojson"), tarif_zones)
    sizes["paradas_colectivo_pts.geojson"] = write_geojson(os.path.join(OUT_DIR, "paradas_colectivo_pts.geojson"), bus_pts_feats)
    sizes["paradas_colectivo_zonas.geojson"] = write_geojson(os.path.join(OUT_DIR, "paradas_colectivo_zonas.geojson"), bus_zones_feats)
    sizes["garajes.geojson"] = write_geojson(os.path.join(OUT_DIR, "garajes.geojson"), gar_out_feats)
    sizes["cajones_especiales.geojson"] = write_geojson(os.path.join(OUT_DIR, "cajones_especiales.geojson"), cajones_feats)
    sizes["mapillary_signs.geojson"] = write_geojson(os.path.join(OUT_DIR, "mapillary_signs.geojson"), mly_out_feats)
    sizes["osm_signs.geojson"] = write_geojson(os.path.join(OUT_DIR, "osm_signs.geojson"), osm_signs_feats)
    sizes["ciclovias.geojson"] = write_geojson(os.path.join(OUT_DIR, "ciclovias.geojson"), cic_clean_feats)
    sizes["metrobus.geojson"] = write_geojson(os.path.join(OUT_DIR, "metrobus.geojson"), mb_clean_feats)
    sizes["barrios.geojson"] = write_geojson(os.path.join(OUT_DIR, "barrios.geojson"), barrios_clean_feats)

    report = {
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_sec": round(time.time() - t0, 1),
        "totals": {
            "veredas": len(veredas),
            "rules": {RULE_LABELS[k]: v for k, v in sorted(rule_counts.items())},
            "rules_by_code": dict(sorted(rule_counts.items())),
            "flipped_ley_6594": sum(v["flipped_6594"] for v in veredas),
            "conv_reconciliation": dict(conv_stats),
            "tarifa_simple_veredas": sum(1 for v in veredas if v["tarifa"] == "simple"),
            "tarifa_progresiva_veredas": sum(1 for v in veredas if v["tarifa"] == "progresiva"),
            "tarifa_kml_tramos_raw": len(tarif_tramos),
            "veredas_with_bus_stop": sum(1 for v in veredas if v["bus_n"] > 0),
            "bus_stops_total": len(bus_pts_feats),
            "bus_stops_osm_only": osm_bus_added,
            "bus_stops_verif": dict(bus_verif_counts),
            "bus_20m_zones": len(bus_zones_feats),
            "garages_total": len(gar_out_feats),
            "garages_osm_enriched": osm_gar_enriched,
            "garages_osm_new": osm_gar_added,
            "cajones_carga_descarga": len(carga_gj["features"]),
            "paradas_taxis": len(taxi_gj["features"]),
            "cajones_motos": len(motos_gj["features"]),
            "osm_covered_veredas": sum(1 for v in veredas if v["osm"]),
            "osm_conflicts": sum(v["conflict"] for v in veredas),
            "osm_traffic_signs": len(osm_signs_feats),
            "mapillary_raw_signs": len(mly_feats_in),
            "mapillary_kept_signs": len(mly_out_feats),
            "mapillary_stats": dict(mly_stats),
            "veredas_with_mly_prohib": sum(1 for v in veredas if (v["mly_np"] + v["mly_ns"]) > 0),
            "veredas_mly_flags_undoc": sum(1 for v in veredas if v["mly_conf"] == 2),
            "veredas_mly_confirms_prohib": sum(1 for v in veredas if v["mly_conf"] == 1),
            "ciclovia_side_resolution": dict(cic_side_resolved_by),
        },
        "geojson_sizes_bytes": sizes,
        "by_barrio": {k: dict(v) for k, v in sorted(barrio_stats.items())},
    }
    rep_path = os.path.join(OUT_DIR, "pipeline_report.json")
    with open(rep_path, "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=2)
    print(f"DONE in {time.time()-t0:.1f}s -> {rep_path}", flush=True)


if __name__ == "__main__":
    main()
