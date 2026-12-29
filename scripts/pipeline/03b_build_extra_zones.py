#!/usr/bin/env python3
"""Build CABA special parking restriction layers (Entornos, Zonas Restringidas, Extras Urbanos).

Generates 5 compact GeoJSON layers into /home/antigravity/caba_estacionamiento_pipeline/data/out/:
  1. entornos_restriccion.geojson  (Point):
       - escuela    (Art. 7.1.9 l.2 ±10m horas de clase + Art. 7.1.23 / Ley 6.546 Sube y Baja)
       - salud      (Art. 7.1.9 l.1/l.8 ±10m 24h: hospitales, sanatorios, clínicas, CESAC)
       - emergencia (Art. 7.1.9 g + 7.1.7 + 7.1.12: comisarías y bomberos, prohib. estac. y det. 24h sin cartel)
       - paso_nivel (Art. 7.1.9 b ±50m a cada lado = 100m totales)
       - subte      (Art. 7.1.9 k + 7.1.12: bocas de subte 24h sin cartel)
       - banco      (Art. 7.1.9 l.5 + 7.1.7: ±10m horario bancario Lun-Vie 10-15h, sin detención)
       - embajada   (Cap. 7.2 Art. 7.2.2-7.2.3: embajadas y consulados en horario de atención)
  2. pasos_nivel_zonas.geojson     (LineString): ±50m curb zones along streets crossing railway level crossings
  3. zonas_restringidas.geojson    (Polygon): Área Ambiental Buenos Aires Centro (Ley 5.786, Lun-Vie 11-16h)
  4. vias_restringidas.geojson     (LineString):
       - convivencia      (Art. 7.1.9 a + 7.1.12: calles de convivencia y peatonales, 24h sin cartel)
       - carril_exclusivo (Art. 7.1.9 n: carriles exclusivos Av. Córdoba, Pueyrredón, Jujuy, Entre Ríos, Callao + OSM)
       - puente_tunel     (Art. 7.1.8 c + 7.1.12: túneles, pasos bajo nivel y puentes, 24h sin cartel)
  5. extras_urbanos.geojson        (Point):
       - feria   (Art. 7.1.9 ñ: 184 Ferias Barriales FIAB con día y horario exacto)
       - deck    (Res. 1/2016 y 1/2026: decks gastronómicos con permiso OTORGADO geocodificados en callejero)
       - ecobici (Estaciones Ecobici emplazadas en CALZADA)
"""
import csv
import json
import math
import os
import re
import time
import unicodedata
from collections import Counter, defaultdict

from shapely.geometry import LineString, MultiLineString, Point, Polygon
from shapely.ops import substring, unary_union
from shapely.strtree import STRtree

RAW_DIR = "/home/antigravity/caba_estacionamiento_pipeline/data/raw"
BA_EXTRA = os.path.join(RAW_DIR, "ba_extra")
OUT_DIR = "/home/antigravity/caba_estacionamiento_pipeline/data/out"

LAT0 = -34.6037
LON0 = -58.3816
KX = 111320.0 * math.cos(math.radians(LAT0))
KY = 110540.0


def to_xy(lon: float, lat: float):
    return ((lon - LON0) * KX, (lat - LAT0) * KY)


def to_ll(x: float, y: float):
    return (round(LON0 + x / KX, 5), round(LAT0 + y / KY, 5))


def geom_to_xy(g):
    gt = g.get("type")
    c = g.get("coordinates")
    if not c:
        return None
    if gt == "Point":
        return Point(to_xy(c[0], c[1]))
    if gt == "LineString":
        pts = [to_xy(p[0], p[1]) for p in c]
        return LineString(pts) if len(pts) >= 2 else None
    if gt == "MultiLineString":
        lines = [[to_xy(p[0], p[1]) for p in part] for part in c if len(part) >= 2]
        if not lines:
            return None
        return LineString(lines[0]) if len(lines) == 1 else MultiLineString(lines)
    if gt == "Polygon":
        rings = [[to_xy(p[0], p[1]) for p in ring] for ring in c if len(ring) >= 4]
        return Polygon(rings[0], rings[1:]) if rings else None
    if gt == "MultiPolygon":
        polys = []
        for poly in c:
            rings = [[to_xy(p[0], p[1]) for p in ring] for ring in poly if len(ring) >= 4]
            if rings:
                polys.append(Polygon(rings[0], rings[1:]))
        return unary_union(polys) if polys else None
    return None


def fix_mojibake(s) -> str:
    if not s or not isinstance(s, str):
        return ""
    s = s.strip()
    if any(ch in s for ch in ("Ã", "Â", "â€")):
        try:
            s = s.encode("latin1").decode("utf-8")
        except Exception:
            pass
    s = (
        s.replace("Â°", "°")
        .replace("Ã‘", "Ñ")
        .replace("Ãš", "Ú")
        .replace("Ã‰", "É")
        .replace("Ã“", "Ó")
        .replace("Ã ", "Á")
    )
    return re.sub(r"\s+", " ", s).strip()


