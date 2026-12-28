#!/usr/bin/env python3
"""Download official Buenos Aires Data datasets for CABA special parking restrictions:
- Entornos sensibles: escuelas, universidades, hospitales, clínicas privadas, CESAC,
  comisarías, bomberos, bocas de subte, bancos, embajadas y consulados.
- Extras urbanos: ferias itinerantes (FIAB), decks gastronómicos otorgados, Ecobici en calzada.
"""
import json
import os
import urllib.request

OUT_DIR = "/home/antigravity/caba_estacionamiento_pipeline/data/raw/ba_extra"

DIRECT_FILES = {
    "bancos_full.csv": "https://cdn.buenosaires.gob.ar/datosabiertos/datasets/ministerio-de-economia-y-finanzas/bancos/bancos.csv",
    "universidades.geojson": "https://cdn.buenosaires.gob.ar/datosabiertos/datasets/ministerio-de-educacion/universidades/universidades.geojson",
}

CKAN_PACKAGES = [
    ("establecimientos-educativos", ("GEOJSON", "JSON", "CSV")),
    ("hospitales", ("GEOJSON", "JSON", "CSV")),
    ("centros-salud-privados", ("CSV", "JSON", "GEOJSON")),
    ("centros-salud-accion-comunitaria-cesac", ("GEOJSON", "JSON", "CSV")),
    ("comisarias-policia-ciudad", ("GEOJSON", "JSON", "CSV")),
    ("cuarteles-destacamentos-bomberos", ("GEOJSON", "JSON", "CSV")),
    ("bocas-subte", ("GEOJSON", "JSON", "CSV")),
    ("embajadas", ("GEOJSON", "JSON", "CSV")),
    ("consulados", ("GEOJSON", "JSON", "CSV")),
    ("ferias-mercados", ("GEOJSON", "JSON", "CSV")),
    ("estaciones-bicicletas-publicas", ("GEOJSON", "JSON", "CSV")),
    ("espacio-publico-decks", ("CSV",)),
]


def download(url: str, dest: str):
    req = urllib.request.Request(url, headers={"User-Agent": "BaquiaEstacionar/1.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        data = resp.read()
    with open(dest, "wb") as f:
        f.write(data)
    return len(data)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    for fn, url in DIRECT_FILES.items():
        dest = os.path.join(OUT_DIR, fn)
        sz = download(url, dest)
        print(f"OK   {fn:42s} | {sz/1024:7.1f} KB", flush=True)

    for pkg, prefs in CKAN_PACKAGES:
        url = f"https://data.buenosaires.gob.ar/api/3/action/package_show?id={pkg}"
        with urllib.request.urlopen(url, timeout=15) as r:
            res = json.loads(r.read())["result"]
        chosen = None
        for pref in prefs:
            for item in res.get("resources", []):
                if (item.get("format") or "").upper() == pref and item.get("url"):
                    chosen = item
                    break
            if chosen:
                break
        if not chosen:
            print(f"SKIP {pkg}", flush=True)
            continue
        ext = (chosen.get("format") or "dat").lower()
        dest = os.path.join(OUT_DIR, f"{pkg}.{ext}")
        sz = download(chosen["url"], dest)
        print(f"OK   {pkg + '.' + ext:42s} | {sz/1024:7.1f} KB", flush=True)


if __name__ == "__main__":
    main()
