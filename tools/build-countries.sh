#!/usr/bin/env bash
# Rebuild the country maps from Natural Earth Admin 0 Countries.
#
# Requires curl, jq and mapshaper (npx is used when mapshaper is not on PATH).
# Country set and names follow the 1:110m data (ADMIN field).
#   assets/countries.json        detailed map: 1:50m geometry, simplified
#                                topologically so shared borders stay aligned
#   assets/countries-world.json  world-view map: 1:110m geometry as published
set -euo pipefail

version=${NATURAL_EARTH_VERSION:-v5.1.2}
detail=${DETAIL_KEEP:-15%}
project_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

base="https://raw.githubusercontent.com/nvkelso/natural-earth-vector/$version/geojson"
curl -fsSL -o "$work/ne_50m.geojson" "$base/ne_50m_admin_0_countries.geojson"
curl -fsSL -o "$work/ne_110m.geojson" "$base/ne_110m_admin_0_countries.geojson"

if command -v mapshaper >/dev/null 2>&1; then mapshaper=(mapshaper); else mapshaper=(npx --yes mapshaper); fi

# Countries shown on the globe: the 1:110m set (disputed areas without an ISO
# code are folded into the country Radio Browser files them under).
jq '[.features[].properties.ADMIN]' "$work/ne_110m.geojson" > "$work/admins.json"

# build INPUT SIMPLIFY PRECISION OUTPUT (an empty SIMPLIFY keeps the geometry as is)
build() {
  local simplify=() output status=0
  if [[ -n $2 ]]; then simplify=(-simplify "$2" keep-shapes); fi
  output=$("${mapshaper[@]}" "$1" \
    -each "code = ISO_A2_EH; if (NAME == 'Somaliland') code = 'SO'; if (NAME == 'N. Cyprus') code = 'CY'; name = ADMIN" \
    -filter "$(jq -c . "$work/admins.json").indexOf(ADMIN) >= 0 && code !== '-99'" \
    -filter-fields name,code \
    ${simplify[@]+"${simplify[@]}"} \
    -o format=geojson precision="$3" "$4" 2>&1) || status=$?
  # Hide mapshaper's [o] progress lines; a no-match from grep is not an error.
  grep -v '^\[o\]' <<<"$output" || [[ $? -eq 1 ]]
  return "$status"
}

build "$work/ne_50m.geojson" "$detail" 0.0001 "$project_dir/assets/countries.json"
build "$work/ne_110m.geojson" "" 0.01 "$project_dir/assets/countries-world.json"
