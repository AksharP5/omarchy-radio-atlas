#!/usr/bin/env bash
# Rebuild the country maps from Natural Earth Admin 0 data.
#
# Requires curl, jq, node, unzip and mapshaper (npx is used when mapshaper is not
# on PATH). GeoNames towns decide which parts of the coast keep their detail.
# Both maps hold every country and territory with an ISO code in the 1:50m
# data. A territory with its own code (Reunion, Guadeloupe, Svalbard) is its own
# feature, taken from the map units data and cut out of its parent country.
#   assets/countries.json        detailed map: 1:50m geometry, simplified
#                                topologically so shared borders stay aligned,
#                                with full detail where a town would otherwise
#                                end up in the sea or across a border
#   assets/countries-world.json  world-view map: 1:110m geometry as published,
#                                plus 1:50m geometry for places too small to
#                                appear at 1:110m
# On both, a country enclosed by another (Vatican City, Lesotho) comes after it.
set -euo pipefail

version=${NATURAL_EARTH_VERSION:-v5.1.2}
detail=${DETAIL_KEEP:-15%}
town_population=${TOWN_POPULATION:-50000}
world_extra=${WORLD_EXTRA_KEEP:-10%}
project_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

base="https://raw.githubusercontent.com/nvkelso/natural-earth-vector/$version/geojson"
for scale in 50m 110m; do
  curl -fsSL -o "$work/ne_$scale.geojson" "$base/ne_${scale}_admin_0_countries.geojson"
  curl -fsSL -o "$work/ne_${scale}_units.geojson" "$base/ne_${scale}_admin_0_map_units.geojson"
done

curl -fsSL -o "$work/towns.zip" https://download.geonames.org/export/dump/cities15000.zip
unzip -p "$work/towns.zip" cities15000.txt \
  | awk -F '\t' -v least="$town_population" '$15 >= least { print $6 "\t" $5 }' > "$work/towns.tsv"

if command -v mapshaper >/dev/null 2>&1; then mapshaper=(mapshaper); else mapshaper=(npx --yes mapshaper); fi

# Radio Browser files Somaliland under Somalia and Northern Cyprus under Cyprus.
code_of='if .NAME == "Somaliland" then "SO" elif .NAME == "N. Cyprus" then "CY" else .ISO_A2_EH end'

# Countries that hold a territory with a code of its own are read from the map
# units data, so the territory is a separate feature and not part of its parent.
jq --argjson units "$(jq -c "[.features[].properties | {admin: .ADMIN, code: ($code_of)}]" "$work/ne_50m_units.geojson")" "
  [.features[].properties | {admin: .ADMIN, code: ($code_of)}] as \$countries
  | [\$countries[] | . as \$country
      | select(any(\$units[]; .admin == \$country.admin and .code != \$country.code and .code != \"-99\"))
      | .admin]" "$work/ne_50m.geojson" > "$work/split.json"

# combine COUNTRIES UNITS OUTPUT: one input layer with a code and name on each feature
combine() {
  jq -c --slurpfile split "$work/split.json" --slurpfile units "$2" "
    ([.features[].properties | {key: .ADMIN, value: ($code_of)}] | from_entries) as \$codes
    | .features = (
        [.features[] | select(.properties.ADMIN as \$admin | \$split[0] | index(\$admin) | not)
          | .properties |= {code: ($code_of), name: .ADMIN}]
        + [\$units[0].features[] | select(.properties.ADMIN as \$admin | \$split[0] | index(\$admin))
          | .properties |= (($code_of) as \$code
              | {code: \$code, name: (if \$codes[.ADMIN] == \$code then .ADMIN else (.NAME_LONG // .GEOUNIT) end)})])
    | .features |= map(select(.properties.code != \"-99\" and .geometry != null))" "$1" > "$3"
}

combine "$work/ne_50m.geojson" "$work/ne_50m_units.geojson" "$work/detail.geojson"
combine "$work/ne_110m.geojson" "$work/ne_110m_units.geojson" "$work/world.geojson"

# build INPUT SIMPLIFY PRECISION OUTPUT [islands]
# SIMPLIFY is a share of vertices to keep, a mapshaper expression giving that
# share for each feature, or empty to keep the geometry as is.
# keep-shapes saves one outline per feature, so a country made of several
# islands would lose all but its largest. With "islands", every outline is
# simplified as a feature of its own and the countries are put back together.
build() {
  local simplify=() explode=() fields=name,code output status=0
  if [[ $2 == *"?"* ]]; then
    simplify=(-simplify variable "percentage=$2" keep-shapes)
  elif [[ -n $2 ]]; then
    simplify=(-simplify "$2" keep-shapes)
  fi
  if [[ ${5:-} == islands ]]; then
    explode=(-each 'part = this.id' -explode)
    fields=name,code,part
  fi
  output=$("${mapshaper[@]}" "$1" \
    ${explode[@]+"${explode[@]}"} \
    ${simplify[@]+"${simplify[@]}"} \
    -filter-fields "$fields" \
    -o format=geojson precision="$3" "$4" 2>&1) || status=$?
  # Hide mapshaper's [o] progress lines; a no-match from grep is not an error.
  grep -v '^\[o\]' <<<"$output" || [[ $? -eq 1 ]]
  [[ $status -eq 0 && ${5:-} == islands ]] || return "$status"
  jq -c '.features |= (group_by(.properties.part) | map({
      type: "Feature",
      properties: (.[0].properties | del(.part)),
      geometry: (if length == 1 then .[0].geometry
        else {type: "MultiPolygon", coordinates: [.[].geometry
          | if .type == "Polygon" then .coordinates else .coordinates[] end]}
        end)
    }))' "$4" > "$4.joined"
  mv "$4.joined" "$4"
}

# Places the 1:110m data leaves out are small, mostly islands. The detailed map
# keeps every vertex of them: at 15% they shrink to triangles.
jq -c --slurpfile world "$work/world.geojson" '
  [$world[0].features[].properties.code] as $present
  | .features |= map(.properties.small = (.properties.code as $code | $present | index($code) | not))' \
  "$work/detail.geojson" > "$work/detail-marked.geojson"
build "$work/detail-marked.geojson" "small ? '100%' : '$detail'" 0.0001 "$project_dir/assets/countries.json" islands
node "$project_dir/tools/restore-coast.mjs" "$work/detail-marked.geojson" \
  "$project_dir/assets/countries.json" "$work/towns.tsv" 0.0001

# They join the world-view map with a coarse 1:50m outline, since they cover a
# few pixels at world zoom, and come last so they sit on top of a 1:110m
# neighbour that swallows them.
jq -c '.features |= map(select(.properties.small))' "$work/detail-marked.geojson" > "$work/world-extra.geojson"
build "$work/world-extra.geojson" "$world_extra" 0.01 "$work/world-extra-simple.geojson"
jq -c --slurpfile extra "$work/world-extra-simple.geojson" '.features += $extra[0].features' \
  "$work/world.geojson" > "$work/world-all.geojson"
build "$work/world-all.geojson" "" 0.01 "$project_dir/assets/countries-world.json"

# The globe fills outer rings only, so an enclave must follow the country around it.
node "$project_dir/tools/layer-enclaves.mjs" "$project_dir/assets/countries.json" \
  "$project_dir/assets/countries-world.json"
