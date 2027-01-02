# Map data

Both maps are built by `tools/build-countries.sh` from Natural Earth's
Admin 0 data (v5.1.2). They hold every country and territory that has an ISO
code in the 1:50m dataset; Somaliland and Northern Cyprus use the codes SO and
CY. A territory with a code of its own, such as Réunion, Guadeloupe or Svalbard,
is a separate feature taken from the map units dataset and is not part of its
parent country. Natural Earth data is in the public domain.

- `countries.json` is the detailed map. Geometry comes from the 1:50m dataset,
  simplified topologically with mapshaper (`keep-shapes`, 15% of vertices) so
  shared borders stay aligned. Where that would leave a town of 50,000 or more in
  the sea or across a border, `tools/restore-coast.mjs` puts the original outline
  back. Towns come from GeoNames (https://www.geonames.org, CC BY 4.0). The globe
  draws this map once zoomed in.
- `countries-world.json` is the world-view map. Geometry is the 1:110m dataset
  as published, rounded to 0.01 degrees. Places too small to appear at 1:110m,
  mostly islands, use their 1:50m geometry. The globe draws it at world zoom.

Source: https://www.naturalearthdata.com/

# Country search names

`country-search.json` maps lowercase names and codes to Radio Browser country
codes. It combines Radio Browser's country directory, retrieved on 2026-09-29,
with the labels in `countries.json` and the aliases `USA`, `United States`, `UK`,
and `Great Britain`. Entries without a name or a two-letter code are excluded.
The UI and fetch script share this bundled snapshot, so lookup works offline
without another network request. Update it when country names or codes change.

Source: https://de1.api.radio-browser.info/json/countries
