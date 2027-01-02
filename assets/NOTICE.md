# Map data

Both maps are built by `tools/build-countries.sh` from Natural Earth's
Admin 0 Countries data (v5.1.2). The country set and names follow the 1:110m
dataset; Somaliland and Northern Cyprus use the codes SO and CY.
Natural Earth data is in the public domain.

- `countries.json` is the detailed map. Geometry comes from the 1:50m dataset,
  simplified topologically with mapshaper (`keep-shapes`, 15% of vertices) so
  shared borders stay aligned. The globe draws it once zoomed in.
- `countries-world.json` is the world-view map. Geometry is the 1:110m dataset
  as published, rounded to 0.01 degrees. The globe draws it at world zoom.

Source: https://www.naturalearthdata.com/

# Country search names

`country-search.json` maps lowercase names and codes to Radio Browser country
codes. It combines Radio Browser's country directory, retrieved on 2026-09-29,
with the labels in `countries.json` and the aliases `USA`, `United States`, `UK`,
and `Great Britain`. Entries without a name or a two-letter code are excluded.
The UI and fetch script share this bundled snapshot, so lookup works offline
without another network request. Update it when country names or codes change.

Source: https://de1.api.radio-browser.info/json/countries

# Station placement

`radio-place` downloads GeoNames' `cities5000` and `admin1CodesASCII` files at run
time and builds a local index from them. They are not part of this repository.
GeoNames data is licensed under Creative Commons Attribution 4.0
(https://creativecommons.org/licenses/by/4.0/); the index is a selected and
reorganized copy.

Source: https://download.geonames.org/export/dump/

`place-names.json` is built by `tools/build-place-names.py`. It holds what those
files lack: local, older, and merged names of states and provinces, taken from
Natural Earth's Admin 1 data (public domain) and matched to GeoNames area codes,
and the standard centre points that directories use when only a country or state
is known. It contains no stations.

Sources: https://www.naturalearthdata.com/ and https://www.geonames.org/