def norm_street(s: str) -> str:
    s = fix_mojibake(s).upper()
    s = "".join(ch for ch in unicodedata.normalize("NFD", s) if unicodedata.category(ch) != "Mn")
    s = re.sub(
        r"\b(AV\.?|AVENIDA|DR\.?|GRAL\.?|GENERAL|TTE\.?|CNEL\.?|PTE\.?|PRESIDENTE|PRES\.?|ING\.?|INT\.?|PJE\.?|PASAJE|BVD\.?|BOULEVARD)\b",
        " ",
        s,
    )
    s = re.sub(r"[^A-Z0-9 ]+", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def parse_caba_coord(val, is_lon: bool):
    s = str(val or "").strip().replace(",", ".")
    if not s:
        return None
    try:
        v = float(s)
        if (is_lon and -58.6 <= v <= -58.3) or (not is_lon and -34.75 <= v <= -34.5):
            return v
    except ValueError:
        pass
    sign = -1.0 if s.startswith("-") else 1.0
    digits = re.sub(r"[^0-9]", "", s)
    if len(digits) >= 5:
        try:
            v = sign * float(digits[:2] + "." + digits[2:])
            if (is_lon and -58.6 <= v <= -58.3) or (not is_lon and -34.75 <= v <= -34.5):
                return v
        except ValueError:
            pass
    return None


def parse_feria_day(dia_raw: str) -> int:
    s = norm_street(dia_raw)
    if "DOM" in s:
        return 0
    if "LUN" in s:
        return 1
    if "MAR" in s:
        return 2
    if "MIE" in s:
        return 3
    if "JUE" in s:
        return 4
    if "VIE" in s:
        return 5
    if "SAB" in s:
        return 6
    return -1


def parse_feria_hours(hor_raw: str) -> tuple[int, int, str]:
    s = fix_mojibake(hor_raw)
    nums = re.findall(r"(\d{1,2})(?::(\d{2}))?", s)
    if len(nums) >= 2:
        h0 = int(nums[0][0]) * 60 + int(nums[0][1] or 0)
        h1 = int(nums[1][0]) * 60 + int(nums[1][1] or 0)
        if 0 <= h0 < h1 <= 24 * 60:
            lbl = f"{h0 // 60:02d}:{h0 % 60:02d}–{h1 // 60:02d}:{h1 % 60:02d} h"
            return h0, h1, lbl
    return 480, 840, "08:00–14:00 h"


def write_geojson(path: str, features: list):
    fc = {"type": "FeatureCollection", "features": features}
    with open(path, "w", encoding="utf-8") as f:
        json.dump(fc, f, ensure_ascii=False, separators=(",", ":"))
    sz = os.path.getsize(path)
    print(f"  Wrote {os.path.basename(path):32s} features={len(features):6d}  size={sz/1024:7.1f} KB", flush=True)
    return sz


def main():
    t0 = time.time()
    print("=== [Extra Zones] Loading base CABA geometry & raw sources ===", flush=True)

    barrios_gj = json.load(open(os.path.join(RAW_DIR, "barrios.geojson"), encoding="utf-8"))
    cal_gj = json.load(open(os.path.join(RAW_DIR, "callejero.geojson"), encoding="utf-8"))
    mb_gj = json.load(open(os.path.join(RAW_DIR, "metrobus_recorrido.geojson"), encoding="utf-8"))
    ver_gj = json.load(open(os.path.join(OUT_DIR, "veredas.geojson"), encoding="utf-8"))
    mly_gj = json.load(open(os.path.join(OUT_DIR, "mapillary_signs.geojson"), encoding="utf-8"))
    osm_extra = json.load(open(os.path.join(RAW_DIR, "osm_caba_extra_zones.json"), encoding="utf-8"))

    # Build CABA boundary + barrio lookup
    barrio_polys = []
    barrio_names = []
    for f in barrios_gj["features"]:
        g = geom_to_xy(f["geometry"])
        if g is not None:
            barrio_polys.append(g)
            barrio_names.append(fix_mojibake(f["properties"].get("nombre") or f["properties"].get("BARRIO") or ""))
    barrio_tree = STRtree(barrio_polys)
    caba_poly = unary_union(barrio_polys).buffer(45.0)

    def lookup_barrio(pt_xy: Point) -> str:
        for bi in barrio_tree.query(pt_xy):
            if barrio_polys[bi].contains(pt_xy):
                return barrio_names[bi]
        return ""

    # Index recent Mapillary no_parking / no_stopping signs to corroborate school curb restrictions
    mly_prohib_pts = []
    for f in mly_gj["features"]:
        p = f["properties"]
        if p.get("recent") == 1 and p.get("cat") in ("no_parking", "no_stopping"):
            c = f["geometry"]["coordinates"]
            mly_prohib_pts.append(Point(to_xy(c[0], c[1])))
    mly_tree = STRtree(mly_prohib_pts) if mly_prohib_pts else None

    # Index Metrobus to avoid duplicating Metrobus inside carriles_exclusivos
    mb_geoms = [g for g in (geom_to_xy(f["geometry"]) for f in mb_gj["features"]) if g is not None]
    mb_tree = STRtree(mb_geoms) if mb_geoms else None

    # Index callejero by normalized street name for deck geocoding + intersection snapping
    cal_by_norm = defaultdict(list)
    cal_by_official = defaultdict(list)
    cal_lines_all = []
    for f in cal_gj["features"]:
        g = geom_to_xy(f["geometry"])
        if g is None:
            continue
        ls = g if isinstance(g, LineString) else (max(g.geoms, key=lambda x: x.length) if isinstance(g, MultiLineString) else None)
        if ls is None or ls.length < 1.0:
            continue
        p = f["properties"]
        nom_of = fix_mojibake(p.get("nomoficial") or "")
        nom_map = fix_mojibake(p.get("nom_mapa") or nom_of)
        cal_by_official[nom_of.upper()].append((ls, p, f["geometry"]))
        for nm in {norm_street(nom_of), norm_street(nom_map)}:
            if nm:
                cal_by_norm[nm].append((ls, p))
        cal_lines_all.append((ls, p, f["geometry"]))

    def street_intersection_ll(name_a: str, name_b: str, fallback_ll: tuple[float, float]) -> list[float]:
        segs_a = [x[0] for x in cal_by_official.get(name_a.upper(), [])]
        segs_b = [x[0] for x in cal_by_official.get(name_b.upper(), [])]
        best_pt = None
        best_d = 45.0
        for sa in segs_a:
            for sb in segs_b:
                d = sa.distance(sb)
                if d < best_d:
                    best_d = d
                    if d < 0.5:
                        inter = sa.intersection(sb)
                        if not inter.is_empty:
                            best_pt = inter.centroid
                    else:
                        # midpoint of closest endpoints
                        p1 = sa.interpolate(sa.project(sb.centroid))
                        p2 = sb.interpolate(sb.project(p1))
                        best_pt = Point((p1.x + p2.x) / 2.0, (p1.y + p2.y) / 2.0)
        if best_pt is not None:
            return list(to_ll(best_pt.x, best_pt.y))
        return [round(fallback_ll[0], 5), round(fallback_ll[1], 5)]

    # =========================================================================
    # 1) ENTORNOS DE RESTRICCIÓN (Escuelas, Salud, Emergencias, Pasos a nivel, Subte, Bancos, Embajadas)
    # =========================================================================
    print("=== [1/4] Building entornos_restriccion + pasos_nivel_zonas ===", flush=True)
    entornos = []
    ent_by_kind_pts = defaultdict(list)  # kind -> list[Point]

    def add_entorno(
        lon: float,
        lat: float,
        kind: str,
        nombre: str,
        dir_txt: str,
        barrio: str,
        sub: str,
        sched: str,
        rad: int,
        src: str,
        dedup_m: float = 28.0,
        mly_flag: int = 0,
    ) -> bool:
        pt_xy = Point(to_xy(lon, lat))
        if not caba_poly.contains(pt_xy):
            return False
        existing = ent_by_kind_pts[kind]
        if dedup_m > 0 and existing:
            for ep in existing:
                if pt_xy.distance(ep) <= dedup_m:
                    return False
        existing.append(pt_xy)
        b_clean = fix_mojibake(barrio) or lookup_barrio(pt_xy)
        entornos.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
            "properties": {
                "kind": kind,
                "nombre": fix_mojibake(nombre)[:90],
                "dir": fix_mojibake(dir_txt)[:80],
                "barrio": b_clean,
                "sub": fix_mojibake(sub)[:70],
                "sched": sched,
                "rad": rad,
                "mly": mly_flag,
                "src": src,
            },
        })
        return True

    # 1a. Escuelas / Colegios / Jardines (BA Data establecimientos-educativos, grouped by building coord)
    edu_gj = json.load(open(os.path.join(BA_EXTRA, "establecimientos-educativos.geojson"), encoding="utf-8"))
    edu_groups = defaultdict(list)
    for f in edu_gj["features"]:
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        key = (round(lon, 4), round(lat, 4))
        edu_groups[key].append((lon, lat, f["properties"]))

    def summarize_edu_levels(props_list) -> str:
        lvls = []
        txt = " ".join(fix_mojibake(str(p.get("nivel_moda") or "")) for p in props_list).lower()
        for tok, lbl in [
            ("inicial", "Inicial"),
            ("primari", "Primaria"),
            ("secundari", "Secundaria"),
            ("especial", "Especial"),
            ("superior", "Terciario"),
            ("adult", "Adultos"),
        ]:
            if tok in txt and lbl not in lvls:
                lvls.append(lbl)
        gest = sorted({fix_mojibake(str(p.get("gestion") or "")) for p in props_list if p.get("gestion")})
        parts = []
        if lvls:
            parts.append(" · ".join(lvls[:3]))
        if gest:
            parts.append(gest[0])
        return " · ".join(parts) or "Establecimiento educativo"

    for _, items in edu_groups.items():
        lon = sum(x[0] for x in items) / len(items)
        lat = sum(x[1] for x in items) / len(items)
        pt_xy = Point(to_xy(lon, lat))
        props_list = [x[2] for x in items]
        names = [fix_mojibake(str(p.get("nombre") or "")) for p in props_list if p.get("nombre")]
        main_name = names[0] if names else "Establecimiento Educativo"
        if len(set(names)) > 1:
            main_name = f"{main_name} (+{len(set(names)) - 1})"
        dir_txt = fix_mojibake(str(props_list[0].get("dirreccion") or props_list[0].get("direccion") or ""))
        barrio = fix_mojibake(str(props_list[0].get("barrio") or ""))
        mly_flag = 0
        if mly_tree is not None:
            for mi in mly_tree.query(pt_xy.buffer(35.0)):
                if pt_xy.distance(mly_prohib_pts[mi]) <= 35.0:
                    mly_flag = 1
                    break
        add_entorno(
            lon,
            lat,
            "escuela",
            main_name,
            dir_txt,
            barrio,
            summarize_edu_levels(props_list),
            "school",
            10,
            "gcba_edu",
            dedup_m=24.0,
            mly_flag=mly_flag,
        )

    # 1b. Universidades (BA Data)
    uni_path = os.path.join(BA_EXTRA, "universidades.geojson")
    if os.path.exists(uni_path):
        uni_gj = json.load(open(uni_path, encoding="utf-8"))
        for f in uni_gj.get("features", []):
            g = f.get("geometry")
            if not g or g.get("type") != "Point":
                continue
            lon, lat = g["coordinates"][:2]
            p = f["properties"]
            pt_xy = Point(to_xy(lon, lat))
            mly_flag = 0
            if mly_tree is not None:
                for mi in mly_tree.query(pt_xy.buffer(35.0)):
                    if pt_xy.distance(mly_prohib_pts[mi]) <= 35.0:
                        mly_flag = 1
                        break
            nm = fix_mojibake(str(p.get("nombre") or "Universidad"))
            ua = fix_mojibake(str(p.get("unidad_aca") or ""))
            add_entorno(
                lon,
                lat,
                "escuela",
                f"{nm} · {ua}".strip(" ·") if ua and ua.lower() not in nm.lower() else nm,
                str(p.get("dirreccion") or p.get("direccion") or ""),
                str(p.get("barrio") or ""),
                "Facultad / Universidad",
                "school",
                10,
                "gcba_uni",
                dedup_m=28.0,
                mly_flag=mly_flag,
            )

    # 1c. Salud: Hospitales + Clínicas Privadas + CESAC
    for fn, sub_default, src_tag in [
        ("hospitales.json", "Hospital Público", "gcba_hosp"),
        ("centros-salud-accion-comunitaria-cesac.json", "CeSAC (Centro de Salud)", "gcba_cesac"),
    ]:
        gj = json.load(open(os.path.join(BA_EXTRA, fn), encoding="utf-8"))
        for f in gj["features"]:
            g = f.get("geometry")
            if not g or g.get("type") != "Point":
                continue
            lon, lat = g["coordinates"][:2]
            p = f["properties"]
            add_entorno(
                lon,
                lat,
                "salud",
                str(p.get("nombre") or sub_default),
                str(p.get("dirreccion") or p.get("direccion") or ""),
                str(p.get("barrio") or ""),
                str(p.get("tipo") or sub_default),
                "24h",
                10,
                src_tag,
                dedup_m=28.0,
            )

    with open(os.path.join(BA_EXTRA, "centros-salud-privados.csv"), encoding="utf-8", errors="ignore") as f:
        for row in csv.DictReader(f, delimiter=";"):
            lon = parse_caba_coord(row.get("long"), True)
            lat = parse_caba_coord(row.get("lat"), False)
            if lon is None or lat is None:
                continue
            dir_txt = f"{row.get('calle', '')} {row.get('altura', '')}".strip()
            add_entorno(
                lon,
                lat,
                "salud",
                str(row.get("nombre") or "Centro de Salud Privado"),
                dir_txt,
                str(row.get("barrio") or ""),
                "Sanatorio / Clínica privada",
                "24h",
                10,
                "gcba_salud_priv",
                dedup_m=28.0,
            )

    # 1d. Emergencias: Comisarías + Cuarteles de Bomberos (PROHIBIDO ESTACIONAR Y DETENERSE 24h SIN CARTEL)
    com_gj = json.load(open(os.path.join(BA_EXTRA, "comisarias-policia-ciudad.json"), encoding="utf-8"))
    for f in com_gj["features"]:
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        p = f["properties"]
        add_entorno(
            lon,
            lat,
            "emergencia",
            str(p.get("nombre") or "Comisaría Policía de la Ciudad"),
            str(p.get("direccion") or f"{p.get('calle', '')} {p.get('altura', '')}"),
            str(p.get("barrio") or ""),
            "Comisaría · sin cartel (Art. 7.1.9 g)",
            "24h_ns",
            15,
            "gcba_comisaria",
            dedup_m=25.0,
        )

    bom_gj = json.load(open(os.path.join(BA_EXTRA, "cuarteles-destacamentos-bomberos.json"), encoding="utf-8"))
    for f in bom_gj["features"]:
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        p = f["properties"]
        nm = fix_mojibake(str(p.get("dcia") or p.get("tipo") or "Cuartel de Bomberos"))
        if "bomber" not in nm.lower():
            nm = f"Bomberos · {nm}"
        dir_txt = f"{p.get('calle_ofic', '')} {p.get('altura', '')}".strip()
        add_entorno(
            lon,
            lat,
            "emergencia",
            nm,
            dir_txt,
            str(p.get("barrio") or ""),
            "Cuartel Bomberos · sin cartel (Art. 7.1.9 g)",
            "24h_ns",
            15,
            "gcba_bomberos",
            dedup_m=25.0,
        )

    # 1e. Bocas de Subte (Art. 7.1.9 k, 24h sin cartel)
    sub_gj = json.load(open(os.path.join(BA_EXTRA, "bocas-subte.geojson"), encoding="utf-8"))
    for f in sub_gj["features"]:
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        p = f["properties"]
        linea = fix_mojibake(str(p.get("linea") or ""))
        est = fix_mojibake(str(p.get("estacion") or "Estación Subte"))
        boca = fix_mojibake(str(p.get("numero_de_") or ""))
        dest = fix_mojibake(str(p.get("destino_bo") or ""))
        add_entorno(
            lon,
            lat,
            "subte",
            f"Subte Línea {linea} · {est}" if linea else est,
            f"Boca {boca}{f' ({dest})' if dest and dest != 'None' else ''}".strip(),
            str(p.get("barrio") or ""),
            "Boca de Subte · sin cartel (Art. 7.1.9 k)",
            "24h_nc",
            5,
            "gcba_subte",
            dedup_m=6.0,
        )

    # 1f. Bancos (BA Data bancos_full.csv)
    with open(os.path.join(BA_EXTRA, "bancos_full.csv"), encoding="utf-8", errors="ignore") as f:
        for row in csv.DictReader(f, delimiter=";"):
            lon = parse_caba_coord(row.get("long"), True)
            lat = parse_caba_coord(row.get("lat"), False)
            if lon is None or lat is None:
                continue
            nm = fix_mojibake(str(row.get("nombre") or "Banco"))
            dir_txt = f"{row.get('calle', '')} {row.get('altura', '')}".strip()
            add_entorno(
                lon,
                lat,
                "banco",
                nm,
                dir_txt,
                str(row.get("barrio") or ""),
                "Banco · Lun-Vie 10-15 h (Art. 7.1.9 l.5)",
                "banco",
                10,
                "gcba_bancos",
                dedup_m=20.0,
            )

    # 1g. Embajadas y Consulados (BA Data)
    for fn, prefix, src_tag in [
        ("embajadas.json", "Embajada de", "gcba_embajada"),
        ("consulados.json", "Consulado de", "gcba_consulado"),
    ]:
        gj = json.load(open(os.path.join(BA_EXTRA, fn), encoding="utf-8"))
        for f in gj["features"]:
            g = f.get("geometry")
            if not g or g.get("type") != "Point":
                continue
            lon, lat = g["coordinates"][:2]
            p = f["properties"]
            pais = fix_mojibake(str(p.get("nombre") or ""))
            nm = pais if ("embajada" in pais.lower() or "consulado" in pais.lower()) else f"{prefix} {pais}".strip()
            dir_txt = fix_mojibake(str(p.get("domicilio") or f"{p.get('calle', '')} {p.get('altura', '')}"))
            add_entorno(
                lon,
                lat,
                "embajada",
                nm,
                dir_txt,
                str(p.get("barrio") or ""),
                "Reserva diplomática (Art. 7.2.2 b)",
                "embajada",
                10,
                src_tag,
                dedup_m=20.0,
            )

    # 1h. Fill missing gaps from OSM extra_pois (only if not already covered by BA Data within 35m!)
    OSM_KIND_MAP = {
        "school": ("escuela", "Escuela (OSM)", "school", 10, 40.0),
        "kindergarten": ("escuela", "Jardín (OSM)", "school", 10, 35.0),
        "college": ("escuela", "Instituto / Terciario (OSM)", "school", 10, 40.0),
        "university": ("escuela", "Universidad / Facultad (OSM)", "school", 10, 40.0),
        "hospital": ("salud", "Hospital (OSM)", "24h", 10, 50.0),
        "clinic": ("salud", "Clínica / Centro de Salud (OSM)", "24h", 10, 35.0),
        "police": ("emergencia", "Comisaría / Policía (OSM)", "24h_ns", 15, 40.0),
        "fire_station": ("emergencia", "Bomberos (OSM)", "24h_ns", 15, 40.0),
        "bank": ("banco", "Banco (OSM) · Lun-Vie 10-15 h", "banco", 10, 28.0),
        "diplomatic": ("embajada", "Sede diplomática (OSM)", "embajada", 10, 30.0),
    }
    osm_added_counts = Counter()
    for ep in osm_extra.get("extra_pois", []):
        k = ep.get("kind")
        if k not in OSM_KIND_MAP:
            continue
        target_kind, sub_lbl, sched, rad, dedup_m = OSM_KIND_MAP[k]
        nm = fix_mojibake(ep.get("name") or "")
        if not nm:
            continue
        lon, lat = ep["lon"], ep["lat"]
        mly_flag = 0
        if target_kind == "escuela" and mly_tree is not None:
            pt_xy = Point(to_xy(lon, lat))
            for mi in mly_tree.query(pt_xy.buffer(35.0)):
                if pt_xy.distance(mly_prohib_pts[mi]) <= 35.0:
                    mly_flag = 1
                    break
        if add_entorno(
            lon,
            lat,
            target_kind,
            nm,
            ep.get("addr") or "",
            "",
            sub_lbl,
            sched,
            rad,
            "osm",
            dedup_m=dedup_m,
            mly_flag=mly_flag,
        ):
            osm_added_counts[target_kind] += 1

    # 1i. Pasos ferroviarios a nivel (cluster adjacent multi-track crossing nodes within 40m -> 1 crossing + ±50m curb zones!)
    caba_exact_poly = unary_union(barrio_polys)
    raw_crossings = []
    for lc in osm_extra.get("level_crossings", []):
        pt_xy = Point(to_xy(lc["lon"], lc["lat"]))
        if caba_exact_poly.contains(pt_xy):
            raw_crossings.append((lc["lon"], lc["lat"], pt_xy))

    used = [False] * len(raw_crossings)
    clustered_crossings = []
    for i in range(len(raw_crossings)):
        if used[i]:
            continue
        cluster = [raw_crossings[i]]
        used[i] = True
        for j in range(i + 1, len(raw_crossings)):
            if not used[j] and raw_crossings[i][2].distance(raw_crossings[j][2]) <= 42.0:
                cluster.append(raw_crossings[j])
                used[j] = True
        clon = sum(x[0] for x in cluster) / len(cluster)
        clat = sum(x[1] for x in cluster) / len(cluster)
        clustered_crossings.append((clon, clat, Point(to_xy(clon, clat))))

    # Index veredas for ±50m clipping around railway level crossings
    ver_geoms = []
    ver_meta = []
    for f in ver_gj["features"]:
        g = geom_to_xy(f["geometry"])
        if isinstance(g, LineString) and g.length >= 2.0:
            ver_geoms.append(g)
            ver_meta.append(f["properties"])
    ver_tree = STRtree(ver_geoms)

    paso_nivel_zonas = []
    for clon, clat, pt_xy in clustered_crossings:
        street_names = set()
        barrio = lookup_barrio(pt_xy)
        # Clip every nearby vereda within 50m radius of the crossing
        circle_50 = pt_xy.buffer(52.0)
        for vi in ver_tree.query(circle_50):
            vg = ver_geoms[vi]
            if vg.distance(pt_xy) > 25.0:
                continue
            clipped = vg.intersection(circle_50)
            parts = []
            if isinstance(clipped, LineString) and clipped.length >= 6.0:
                parts.append(clipped)
            elif isinstance(clipped, MultiLineString):
                parts.extend([seg for seg in clipped.geoms if seg.length >= 6.0])
            vp = ver_meta[vi]
            if vp.get("calle"):
                street_names.add(vp["calle"])
            for seg in parts:
                paso_nivel_zonas.append({
                    "type": "Feature",
                    "geometry": {
                        "type": "LineString",
                        "coordinates": [list(to_ll(x, y)) for x, y in seg.coords],
                    },
                    "properties": {
                        "kind": "paso_nivel",
                        "nombre": f"Paso a nivel · {vp.get('calle', 'Cruce ferroviario')}",
                        "calle": vp.get("calle", ""),
                        "barrio": vp.get("barrio", "") or barrio,
                    },
                })
        st_lbl = " / ".join(sorted(street_names)[:2]) or "Cruce ferroviario"
        add_entorno(
            clon,
            clat,
            "paso_nivel",
            f"Paso a nivel · {st_lbl}",
            st_lbl,
            barrio,
            "Prohibido ±50 m a cada lado (100 m totales · Art. 7.1.9 b)",
            "24h",
            50,
            "osm_rail",
            dedup_m=30.0,
        )

    ent_counts = Counter(f["properties"]["kind"] for f in entornos)
    print(f"  Entornos counts: {dict(ent_counts)} (osm_added={dict(osm_added_counts)})", flush=True)
    print(f"  Pasos a nivel clustered={len(clustered_crossings)}, ±50m curb segments={len(paso_nivel_zonas)}", flush=True)

    # =========================================================================
    # 2) ZONAS RESTRINGIDAS POLYGONS: Área Ambiental Buenos Aires Centro (Ley 5.786)
    # =========================================================================
    print("=== [2/4] Building zonas_restringidas (Ley 5.786 Área Ambiental Centro) ===", flush=True)

    # Microcentro / Retiro (Etapa 1): Alem/Paseo Colón, Belgrano, B. de Irigoyen/C. Pellegrini, Santa Fe/Florida/Rojas
    microcentro_ring = [
        street_intersection_ll("SANTA FE AV.", "PELLEGRINI, CARLOS", (-58.3812, -34.5955)),
        street_intersection_ll("SANTA FE AV.", "FLORIDA", (-58.3748, -34.5956)),
        street_intersection_ll("FLORIDA", "ROJAS, RICARDO, DR.", (-58.3746, -34.5973)),
        street_intersection_ll("ROJAS, RICARDO, DR.", "ALEM, LEANDRO N. AV.", (-58.3709, -34.5974)),
        street_intersection_ll("ALEM, LEANDRO N. AV.", "CORDOBA AV.", (-58.3701, -34.5988)),
        street_intersection_ll("ALEM, LEANDRO N. AV.", "CORRIENTES AV.", (-58.3703, -34.6029)),
        street_intersection_ll("ALEM, LEANDRO N. AV.", "RIVADAVIA AV.", (-58.3703, -34.6085)),
        street_intersection_ll("PASEO COLON AV.", "BELGRANO AV.", (-58.3694, -34.6128)),
        street_intersection_ll("BELGRANO AV.", "IRIGOYEN, BERNARDO DE", (-58.3806, -34.6130)),
        street_intersection_ll("IRIGOYEN, BERNARDO DE", "DE MAYO AV.", (-58.3808, -34.6089)),
        street_intersection_ll("PELLEGRINI, CARLOS", "CORRIENTES AV.", (-58.3810, -34.6037)),
        street_intersection_ll("PELLEGRINI, CARLOS", "CORDOBA AV.", (-58.3811, -34.5993)),
    ]
    microcentro_ring.append(microcentro_ring[0])

    # Tribunales (Etapa 2): Cerrito, Av. de Mayo / Rivadavia, Paraná / Montevideo, Av. Córdoba
    tribunales_ring = [
        street_intersection_ll("CORDOBA AV.", "PARANA", (-58.3881, -34.5994)),
        street_intersection_ll("CORDOBA AV.", "CERRITO", (-58.3822, -34.5993)),
        street_intersection_ll("CERRITO", "CORRIENTES AV.", (-58.3821, -34.6037)),
        street_intersection_ll("CERRITO", "RIVADAVIA AV.", (-58.3820, -34.6084)),
        street_intersection_ll("LIMA", "DE MAYO AV.", (-58.3820, -34.6090)),
        street_intersection_ll("DE MAYO AV.", "SAN JOSE", (-58.3863, -34.6091)),
        street_intersection_ll("RIVADAVIA AV.", "PARANA", (-58.3881, -34.6085)),
        street_intersection_ll("MITRE, BARTOLOME", "MONTEVIDEO", (-58.3892, -34.6071)),
        street_intersection_ll("LAVALLE", "MONTEVIDEO", (-58.3893, -34.6025)),
        street_intersection_ll("VIAMONTE", "PARANA", (-58.3881, -34.6005)),
    ]
    tribunales_ring.append(tribunales_ring[0])

    zonas_restringidas_feats = [
        {
            "type": "Feature",
            "geometry": {"type": "Polygon", "coordinates": [microcentro_ring]},
            "properties": {
                "kind": "area_ambiental",
                "nombre": "Área Ambiental Buenos Aires Centro · Microcentro / Retiro",
                "horario": "Lun–Vie hábiles 11:00–16:00 h",
                "ley": "Ley 5.786 (requiere permiso REBAC)",
                "sched": "centro",
            },
        },
        {
            "type": "Feature",
            "geometry": {"type": "Polygon", "coordinates": [tribunales_ring]},
            "properties": {
                "kind": "area_ambiental",
                "nombre": "Área Ambiental Buenos Aires Centro · Tribunales",
                "horario": "Lun–Vie hábiles 11:00–16:00 h",
                "ley": "Ley 5.786 (requiere permiso REBAC)",
                "sched": "centro",
            },
        },
    ]

    # =========================================================================
    # 3) VÍAS RESTRINGIDAS: Calles de convivencia/peatonales, Carriles exclusivos, Puentes/Túneles
    # =========================================================================
    print("=== [3/4] Building vias_restringidas (convivencia, carriles exclusivos, puentes/túneles) ===", flush=True)
    vias_feats = []

    # 3a. Calles de convivencia / peatonales (OSM living_street + pedestrian clipped to CABA + GCBA callejero peatonal)
    conv_seen_geoms = []
    for w in osm_extra.get("living_ped_ways", []):
        coords = w["coords"]
        if len(coords) < 2:
            continue
        ls_xy = LineString([to_xy(p[0], p[1]) for p in coords])
        if ls_xy.length < 8.0 or not caba_poly.contains(ls_xy.interpolate(0.5, normalized=True)):
            continue
        is_ped = w["highway"] == "pedestrian"
        nm = fix_mojibake(w.get("name") or ("Calle peatonal" if is_ped else "Calle de convivencia"))
        conv_seen_geoms.append(ls_xy)
        vias_feats.append({
            "type": "Feature",
            "geometry": {"type": "LineString", "coordinates": coords},
            "properties": {
                "kind": "convivencia",
                "nombre": nm,
                "horario": (
                    "24 horas · calle peatonal (prohibido circular y estacionar, sin cartel)"
                    if is_ped
                    else "24 horas · ambas aceras salvo dársenas demarcadas (sin cartel)"
                ),
                "ley": "Art. 7.1.9 inc. a y Art. 7.1.12",
                "sched": "24h_nc",
            },
        })

    conv_tree = STRtree(conv_seen_geoms) if conv_seen_geoms else None

    # Add GCBA callejero CALLE PEATONAL / PASAJE PEATONAL not already in OSM + PUENTE / TÚNEL
    CARRILES_EXCLUSIVOS_RULES = [
        ("CORDOBA AV.", 100, 4400, "Carril Exclusivo Av. Córdoba", "Lun–Vie hábiles 8:00–20:00 h"),
        ("PUEYRREDON AV.", 1, 2700, "Carril Exclusivo Av. Pueyrredón", "Lun–Vie hábiles 8:00–20:00 h"),
        ("JUJUY AV.", 1, 2200, "Carril Exclusivo Av. Jujuy", "Lun–Vie hábiles 8:00–20:00 h"),
        ("ENTRE RIOS AV.", 1, 2200, "Carril Exclusivo Av. Entre Ríos", "Lun–Vie hábiles 8:00–20:00 h"),
        ("CALLAO AV.", 1, 2200, "Carril Exclusivo Av. Callao", "Lun–Vie hábiles 8:00–20:00 h"),
    ]
    carril_geoms = []

    for ls_xy, p, raw_geom in cal_lines_all:
        tipo_c = fix_mojibake(str(p.get("tipo_c") or "")).upper()
        sentido = fix_mojibake(str(p.get("sentido") or "")).upper()
        nom_of = fix_mojibake(str(p.get("nomoficial") or "")).upper()
        coords = raw_geom["coordinates"]
        if raw_geom["type"] == "MultiLineString":
            coords = max(coords, key=len)
        coords_r = [[round(pt[0], 5), round(pt[1], 5)] for pt in coords]
        if len(coords_r) < 2:
            continue

        # Puentes y túneles (Art. 7.1.8 c: prohibido estacionar y detenerse 24h sin cartel)
        if tipo_c in ("PUENTE", "TÚNEL", "TUNEL"):
            vias_feats.append({
                "type": "Feature",
                "geometry": {"type": "LineString", "coordinates": coords_r},
                "properties": {
                    "kind": "puente_tunel",
                    "nombre": fix_mojibake(str(p.get("nom_mapa") or nom_of or tipo_c)),
                    "horario": "Prohibido estacionar y detenerse 24 h (sin cartel)",
                    "ley": "Art. 7.1.8 inc. c y Art. 7.1.12",
                    "sched": "24h_ns",
                },
            })
            continue

        # Peatonal from GCBA callejero not covered by OSM
        if tipo_c in ("CALLE PEATONAL", "PASAJE PEATONAL") or sentido == "PEATONAL":
            mid = ls_xy.interpolate(0.5, normalized=True)
            dup = False
            if conv_tree is not None:
                for ci in conv_tree.query(mid.buffer(12.0)):
                    if mid.distance(conv_seen_geoms[ci]) <= 12.0:
                        dup = True
                        break
            if not dup and ls_xy.length >= 10.0:
                vias_feats.append({
                    "type": "Feature",
                    "geometry": {"type": "LineString", "coordinates": coords_r},
                    "properties": {
                        "kind": "convivencia",
                        "nombre": fix_mojibake(str(p.get("nom_mapa") or nom_of or "Peatonal")),
                        "horario": "24 horas · ambas aceras (sin cartel)",
                        "ley": "Art. 7.1.9 inc. a y Art. 7.1.12",
                        "sched": "24h_nc",
                    },
                })
            continue

        # Official CABA Carriles Exclusivos corridors (Art. 7.1.9 n)
        for st_key, alt_min, alt_max, label, hor in CARRILES_EXCLUSIVOS_RULES:
            if nom_of == st_key:
                alts = []
                for ak in ("alt_izqini", "alt_izqfin", "alt_derini", "alt_derfin"):
                    try:
                        v = int(float(p.get(ak) or 0))
                        if v > 0:
                            alts.append(v)
                    except Exception:
                        pass
                mid_alt = sum(alts) / len(alts) if alts else 0
                if alt_min <= mid_alt <= alt_max:
                    # Skip if covered by Metrobus
                    mid = ls_xy.interpolate(0.5, normalized=True)
                    on_mb = False
                    if mb_tree is not None:
                        for mi in mb_tree.query(mid.buffer(14.0)):
                            if mid.distance(mb_geoms[mi]) <= 14.0:
                                on_mb = True
                                break
                    if not on_mb:
                        carril_geoms.append(ls_xy)
                        vias_feats.append({
                            "type": "Feature",
                            "geometry": {"type": "LineString", "coordinates": coords_r},
                            "properties": {
                                "kind": "carril_exclusivo",
                                "nombre": label,
                                "horario": hor,
                                "ley": "Art. 7.1.9 inc. n (Carril Exclusivo)",
                                "sched": "ave",
                            },
                        })
                break

    # Supplement Carriles Exclusivos with OSM non-Metrobus bus lanes
    carril_tree = STRtree(carril_geoms) if carril_geoms else None
    for w in osm_extra.get("bus_lane_ways", []):
        coords = w["coords"]
        if len(coords) < 2:
            continue
        ls_xy = LineString([to_xy(p[0], p[1]) for p in coords])
        mid = ls_xy.interpolate(0.5, normalized=True)
        if ls_xy.length < 10.0 or not caba_poly.contains(mid):
            continue
        if mb_tree is not None and any(mid.distance(mb_geoms[mi]) <= 18.0 for mi in mb_tree.query(mid.buffer(18.0))):
            continue
        if carril_tree is not None and any(mid.distance(carril_geoms[ci]) <= 15.0 for ci in carril_tree.query(mid.buffer(15.0))):
            continue
        nm = fix_mojibake(w.get("name") or "Carril exclusivo")
        vias_feats.append({
            "type": "Feature",
            "geometry": {"type": "LineString", "coordinates": coords},
            "properties": {
                "kind": "carril_exclusivo",
                "nombre": f"Carril Exclusivo · {nm}" if "carril" not in nm.lower() else nm,
                "horario": "Lun–Vie hábiles (según señalización del corredor)",
                "ley": "Art. 7.1.9 inc. n (Carril Exclusivo)",
                "sched": "ave",
            },
        })

    vias_counts = Counter(f["properties"]["kind"] for f in vias_feats)
    print(f"  Vias restringidas counts: {dict(vias_counts)}", flush=True)

    # =========================================================================
    # 4) EXTRAS URBANOS: Ferias FIAB + Decks Gastronómicos (OTORGADO) + Ecobici en CALZADA
    # =========================================================================
    print("=== [4/4] Building extras_urbanos (FIAB ferias, decks otorgados, Ecobici calzada) ===", flush=True)
    extras_feats = []

    # 4a. Ferias Itinerantes de Abastecimiento Barrial (FIAB) — snapped to street-block LineStrings
    fer_gj = json.load(open(os.path.join(BA_EXTRA, "ferias-mercados.geojson"), encoding="utf-8"))
    cal_tree_feria = STRtree([c[0] for c in cal_lines_all]) if cal_lines_all else None
    feria_stop = {"AV", "AVENIDA", "CALLE", "DR", "GRAL", "TTE", "CNEL", "ING", "PTE", "DE", "DEL", "LA", "LAS", "LO", "LOS", "Y", "E", "ENTRE", "PLAZA", "PARQUE", "PJE", "PASAJE", "BOULEVARD", "BV", "INT", "SAN", "SANTA"}

    def _feria_tokens(s: str) -> set[str]:
        return {t for t in norm_street(s).split() if len(t) >= 3 and not t.isdigit() and t not in feria_stop}

    for f in fer_gj["features"]:
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        lon, lat = g["coordinates"][:2]
        pt_xy = Point(to_xy(lon, lat))
        if not caba_poly.contains(pt_xy):
            continue
        p = f["properties"]
        dia_raw = fix_mojibake(str(p.get("dia") or ""))
        dow = parse_feria_day(dia_raw)
        h0, h1, hor_clean = parse_feria_hours(str(p.get("horario") or ""))
        dir_raw = fix_mojibake(str(p.get("ubicacion") or p.get("calle") or ""))[:90]

        out_geom = {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]}
        if cal_tree_feria is not None:
            head = re.split(r"\bentre\b|\s-\s|\by\b", dir_raw, flags=re.IGNORECASE)[0]
            head_toks = _feria_tokens(head)
            num_m = re.search(r"\b(\d{2,5})\b", head)
            target_num = int(num_m.group(1)) if num_m else None
            best_ls = None
            best_score = -1e9
            for idx in cal_tree_feria.query(pt_xy.buffer(65.0)):
                ls, cp, _ = cal_lines_all[int(idx)]
                d = pt_xy.distance(ls)
                if d > 65.0:
                    continue
                c_name = fix_mojibake(str(cp.get("nomoficial") or cp.get("nom_mapa") or ""))
                overlap = len(head_toks & _feria_tokens(c_name))
                score = -d + (120.0 + overlap * 25.0 if overlap > 0 else 0.0)
                if target_num is not None:
                    alt_i = cp.get("alt_ini_i") or cp.get("alt_ini_d")
                    alt_f = cp.get("alt_fin_i") or cp.get("alt_fin_d")
                    try:
                        if alt_i is not None and alt_f is not None and int(alt_i) - 50 <= target_num <= int(alt_f) + 50:
                            score += 60.0
                    except (TypeError, ValueError):
                        pass
                if score > best_score:
                    best_score = score
                    best_ls = ls
            if best_ls is not None and best_ls.length >= 15.0:
                seg = best_ls
                if seg.length > 160.0:
                    proj = seg.project(pt_xy)
                    sub = substring(seg, max(0.0, proj - 60.0), min(seg.length, proj + 60.0))
                    if isinstance(sub, LineString) and len(sub.coords) >= 2:
                        seg = sub
                coords_ll = [[round(c_lon, 5), round(c_lat, 5)] for c_lon, c_lat in (to_ll(x, y) for x, y in seg.coords)]
                if len(coords_ll) >= 2:
                    out_geom = {"type": "LineString", "coordinates": coords_ll}

        extras_feats.append({
            "type": "Feature",
            "geometry": out_geom,
            "properties": {
                "kind": "feria",
                "nombre": fix_mojibake(str(p.get("nombre") or "Feria Barrial FIAB")),
                "dir": dir_raw,
                "barrio": fix_mojibake(str(p.get("barrio") or "")) or lookup_barrio(pt_xy),
                "dia": dia_raw.title(),
                "dow": dow,
                "h0": h0,
                "h1": h1,
                "horario": f"{dia_raw.title()} {hor_clean}".strip(),
                "cap": "",
                "src": "gcba_fiab",
            },
        })

    # 4b. Estaciones Ecobici emplazadas en CALZADA (only those physically occupying roadway parking!)
    eco_gj = json.load(open(os.path.join(BA_EXTRA, "estaciones-bicicletas-publicas.geojson"), encoding="utf-8"))
    for f in eco_gj["features"]:
        g = f.get("geometry")
        if not g or g.get("type") != "Point":
            continue
        p = f["properties"]
        if (p.get("EMPLAZAMIE") or "").upper().strip() != "CALZADA":
            continue
        lon, lat = g["coordinates"][:2]
        pt_xy = Point(to_xy(lon, lat))
        if not caba_poly.contains(pt_xy):
            continue
        ancl = str(p.get("ANCLAJES") or "").strip()
        extras_feats.append({
            "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [round(lon, 5), round(lat, 5)]},
            "properties": {
                "kind": "ecobici",
                "nombre": f"Ecobici #{p.get('NUMERO', '')} · {fix_mojibake(str(p.get('NOMBRE') or ''))}".strip(" ·"),
                "dir": fix_mojibake(str(p.get("DIRECCION") or ""))[:80],
                "barrio": fix_mojibake(str(p.get("BARRIO") or "")).title() or lookup_barrio(pt_xy),
                "dia": "",
                "dow": -1,
                "h0": 0,
                "h1": 0,
                "horario": "Dársena Ecobici en calzada (24 h)",
                "cap": f"{ancl} anclajes" if ancl else "",
                "src": "gcba_ecobici",
            },
        })

    # 4c. Decks gastronómicos con permiso OTORGADO (geocoded cleanly against local callejero.geojson)
    def geocode_on_callejero(street_raw: str, alt_raw: str):
        sn = norm_street(street_raw)
        if not sn:
            return None
        m = re.search(r"(\d+)", str(alt_raw or ""))
        if not m:
            return None
        alt_num = int(m.group(1))
        cands = cal_by_norm.get(sn)
        if not cands:
            # Try substring match on last word (surname streets)
            toks = [t for t in sn.split() if len(t) >= 4]
            if toks:
                for k, v in cal_by_norm.items():
                    if all(t in k for t in toks):
                        cands = v
                        break
        if not cands:
            return None
        for ls_xy, cp in cands:
            ranges = []
            for a_k, b_k in (("alt_izqini", "alt_izqfin"), ("alt_derini", "alt_derfin")):
                try:
                    a = int(float(cp.get(a_k) or 0))
                    b = int(float(cp.get(b_k) or 0))
                    if a > 0 and b > 0:
                        ranges.append((min(a, b), max(a, b), a, b))
                except Exception:
                    pass
            for lo, hi, a, b in ranges:
                if lo <= alt_num <= hi:
                    frac = 0.5 if hi == lo else max(0.05, min(0.95, abs(alt_num - a) / (hi - lo)))
                    pt = ls_xy.interpolate(frac, normalized=True)
                    return to_ll(pt.x, pt.y)
        return None

    decks_ok = decks_miss = 0
    deck_seen = set()
    with open(os.path.join(BA_EXTRA, "espacio-publico-decks.csv"), encoding="utf-8", errors="ignore") as f:
        for row in csv.DictReader(f, delimiter=";"):
            if (row.get("Estado") or "").upper().strip() != "OTORGADO":
                continue
            street = fix_mojibake(row.get("DIRECCION") or "")
            alt = fix_mojibake(row.get("Altura") or "")
            coord = geocode_on_callejero(street, alt)
            if not coord:
                decks_miss += 1
                continue
            key = (round(coord[0], 4), round(coord[1], 4))
            if key in deck_seen:
                continue
            deck_seen.add(key)
            decks_ok += 1
            sol = fix_mojibake(row.get("Solicitante") or "")
            extras_feats.append({
                "type": "Feature",
                "geometry": {"type": "Point", "coordinates": [coord[0], coord[1]]},
                "properties": {
                    "kind": "deck",
                    "nombre": f"Deck gastronómico · {sol}" if sol else "Deck gastronómico en calzada",
                    "dir": f"{street} {alt}".strip(),
                    "barrio": fix_mojibake(row.get("Barrio") or ""),
                    "dia": "",
                    "dow": -1,
                    "h0": 0,
                    "h1": 0,
                    "horario": "Ocupa calzada 24 h (permiso GCBA otorgado)",
                    "cap": "",
                    "src": "gcba_decks",
                },
            })

    extras_counts = Counter(f["properties"]["kind"] for f in extras_feats)
    print(f"  Extras urbanos counts: {dict(extras_counts)} (decks geocoded={decks_ok}, missed={decks_miss})", flush=True)

    # Write all 5 compact GeoJSON files
    print("=== Writing extra GeoJSON outputs ===", flush=True)
    write_geojson(os.path.join(OUT_DIR, "entornos_restriccion.geojson"), entornos)
    write_geojson(os.path.join(OUT_DIR, "pasos_nivel_zonas.geojson"), paso_nivel_zonas)
    write_geojson(os.path.join(OUT_DIR, "zonas_restringidas.geojson"), zonas_restringidas_feats)
    write_geojson(os.path.join(OUT_DIR, "vias_restringidas.geojson"), vias_feats)
    write_geojson(os.path.join(OUT_DIR, "extras_urbanos.geojson"), extras_feats)
    print(f"DONE extra zones in {time.time() - t0:.1f}s", flush=True)


if __name__ == "__main__":
    main()
