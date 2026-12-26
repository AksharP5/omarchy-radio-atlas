#!/usr/bin/env python3
"""Rebuild assets/place-names.json, the part of radio-place's town index that GeoNames lacks.

Usage: tools/build-place-names.py NATURAL_EARTH_ADMIN1_GEOJSON CITIES500_TXT ADMIN1_CODES_TXT

  regions  {country: {name: GeoNames areas}}: local, older and merged names of
           states and provinces from Natural Earth. An area is an admin-1 code, or
           "admin-1.admin-2" where Natural Earth's regions are finer. A name is
           kept only when GeoNames' own list does not already give that answer.
  territories  [[country, name, GeoNames country code]]
  centres  [[latitude, longitude, region]]: points that directories use for "somewhere
           in this country" (0) or region (1). Kept as they are in the existing file.
"""

import collections
import importlib.machinery
import importlib.util
import json
import math
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
PROJECT = Path(__file__).resolve().parents[1]
TARGET = PROJECT / "assets/place-names.json"
loader = importlib.machinery.SourceFileLoader("radio_place", str(PROJECT / "radio-place"))
radio_place = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(radio_place)
region_key = radio_place.region_key

# Names neither source has: other languages, and regions merged since.
SAME = (
    ("ES", "Catalunya", "Cataluña"), ("ES", "Canarias", "Canary Is."), ("ES", "Euskal Herria", "País Vasco"),
    ("BA", "Federacija Bosne i Hercegovine", "Federacija Bosna i Hercegovina"),
    ("BA", "Republika Srpska", "Repuplika Srpska"), ("BE", "Vlaams Gewest", "Flemish"), ("BE", "wallonne", "Walloon"),
    ("NZ", "Greater Wellington", "Wellington"), ("FR", "Métropole de Lyon", "Rhône"),
    ("FR", "Alsace", "Bas-Rhin|Haut-Rhin"), ("NO", "Innlandet", "Hedmark|Oppland"),
    ("NO", "Vestland", "Hordaland|Sogn og Fjordane"), ("NO", "Romssa ja Finnmárkku", "Troms|Finnmark"),
    ("MX", "Veracruz de Ignacio de la Llave", "Veracruz"), ("MX", "Coahuila de Zaragoza", "Coahuila"),
    ("MX", "Michoacán de Ocampo", "Michoacán"), ("DK", "Sjælland", "Zealand"), ("NL", "Fryslân", "Friesland"), ("RS", "Južnobački okrug", "Vojvodina"),
    ("CN", "Xinjiang Uygur Zizhiqu", "Xinjiang"), ("GB", "London, City of", "Greater London"), ("GB", "Camden", "Greater London"),
    ("HU", "Csongrád-Csanád", "Csongrád"), ("RU", "Kamchatskiy kray", "Kamchatka"), ("RU", "Permskij kraj", "Perm"),
    ("CI", "Abidjan", "Lagunes"), ("GR", "Ionía Nísia", "Ionioi Nisoi"),
)
# Listed as a state of one country, but a country of its own in GeoNames.
TERRITORIES = (
    ("FR", "La Réunion", "RE"), ("FR", "Guadeloupe", "GP"), ("FR", "Martinique", "MQ"), ("FR", "Guyane", "GF"),
    ("FR", "Mayotte", "YT"), ("NL", "Bonaire", "BQ"), ("NL", "Sint Maarten", "SX"), ("NL", "Curaçao", "CW"),
    ("NL", "Aruba", "AW"), ("US", "Puerto Rico", "PR"), ("US", "Guam", "GU"), ("CN", "Hong Kong SAR", "HK"),
    ("CN", "Hong Kong", "HK"), ("CN", "Macao SAR", "MO"), ("CN", "Macau", "MO"),
)


def inside(x, y, ring):
    crossed, previous = False, ring[-1]
    for point in ring:
        if (point[1] > y) != (previous[1] > y) and x < (previous[0] - point[0]) * (y - point[1]) / (
                previous[1] - point[1]) + point[0]:
            crossed = not crossed
        previous = point
    return crossed


