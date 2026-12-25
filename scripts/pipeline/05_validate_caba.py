#!/usr/bin/env python3
"""Validate full-CABA fused GeoJSON + PMTiles outputs across key neighborhoods and ground-truth cases."""
import gzip
import json
import math
import os
from collections import Counter
from pmtiles.reader import MmapSource, Reader

OUT_DIR = "/home/antigravity/caba_estacionamiento_pipeline/data/out"


def deg2tile(lat, lon, z):
    n = 2 ** z
    x = int((lon + 180.0) / 360.0 * n)
    lat_r = math.radians(lat)
    y = int((1.0 - math.asinh(math.tan(lat_r)) / math.pi) / 2.0 * n)
    return x, y


def main():
    rep = json.load(open(os.path.join(OUT_DIR, "pipeline_report.json"), encoding="utf-8"))
    print("=== PIPELINE SUMMARY ===")
    for k, v in rep["totals"].items():
        if not isinstance(v, dict):
            print(f"  {k:32s}: {v}")
        else:
            print(f"  {k}:")
            for sk, sv in v.items():
                print(f"    {str(sk):46s}: {sv}")

    print("\n=== CHECKING GROUND-TRUTH PALERMO CASES ===")
    ver = json.load(open(os.path.join(OUT_DIR, "veredas.geojson"), encoding="utf-8"))["features"]
    mly = json.load(open(os.path.join(OUT_DIR, "mapillary_signs.geojson"), encoding="utf-8"))["features"]

    checks = [
        ("DRESCO", "2542"),
        ("COSTA RICA", "5401"),
        ("COSTA RICA", "5202"),
        ("GUATEMALA", "5801"),
        ("AGUERO", "1601"),     # Hospital Alemán / Recoleta Progresiva Feb-25
        ("GASCON", "401"),      # Hospital Italiano / Almagro Tarifado Feb-25
        ("JUANA MANSO", "1501"),# Puerto Madero Tarifado
        ("FLORIDA", ""),        # Peatonal
        ("9 DE JULIO", ""),     # Metrobus
    ]
    for st, alt in checks:
        found = [
            f["properties"]
            for f in ver
            if st in (f["properties"]["calle"] or "").upper()
            and (not alt or alt in (f["properties"]["alt"] or ""))
        ]
        if found:
            p = found[0]
            print(
                f"  {p['calle']:26s} {p['alt']:12s} {p['lado']} | barrio={p['barrio']:14s} | "
                f"rule={p['rule']} ({p['rtxt']}) | tar={p['tar'] or '-':10s} | bus={p['bus']} mnp={p['mnp']} mcic={p['mcic']} conf={p['conf']}"
            )
        else:
            print(f"  NOT FOUND: {st} {alt}")

    # Verify our 4 ground-truth Mapillary sign IDs after angular/persistence filtering!
    print("\n=== GROUND-TRUTH MAPILLARY SIGN IDS ===")
    mly_by_id = {f["properties"]["id"]: f["properties"] for f in mly}
    for sid, expected in [
        ("3861499287444405", "DRESCO true positive -> valid on DRESCO"),
        ("8240176052727460", "Juan B Justo/Costa Rica corner -> MUST match JUSTO, JUAN B. AV. (NOT Costa Rica!)"),
        ("1797307677597949", "Godoy Cruz/Costa Rica ciclovia -> MUST remap to ciclovia_remapped on GODOY CRUZ (NOT Costa Rica!)"),
        ("1586274722317384", "Guatemala 5801 ciclovia -> MUST remap to ciclovia_remapped on GUATEMALA"),
        ("376140450389798", "Bus 152 disabled-persons -> MUST BE FILTERED OUT"),
    ]:
        p = mly_by_id.get(sid)
        if p:
            print(f"  {sid}: KEPT cat={p['cat']} status={p['status']} calle={p['calle']} {p['altura']} ang={p['ang']}° dist={p['dist']}m | ({expected})")
        else:
            print(f"  {sid}: FILTERED OUT | ({expected})")

    # Inspect PMTiles real tile sizes at z12, z14, z15, z16 across 6 barrios!
    pm_path = os.path.join(OUT_DIR, "caba_estacionamiento.pmtiles")
    if os.path.exists(pm_path):
        print(f"\n=== PMTILES REAL TILE WEIGHTS ({os.path.getsize(pm_path)/1024/1024:.2f} MB total) ===")
        spots = [
            ("Microcentro (Obelisco)", -34.6037, -58.3816),
            ("Palermo Soho", -34.5880, -58.4290),
            ("Recoleta (Hosp. Alemán)", -34.5917, -58.4027),
            ("Almagro (Hosp. Italiano)", -34.6061, -58.4258),
            ("Caballito", -34.6186, -58.4426),
            ("Belgrano", -34.5618, -58.4563),
        ]
        with open(pm_path, "rb") as f:
            r = Reader(MmapSource(f))
            for z in (12, 14, 15, 16):
                szs = []
                for nm, lat, lon in spots:
                    tx, ty = deg2tile(lat, lon, z)
                    tile = r.get(z, tx, ty)
                    szs.append((nm, len(tile) if tile else 0))
                avg_kb = sum(s[1] for s in szs) / len(szs) / 1024
                max_nm, max_b = max(szs, key=lambda x: x[1])
                print(f"  z{z}: avg={avg_kb:5.1f} KB  max={max_b/1024:5.1f} KB ({max_nm}) | details: " + ", ".join(f"{n.split()[0]}={b/1024:.1f}KB" for n, b in szs))

    # Gzip size of all GeoJSONs combined
    total_raw = sum(rep["geojson_sizes_bytes"].values())
    gz_total = 0
    for fn in rep["geojson_sizes_bytes"]:
        raw_b = open(os.path.join(OUT_DIR, fn), "rb").read()
        gz_total += len(gzip.compress(raw_b, compresslevel=6))
    print(f"\n=== TOTAL GEOJSON FOOTPRINT ===")
    print(f"  Uncompressed GeoJSON (11 layers): {total_raw/1024/1024:.2f} MB")
    print(f"  Gzipped GeoJSON (11 layers):      {gz_total/1024/1024:.2f} MB")


if __name__ == "__main__":
    main()