def main(shapes, towns, codes):
    features = [f for f in json.loads(Path(shapes).read_text(encoding="utf-8"))["features"] if f.get("geometry")]
    polygons = collections.defaultdict(list)
    for number, feature in enumerate(features):
        geometry = feature["geometry"]
        for rings in [geometry["coordinates"]] if geometry["type"] == "Polygon" else geometry["coordinates"]:
            xs, ys = zip(*(point[:2] for point in rings[0]))
            polygons[feature["properties"]["iso_a2"]].append((number, min(xs), max(xs), min(ys), max(ys), rings))

    def feature_at(country, y, x):
        near = (0.5, None)
        for number, x0, x1, y0, y1, rings in polygons.get(country, ()):
            if x0 <= x <= x1 and y0 <= y <= y1 and inside(x, y, rings[0]) and not any(
                    inside(x, y, hole) for hole in rings[1:]):
                return number
            if math.hypot(max(x0 - x, 0, x - x1), max(y0 - y, 0, y - y1)) < near[0]:
                near = min(near, (min(math.hypot(p[0] - x, p[1] - y) for p in rings[0]), number), key=lambda n: n[0])
        return near[1]

    # Towns per region, counted by admin-1 and by admin-1.admin-2.
    members, totals = collections.defaultdict(collections.Counter), collections.Counter()
    for line in Path(towns).read_text(encoding="utf-8").splitlines():
        field = line.split("\t")
        keys = [(field[8], f"{field[10]}.{field[11]}")] if field[11] else []
        keys += [(field[8], field[10])] if field[10] else []
        totals.update(keys)
        number = feature_at(field[8], float(field[4]), float(field[5]))
        if number is not None:
            members[number].update(keys)

    def areas_of(numbers):
        """The areas that lie mostly inside these regions, whole admin-1 areas first."""
        count = sum((members[number] for number in numbers), collections.Counter())
        most = {code for (country, code), towns in count.items() if towns > totals[country, code] / 2}
        return {code for code in most if "." not in code or code.split(".")[0] not in most}

    known = collections.defaultdict(set)
    for line in Path(codes).read_text(encoding="utf-8").splitlines():
        code, name, plain = line.split("\t")[:3]
        country, _, area = code.partition(".")
        for key in {region_key(name), region_key(plain)} | ({area.lower()} if area.isalpha() else set()):
            known[country, key].add(area)

    names = collections.defaultdict(dict)  # (country, key) -> {feature: rank}
    for number, feature in enumerate(features):
        properties = feature["properties"]
        country = properties["iso_a2"]
        for field, value in properties.items():
            if field in ("name", "name_local"):
                rank = 0
            elif field in ("name_alt", "gn_name", "woe_name"):
                rank = 1
            elif field == "postal" and country in ("CA", "AU", "BR"):
                rank = 1
            elif field in ("region", "geonunit"):
                rank = 2
            else:
                continue
            for part in value.split("|") if isinstance(value, str) else ():
                key = region_key(part)
                if len(key) > 1:
                    owners = names[country, key]
                    owners[number] = min(rank, owners.get(number, rank))

    regions = collections.defaultdict(dict)
    for (country, key), owners in names.items():
        areas = areas_of([number for number, rank in owners.items() if rank == min(owners.values())])
        if areas and not (known.get((country, key)) and (areas == known[country, key] or min(owners.values()) == 2)):
            regions[country][key] = " ".join(sorted(areas))
    for country, name, same in SAME:
        areas = set()
        for part in same.split("|"):
            key = region_key(part)
            areas |= set(regions[country].get(key, "").split()) or known.get((country, key), set())
        if areas:
            regions[country][region_key(name)] = " ".join(sorted(areas))
        else:
            print(f"no areas for {country} {name}", file=sys.stderr)
    centres = json.loads(TARGET.read_text())["centres"] if TARGET.exists() else []
    lines = ",\n".join(f"{json.dumps(country)}:" + json.dumps(regions[country], ensure_ascii=False, sort_keys=True,
                                                              separators=(",", ":")) for country in sorted(regions))
    territories = [[country, region_key(name), code] for country, name, code in TERRITORIES]
    TARGET.write_text(f'{{"centres":{json.dumps(centres, separators=(",", ":"))},\n'
                      f'"territories":{json.dumps(territories, separators=(",", ":"))},\n"regions":{{\n{lines}\n}}}}\n',
                      encoding="utf-8")
    print(f"{sum(map(len, regions.values()))} names, {TARGET.stat().st_size} bytes")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
