import assert from "node:assert/strict"
import fs from "node:fs"
import path from "node:path"
import vm from "node:vm"
import { fileURLToPath } from "node:url"

const testDir = path.dirname(fileURLToPath(import.meta.url))
const source = fs.readFileSync(path.join(testDir, "..", "RadioModel.js"), "utf8")
const model = { Math, Number, Array, String, isFinite }
vm.createContext(model)
vm.runInContext(source, model)

function approximatelyEqual(actual, expected, tolerance = 1e-9) {
  assert.ok(
    Math.abs(actual - expected) <= tolerance,
    `expected ${actual} to be within ${tolerance} of ${expected}`
  )
}

assert.equal(model.clamp(12, 0, 10), 10)
assert.equal(model.wrapLongitude(190), -170)
assert.equal(model.wrapLongitude(-190), 170)

const rejectedKineticVelocity = model.kineticLaunchVelocity(119, 0, 120, 2400)
assert.equal(rejectedKineticVelocity.active, false)
assert.equal(rejectedKineticVelocity.x, 0)
const acceptedKineticVelocity = model.kineticLaunchVelocity(120, 0, 120, 2400)
assert.equal(acceptedKineticVelocity.active, true)
const cappedKineticVelocity = model.kineticLaunchVelocity(3000, 4000, 120, 2400)
assert.equal(cappedKineticVelocity.active, true)
approximatelyEqual(cappedKineticVelocity.x, 1440)
approximatelyEqual(cappedKineticVelocity.y, 1920)
approximatelyEqual(Math.hypot(cappedKineticVelocity.x, cappedKineticVelocity.y), 2400)

const sampledReleaseVelocity = model.kineticReleaseVelocity(60, 20, 300, -40, 20, 100)
approximatelyEqual(sampledReleaseVelocity.x, 300)
approximatelyEqual(sampledReleaseVelocity.y, -40)
const staleReleaseVelocity = model.kineticReleaseVelocity(60, 20, 300, -40, 101, 100)
approximatelyEqual(staleReleaseVelocity.x, 60)
approximatelyEqual(staleReleaseVelocity.y, 20)
const fasterNativeReleaseVelocity = model.kineticReleaseVelocity(400, 0, 300, -40, 20, 100)
approximatelyEqual(fasterNativeReleaseVelocity.x, 400)
approximatelyEqual(fasterNativeReleaseVelocity.y, 0)
const invalidReleaseVelocity = model.kineticReleaseVelocity(60, 20, 300, -40, Number.NaN, 100)
approximatelyEqual(invalidReleaseVelocity.x, 60)
approximatelyEqual(invalidReleaseVelocity.y, 20)
const reversedReleaseVelocity = model.kineticReleaseVelocity(60, 20, -300, -40, 20, 100)
approximatelyEqual(reversedReleaseVelocity.x, 60)
approximatelyEqual(reversedReleaseVelocity.y, 20)
const zeroNativeReleaseVelocity = model.kineticReleaseVelocity(0, 0, -300, -40, 20, 100)
approximatelyEqual(zeroNativeReleaseVelocity.x, -300)
approximatelyEqual(zeroNativeReleaseVelocity.y, -40)

const kineticOptions = {
  deceleration: 1800,
  scale: 1,
  longitudeSensitivity: 0.22,
  latitudeSensitivity: 0.18,
  minimumLatitude: -78,
  maximumLatitude: 78
}

function simulateKineticRotation(framesPerSecond, initialState) {
  var state = initialState
  for (var frame = 0; frame < framesPerSecond * 3 && state.active !== false; frame++)
    state = model.advanceKineticRotation(state, 1 / framesPerSecond, kineticOptions)
  return state
}

const exactKineticStop = model.advanceKineticRotation({
  longitude: 0,
  latitude: 0,
  velocityX: 600,
  velocityY: 0
}, 1, kineticOptions)
assert.equal(exactKineticStop.active, false)
approximatelyEqual(exactKineticStop.longitude, -22)

const kineticAt30 = simulateKineticRotation(30, {
  longitude: 0,
  latitude: 0,
  velocityX: 1200,
  velocityY: 0,
  active: true
})
const kineticAt60 = simulateKineticRotation(60, {
  longitude: 0,
  latitude: 0,
  velocityX: 1200,
  velocityY: 0,
  active: true
})
const kineticAt120 = simulateKineticRotation(120, {
  longitude: 0,
  latitude: 0,
  velocityX: 1200,
  velocityY: 0,
  active: true
})
approximatelyEqual(kineticAt30.longitude, -88)
approximatelyEqual(kineticAt60.longitude, kineticAt30.longitude)
approximatelyEqual(kineticAt120.longitude, kineticAt30.longitude)
assert.equal(kineticAt120.active, false)

const wrappedKineticStop = model.advanceKineticRotation({
  longitude: 179,
  latitude: 0,
  velocityX: -600,
  velocityY: 0
}, 1, kineticOptions)
approximatelyEqual(wrappedKineticStop.longitude, -159)

const poleKineticStep = model.advanceKineticRotation({
  longitude: 0,
  latitude: 77,
  velocityX: 600,
  velocityY: 600
}, 0.05, kineticOptions)
assert.equal(poleKineticStep.latitude, 78)
assert.equal(poleKineticStep.velocityY, 0)
assert.ok(poleKineticStep.velocityX > 0)
assert.equal(poleKineticStep.active, true)

const invalidKineticStep = model.advanceKineticRotation({
  longitude: 0,
  latitude: 0,
  velocityX: Number.NaN,
  velocityY: Number.POSITIVE_INFINITY
}, 0.016, kineticOptions)
assert.equal(invalidKineticStep.active, false)

const centre = model.project(0, 0, 0, 0)
assert.ok(Math.abs(centre.x) < 1e-9)
assert.ok(Math.abs(centre.y) < 1e-9)
assert.ok(centre.z > 0.999)

const restored = model.unproject(0.25, -0.2, 20, -30)
const projected = model.project(restored.latitude, restored.longitude, 20, -30)
assert.ok(Math.abs(projected.x - 0.25) < 1e-9)
assert.ok(Math.abs(projected.y + 0.2) < 1e-9)

const square = [[[-10, -10], [10, -10], [10, 10], [-10, 10], [-10, -10]]]
assert.equal(model.pointInPolygon(0, 0, square), true)
assert.equal(model.pointInPolygon(20, 0, square), false)

const countries = JSON.parse(fs.readFileSync(path.join(testDir, "..", "assets", "countries.json"), "utf8")).features
const india = model.countryCentre(countries, "IN")
assert.ok(india.latitude > 5 && india.latitude < 35)
assert.ok(india.longitude > 65 && india.longitude < 100)
const unitedStates = model.countryCentre(countries, "US")
assert.ok(unitedStates.latitude > 25 && unitedStates.latitude < 55)
assert.ok(unitedStates.longitude > -125 && unitedStates.longitude < -65)
const canada = model.countryCentre(countries, "CA")
assert.ok(canada.latitude > 40 && canada.latitude < 65)
assert.ok(canada.longitude > -140 && canada.longitude < -50)
assert.equal(model.countryCentre(countries, "XX"), null)

// A feature drawn later sits on top, so it wins the hit test over an outline that contains it.
{
  const square = (size, code) => ({
    properties: { code },
    geometry: { type: "Polygon", coordinates: [[[-size, -size], [size, -size], [size, size], [-size, size], [-size, -size]]] },
  })
  const layered = [square(10, "BIG"), square(1, "SMALL")]
  assert.equal(model.countryAt(layered, 0, 0).code, "SMALL")
  assert.equal(model.countryAt(layered, 5, 5).code, "BIG")
  assert.equal(model.countryAt(layered, 20, 20), null)
}

// Small territories can be picked on both bundled maps, including those inside a coarse neighbour.
{
  const worldMap = JSON.parse(fs.readFileSync(path.join(testDir, "..", "assets", "countries-world.json"), "utf8")).features
  const places = { HK: [22.45, 114.18], SG: [1.35, 103.82], MT: [35.9, 14.45], RE: [-21.1, 55.5], MU: [-20.2, 57.5],
    BB: [13.15, -59.55], GP: [16.2, -61.6], MQ: [14.65, -61.0], CV: [15.1, -23.6], CW: [12.18, -68.97], FR: [48.85, 2.35], CN: [35, 105] }
  for (const [code, [latitude, longitude]] of Object.entries(places)) {
    assert.equal(model.countryAt(countries, latitude, longitude)?.code, code, `${code} on the detailed map`)
    assert.equal(model.countryAt(worldMap, latitude, longitude)?.code, code, `${code} on the world map`)
  }
}

// An enclave resolves to itself, not to the country around it.
for (const [code, latitude, longitude] of [["VA", 41.902, 12.434], ["SM", 43.94, 12.46], ["LS", -29.5, 28.2]]) {
  assert.equal(model.countryAt(countries, latitude, longitude)?.code, code, `${code} on the detailed map`)
}

// A lifted polygon is drawn after every country, so a point in it belongs to its
// own country even where a later country covers the same ground.
{
  const square = (code, longitude) => ({ properties: { code }, geometry: { type: "Polygon", coordinates: [[
    [longitude - 3, -3], [longitude + 3, -3], [longitude + 3, 3], [longitude - 3, 3], [longitude - 3, -3]]] } })
  const first = square("AA", 0)
  first.geometry = { type: "MultiPolygon", coordinates: [first.geometry.coordinates, square("AA", 20).geometry.coordinates] }
  const map = [first, square("BB", 20), square("CC", 0)]
  assert.equal(model.countryAt(map, 0, 20).code, "BB")
  first.properties.lifted = [1]
  assert.equal(model.countryAt(map, 0, 20).code, "AA")
  assert.equal(model.countryAt(map, 0, 0).code, "CC", "its other polygons keep their place")
  assert.equal(model.countryAt(map, 0, 40), null)
}

// outline is drawn after it. Armenia and Azerbaijan each hold an exclave of the
// other, so one of the two cannot be: the exclave of the first is listed as
// lifted, and the globe draws it again after every country.
for (const name of ["countries.json", "countries-world.json"]) {
  const features = JSON.parse(fs.readFileSync(path.join(testDir, "..", "assets", name), "utf8")).features
  const outers = features.map(feature =>
    (feature.geometry.type === "Polygon" ? [feature.geometry.coordinates] : feature.geometry.coordinates).map(polygon => {
      const xs = polygon[0].map(point => point[0]), ys = polygon[0].map(point => point[1])
      return { ring: polygon[0], box: [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)] }
    }))
  const within = (inner, outer) => inner[0] >= outer[0] && inner[1] >= outer[1] && inner[2] <= outer[2] && inner[3] <= outer[3]
  const encloses = (a, { ring, box }) => outers[a].some(around => within(box, around.box)
    && ring.every(([longitude, latitude]) => model.pointInPolygon(longitude, latitude, [around.ring])))
  const order = []
  features.forEach((feature, b) => features.forEach((other, a) => outers[b].forEach((polygon, index) => {
    if (a !== b && encloses(a, polygon)) order.push([other.properties.code, feature.properties.code,
      a < b || (feature.properties.lifted || []).includes(index)])
  })))
  for (const [outer, inner, drawnAfter] of order) assert.ok(drawnAfter, `${name}: ${inner} is drawn before ${outer} around it`)
  for (const pair of name === "countries.json" ? ["IT VA", "IT SM", "ZA LS", "KG UZ", "KG TJ", "UZ TJ"] : ["IT VA", "IT SM", "ZA LS"])
    assert.ok(order.some(([outer, inner]) => outer + " " + inner === pair), `${name}: ${pair} is checked`)
}

assert.equal(model.compactTags("jazz, soul, jazz", 2), "jazz · soul")
assert.equal(model.cleanText("\u200f  Radio\u200b  Breza \u0007"), "Radio Breza")
assert.equal(model.stationMeta({ countryCode: "DE", codec: "MP3", bitrate: 128 }), "DE · MP3 · 128 kbps")
assert.equal(model.stationDetails({ countryCode: "DE", codec: "MP3", bitrate: 128, tags: "rock,pop,jazz" }, 2),
  "DE · MP3 · 128 kbps · rock · pop")
assert.equal(model.stationDetails({ countryCode: "CN", codec: " ", bitrate: 0, tags: " , news" }, 2), "CN · news")
assert.equal(model.stationDetails({ tags: "" }, 2), "")

function track(title, station) {
  const parts = model.trackParts(title, station)
  return [parts.artist, parts.title]
}
assert.deepEqual(track("Rockwell - Somebody's Watching Me", "Rock"), ["Rockwell", "Somebody's Watching Me"])
assert.deepEqual(track("Radiohead - Creep", "Radio"), ["Radiohead", "Creep"])
assert.deepEqual(track("Radio Breza - Song", "Radio Breza"), ["", "Song"])
assert.deepEqual(track("Radio Breza: Artist - Song", "Radio Breza"), ["Artist", "Song"])
assert.deepEqual(track("Radio Breza | Song", "Radio Breza"), ["", "Song"])
assert.deepEqual(track("Radio Breza", "Radio Breza"), ["", ""])
assert.deepEqual(track(" - Artist - Song", ""), ["Artist", "Song"])

const landingStations = [
  { uuid: "playing", name: "Playing", latitude: 0, longitude: 0 },
  { uuid: "nearby", name: "Nearby", latitude: 0, longitude: 10 },
  { uuid: "horizon", name: "Horizon", latitude: 0, longitude: 90 },
  { uuid: "hidden", name: "Hidden", latitude: 0, longitude: 180 }
]
const landingSnapshot = JSON.stringify(landingStations)
assert.equal(model.nearestVisibleStation(landingStations, 0, 0, "").uuid, "playing")
assert.equal(model.nearestVisibleStation(landingStations, 0, 0, "playing").uuid, "nearby")
assert.equal(model.nearestVisibleStation([landingStations[0]], 0, 0, "playing").uuid, "playing")
assert.equal(model.nearestVisibleStation([landingStations[3]], 0, 0, ""), null)
assert.equal(JSON.stringify(landingStations), landingSnapshot)

const zoomedLandingStations = [
  { uuid: "offscreen", name: "Off-screen", latitude: 0, longitude: 10 },
  { uuid: "onscreen", name: "On-screen", latitude: 0, longitude: 1 }
]
assert.equal(
  model.nearestVisibleStation(zoomedLandingStations, 0, 0, "", 600, 600, 24).uuid,
  "onscreen"
)
assert.equal(
  model.nearestVisibleStation([zoomedLandingStations[0]], 0, 0, "", 600, 600, 24),
  null
)

const worldStations = [
  { uuid: "world", name: "World", latitude: 1, longitude: 1 },
  { uuid: "shared", name: "Old metadata", latitude: 2, longitude: 2 }
]
const filteredStations = [
  { uuid: "shared", name: "Fresh metadata", latitude: 2, longitude: 2 },
  { uuid: "country", name: "Country", latitude: 3, longitude: 3 }
]
const mergedStations = model.mergeGeoStations(worldStations, filteredStations)
assert.deepEqual(Array.from(mergedStations, station => station.uuid), ["world", "shared", "country"])
assert.equal(mergedStations[1].name, "Fresh metadata")

const mergedCountryStations = model.mergeStations(
  [{ uuid: "cached", name: "Cached" }, { uuid: "shared", name: "Old" }],
  [{ uuid: "shared", name: "Fresh" }, { uuid: "remote", name: "Remote" }],
  3
)
assert.deepEqual(
  Array.from(mergedCountryStations, station => station.uuid),
  ["cached", "shared", "remote"]
)
assert.equal(mergedCountryStations[1].name, "Fresh")

const fullCountryCache = Array.from({ length: 150 }, (_, index) => ({
  uuid: `country-cache-${index}`
}))
const fullCountryRefresh = Array.from({ length: 25 }, (_, index) => ({
  uuid: `country-refresh-${index}`
}))
assert.equal(model.mergeStations(fullCountryCache, fullCountryRefresh, 500).length, 175)

const fullAtlas = Array.from({ length: 5000 }, (_, index) => ({
  uuid: `atlas-${index}`,
  name: `Background ${index}`
}))
const discoveredStations = [
  { uuid: "country-new", name: "Newly discovered" },
  { uuid: "atlas-4999", name: "Fresh country metadata" }
]
const prioritizedAtlas = model.prioritizeStations(discoveredStations, fullAtlas, 5000)
assert.equal(prioritizedAtlas.length, 5000)
assert.deepEqual(
  Array.from(prioritizedAtlas.slice(0, 2), station => station.uuid),
  ["country-new", "atlas-4999"]
)
assert.equal(prioritizedAtlas[1].name, "Fresh country metadata")
assert.equal(prioritizedAtlas.some(station => station.uuid === "atlas-4998"), false)
const reprioritizedAtlas = model.prioritizeStations(
  [{ uuid: "second-country", name: "Second country" }], prioritizedAtlas, 5000
)
assert.deepEqual(
  Array.from(reprioritizedAtlas.slice(0, 3), station => station.uuid),
  ["second-country", "country-new", "atlas-4999"]
)

const fullWorld = Array.from({ length: 500 }, (_, index) => ({
  uuid: `world-${index}`,
  latitude: 0,
  longitude: index / 10
}))
const fullFilter = Array.from({ length: 300 }, (_, index) => ({
  uuid: `filter-${index}`,
  latitude: 1,
  longitude: index / 10
}))
const cappedStations = model.mergeGeoStations(fullWorld, fullFilter)
assert.equal(cappedStations.length, 800)
assert.equal(cappedStations.filter(station => station.uuid.startsWith("world-")).length, 500)

const largeWorld = Array.from({ length: 5000 }, (_, index) => ({
  uuid: `large-world-${index}`,
  latitude: 0,
  longitude: 0
}))
const largeFilter = Array.from({ length: 1000 }, (_, index) => ({
  uuid: `large-filter-${index}`,
  latitude: 1,
  longitude: 1
}))
assert.equal(model.mergeGeoStations(largeWorld, largeFilter).length, 5500)

const estimatedCountries = [{
  properties: { code: "ZZ", name: "Testland" },
  geometry: {
    type: "Polygon",
    coordinates: [[[10, 20], [20, 20], [20, 30], [10, 30], [10, 20]]]
  }
}]
const missingLocations = [
  { uuid: "estimate-one", name: "One", countryCode: "ZZ", latitude: null, longitude: null },
  { uuid: "estimate-two", name: "Two", countryCode: "ZZ", latitude: null, longitude: null }
]
const estimatedStations = model.mergeGeoStations([], missingLocations, estimatedCountries)
assert.equal(estimatedStations.length, 2)
assert.equal(estimatedStations.every(station => station.estimatedLocation === true), true)
assert.equal(estimatedStations.every(station => station.latitude >= 20 && station.latitude <= 30), true)
assert.equal(estimatedStations.every(station => station.longitude >= 10 && station.longitude <= 20), true)
assert.notDeepEqual(
  [estimatedStations[0].latitude, estimatedStations[0].longitude],
  [estimatedStations[1].latitude, estimatedStations[1].longitude]
)

// Coordinates far out at sea, nowhere near the listed country, are not believed.
const otherLand = {
  properties: { code: "YY", name: "Otherland" },
  geometry: {
    type: "Polygon",
    coordinates: [[[100, -10], [110, -10], [110, 0], [100, 0], [100, -10]]]
  }
}
const strandedCountries = [estimatedCountries[0], otherLand]
const placed = model.mergeGeoStations([], [
  { uuid: "at-sea", countryCode: "ZZ", latitude: 18.8, longitude: -38.9 },
  { uuid: "offshore", countryCode: "ZZ", latitude: 19, longitude: 9 },
  { uuid: "abroad", countryCode: "ZZ", latitude: -5, longitude: 105 },
  { uuid: "home", countryCode: "ZZ", latitude: 25, longitude: 15 },
  { uuid: "unmapped", countryCode: "QQ", latitude: 18.8, longitude: -38.9 },
  { uuid: "uncoded", latitude: 18.8, longitude: -38.9 }
], strandedCountries)
const placedAt = Object.fromEntries(
  Array.from(placed, station => [station.uuid, station])
)
assert.equal(placed.length, 6)
assert.equal(placedAt["at-sea"].estimatedLocation, true)
assert.equal(placedAt["at-sea"].latitude >= 20 && placedAt["at-sea"].latitude <= 30, true)
assert.equal(placedAt["at-sea"].longitude >= 10 && placedAt["at-sea"].longitude <= 20, true)
for (const uuid of ["offshore", "abroad", "home", "unmapped", "uncoded"]) {
  assert.equal(placedAt[uuid].estimatedLocation, undefined, uuid)
}
assert.deepEqual([placedAt.offshore.latitude, placedAt.offshore.longitude], [19, 9])
assert.deepEqual([placedAt.abroad.latitude, placedAt.abroad.longitude], [-5, 105])

// The listing that prompted this: marked Germany, placed in the mid-Atlantic.
const strandedGerman = model.mergeGeoStations([], [
  { uuid: "black-forest", countryCode: "DE", latitude: 18.812717856407776, longitude: -38.92186400853982 },
  { uuid: "azores", countryCode: "PT", latitude: 37.78, longitude: -25.5 },
  { uuid: "madeira", countryCode: "PT", latitude: 32.65, longitude: -16.91 }
], countries)
assert.equal(strandedGerman[0].estimatedLocation, true)
assert.equal(model.countryAt(countries, strandedGerman[0].latitude, strandedGerman[0].longitude).code, "DE")
assert.equal(strandedGerman[1].estimatedLocation, undefined)
assert.equal(strandedGerman[2].estimatedLocation, undefined)

// A station on a remote island of its country stays where it is listed: the
// map has a shape for each of these, so the dot is on land the map knows. A dot
// that radio-place found among the towns of its country is left where it is
// whatever the map says.
{
  const islands = [
    { uuid: "easter-island", countryCode: "CL", latitude: -27.1497, longitude: -109.4249 },
    { uuid: "guam", countryCode: "US", latitude: 13.4757, longitude: 144.7489 },
    { uuid: "saipan", countryCode: "US", latitude: 15.185, longitude: 145.7467 },
    { uuid: "pago-pago", countryCode: "US", latitude: -14.2781, longitude: -170.7025 },
    { uuid: "diego-garcia", countryCode: "GB", latitude: -7.3133, longitude: 72.4111 },
    { uuid: "bermuda", countryCode: "GB", latitude: 32.2949, longitude: -64.7814 }
  ]
  const checked = model.mergeGeoStations([], islands.map(row => Object.assign({ locationChecked: true }, row)), countries)
  for (let i = 0; i < islands.length; i++) {
    assert.equal(checked[i].estimatedLocation, undefined, islands[i].uuid)
    assert.deepEqual([checked[i].latitude, checked[i].longitude], [islands[i].latitude, islands[i].longitude])
  }
  const unmarked = model.mergeGeoStations([], islands, countries)
  for (let i = 0; i < islands.length; i++) {
    assert.equal(unmarked[i].estimatedLocation, undefined, islands[i].uuid + ", unmarked")
    assert.deepEqual([unmarked[i].latitude, unmarked[i].longitude], [islands[i].latitude, islands[i].longitude])
    assert.equal(model.strandedLocation(countries, islands[i].countryCode, islands[i].latitude, islands[i].longitude),
      false, islands[i].uuid + " is on the map")
  }
  // Without those shapes the same dots count as stranded, and only the mark
  // keeps them. Where the island is part of its country's own shape, taking it
  // away takes the country too, and there is nowhere to move the dot to.
  const mainland = countries.filter(feature => islands.every(row =>
    model.countryAt([feature], row.latitude, row.longitude) === null))
  // Pago Pago is left out as well: independent Samoa is a short way off, and a
  // dot that near to any land is not moved.
  const apart = islands.filter(row => model.countryCentre(mainland, row.countryCode) !== null
    && row.uuid !== "pago-pago")
  assert.ok(apart.length >= 3, "islands with a shape of their own")
  const bare = model.mergeGeoStations([], apart, mainland)
  const kept = model.mergeGeoStations([], apart.map(row => Object.assign({ locationChecked: true }, row)), mainland)
  for (let i = 0; i < apart.length; i++) {
    assert.equal(bare[i].estimatedLocation, true, apart[i].uuid + ", on a map without it")
    assert.equal(kept[i].estimatedLocation, undefined, apart[i].uuid + ", marked, on a map without it")
  }
  const unproven = model.mergeGeoStations([], [
    { uuid: "black-forest", countryCode: "DE", latitude: 18.812717856407776, longitude: -38.92186400853982,
      locationChecked: "yes" }
  ], countries)
  assert.equal(unproven[0].estimatedLocation, true, "only true counts as checked")
}

// Playing a station turns the globe to its dot: a moved dot's new position, a
// kept dot's listed one. A station with no listed point has none here.
{
  const moved = { uuid: "black-forest", countryCode: "DE", latitude: 18.812717856407776, longitude: -38.92186400853982 }
  const dot = model.mergeGeoStations([], [moved], countries)[0]
  const spot = model.mapLocation(moved, countries)
  assert.deepEqual([spot.latitude, spot.longitude, spot.estimated], [dot.latitude, dot.longitude, true])
  const kept = model.mapLocation({ uuid: "azores", countryCode: "PT", latitude: 37.78, longitude: -25.5 }, countries)
  assert.deepEqual([kept.latitude, kept.longitude, kept.estimated], [37.78, -25.5, false])
  const checked = model.mapLocation(Object.assign({ locationChecked: true }, moved), countries)
  assert.deepEqual([checked.latitude, checked.longitude, checked.estimated], [moved.latitude, moved.longitude, false])
  assert.equal(model.mapLocation({ uuid: "nowhere", countryCode: "QQ", latitude: null, longitude: null }, countries), null)
}

// The globe turns to where the dot is drawn, as plain numbers: also for a
// station listed without a point, whose dot is placed inside its country.
{
  const unlisted = { uuid: "no-point", countryCode: "DE", latitude: null, longitude: null }
  const dot = model.mergeGeoStations([], [unlisted], countries)[0]
  assert.equal(dot.estimatedLocation, true)
  const focus = model.focusLocation(unlisted, countries)
  assert.deepEqual([focus.latitude, focus.longitude], [dot.latitude, dot.longitude])
  const listed = model.focusLocation({ uuid: "azores", countryCode: "PT", latitude: "37.78", longitude: "-25.5" }, countries)
  assert.deepEqual([listed.latitude, listed.longitude], [37.78, -25.5])
  assert.equal(model.focusLocation({ uuid: "nowhere", countryCode: "QQ", latitude: null, longitude: null }, countries), null)
  assert.equal(model.focusLocation({ uuid: "garbled", countryCode: "QQ", latitude: "north", longitude: 3 }, countries), null)
}

// Remembered answers are dropped once there are too many of them, so a panel
// left open through many searches does not keep every point it ever judged.
{
  const island = [{
    properties: { code: "WW", name: "Small Island" },
    geometry: { type: "Polygon", coordinates: [[[0, 0], [1, 0], [1, 1], [0, 0]]] }
  }]
  for (let i = 0; i < 25000; i++) model.strandedLocation(island, "WW", -60 + i / 1000, 150)
  assert.ok(Object.keys(model.strandedResults).length <= 20000)
  assert.equal(model.strandedLocation(island, "WW", -60, 150), true)
  assert.equal(model.strandedLocation(island, "WW", 0.5, 0.4), false)
}

// The coast is its edges, not only its corners: a point 234 km from the middle
// of a long edge, but more than 300 km from every corner, is near the coast.
{
  const longEdge = {
    properties: { code: "WW", name: "Long Edge Island" },
    geometry: { type: "Polygon", coordinates: [[[-60, -40], [-50, -40], [-55, -41], [-60, -40]]] }
  }
  const nearEdge = model.mergeGeoStations([], [
    { uuid: "near-edge", countryCode: "ZZ", latitude: -38, longitude: -55 },
    { uuid: "far-from-edge", countryCode: "ZZ", latitude: -36, longitude: -55 }
  ], [estimatedCountries[0], longEdge])
  assert.equal(nearEdge[0].estimatedLocation, undefined, "within 300 km of an edge")
  assert.deepEqual([nearEdge[0].latitude, nearEdge[0].longitude], [-38, -55])
  assert.equal(nearEdge[1].estimatedLocation, true, "more than 300 km from every edge")
}

// Russia's bounding box spans every longitude, so it says nothing about how
// near a point is. Countries across the antimeridian keep nearby points.
{
  const across = model.mergeGeoStations([], [
    { uuid: "somali-coast", countryCode: "DE", latitude: 2.1, longitude: 49.4 },
    { uuid: "north-pacific", countryCode: "RU", latitude: 45, longitude: -150 },
    { uuid: "equatorial-pacific", countryCode: "US", latitude: 0, longitude: -140 },
    { uuid: "vanua-levu", countryCode: "FJ", latitude: -16.6, longitude: -179.95 },
    { uuid: "lau", countryCode: "FJ", latitude: -18, longitude: -175 },
    { uuid: "bering-sea", countryCode: "RU", latitude: 60, longitude: 179 },
    { uuid: "aleutians", countryCode: "US", latitude: 52, longitude: 178.5 },
    { uuid: "midway", countryCode: "US", latitude: 20, longitude: -175 }
  ], countries)
  const acrossAt = Object.fromEntries(Array.from(across, station => [station.uuid, station]))
  for (const uuid of ["north-pacific", "equatorial-pacific"]) {
    assert.equal(acrossAt[uuid].estimatedLocation, true, uuid)
    assert.equal(model.countryAt(countries, acrossAt[uuid].latitude, acrossAt[uuid].longitude)?.code,
      acrossAt[uuid].countryCode, uuid)
  }
  for (const uuid of ["somali-coast", "vanua-levu", "lau", "bering-sea", "aleutians", "midway"])
    assert.equal(acrossAt[uuid].estimatedLocation, undefined, uuid)
}
assert.deepEqual(
  Array.from(model.mergeGeoStations([], missingLocations, estimatedCountries), station => [station.latitude, station.longitude]),
  Array.from(estimatedStations, station => [station.latitude, station.longitude])
)

const movedCountries = [{
  ...estimatedCountries[0],
  geometry: { type: "Polygon", coordinates: [[[40, 50], [50, 50], [50, 60], [40, 60], [40, 50]]] }
}]
const movedEstimates = model.mergeGeoStations([], missingLocations, movedCountries)
assert.equal(movedEstimates.every(station => station.latitude >= 50 && station.latitude <= 60
  && station.longitude >= 40 && station.longitude <= 50), true,
  "Replacing map data must invalidate cached country shapes and station locations")

const southAfricanEstimate = model.mergeGeoStations([], [{
  uuid: "00000006-1111-1111-1111-aaaaaaaaaaaa",
  countryCode: "ZA", latitude: null, longitude: null
}], countries)[0]
assert.equal(model.countryAt(countries, southAfricanEstimate.latitude,
  southAfricanEstimate.longitude).code, "ZA", "South African estimates must exclude Lesotho")

const searchableStations = [
  {
    uuid: "jazz",
    name: "Blue Note 93",
    country: "United States",
    countryCode: "US",
    state: "New York",
    language: "English",
    tags: "jazz,soul",
    codec: "AAC"
  },
  {
    uuid: "ambient",
    name: "Night Signals",
    country: "Germany",
    countryCode: "DE",
    state: "Berlin",
    language: "German",
    tags: "ambient,electronic",
    codec: "MP3"
  }
]
assert.deepEqual(Array.from(model.searchStations(searchableStations, "93"), station => station.uuid), ["jazz"])
assert.deepEqual(Array.from(model.searchStations(searchableStations, "germany"), station => station.uuid), ["ambient"])
assert.deepEqual(Array.from(model.searchStations(searchableStations, "SOUL"), station => station.uuid), ["jazz"])
assert.deepEqual(Array.from(model.searchStations(searchableStations, "")), [])
assert.deepEqual(Array.from(model.stationsForCountry(searchableStations, "de"), station => station.uuid), ["ambient"])
assert.equal(model.searchStations(searchableStations, "a", 1).length, 1)

const playlistRows = Array.from({ length: 8 }, (_, index) => ({ uuid: `queue-${index}` }))
assert.deepEqual(
  Array.from(model.stationWindow(playlistRows, "queue-4", 5), station => station.uuid),
  ["queue-2", "queue-3", "queue-4", "queue-5", "queue-6"]
)
assert.deepEqual(
  Array.from(model.stationWindow(playlistRows, "queue-0", 5), station => station.uuid),
  ["queue-6", "queue-7", "queue-0", "queue-1", "queue-2"]
)
assert.deepEqual(Array.from(model.stationWindow(playlistRows, "missing", 5)), [])

for (const text of ["ascii", "é漢", "😀", "\ud800", "\udc00", JSON.stringify({ label: "漢😀" })])
  assert.equal(model.utf8Length(text), Buffer.byteLength(text))
const largeRows = Array.from({ length: 500 }, (_, index) => ({
  uuid: `large-${index}`, homepage: "漢".repeat(2000), favicon: "漢".repeat(2000)
}))
assert.ok(Buffer.byteLength(JSON.stringify(largeRows)) > model.maximumSelectionBytes)
for (const uuid of ["large-0", "large-499"]) {
  const window = model.stationWindow(largeRows, uuid, 500)
  assert.ok(window.some(row => row.uuid === uuid), "A smaller window must retain the chosen station")
  assert.ok(Buffer.byteLength(JSON.stringify(window) + "\n") <= model.maximumSelectionBytes)
}
assert.deepEqual(Array.from(model.stationWindow([
  { uuid: "too-large", name: "x".repeat(model.maximumSelectionBytes) }
], "too-large", 500)), [])

// Country detail follows the zoom, with a gap so a resting zoom does not flip maps.
assert.equal(model.nextCountryDetail(false, 1.79, 1.8, 1.5), false)
assert.equal(model.nextCountryDetail(false, 1.8, 1.8, 1.5), true)
assert.equal(model.nextCountryDetail(true, 1.6, 1.8, 1.5), true)
assert.equal(model.nextCountryDetail(true, 1.5, 1.8, 1.5), true)
assert.equal(model.nextCountryDetail(true, 1.49, 1.8, 1.5), false)
{
  let detailed = false
  const switches = []
  for (const scale of [1, 1.6, 1.79, 1.81, 1.7, 1.55, 1.52, 1.6, 1.49, 1.7, 1.79]) {
    const next = model.nextCountryDetail(detailed, scale, 1.8, 1.5)
    if (next !== detailed) switches.push(scale)
    detailed = next
  }
  assert.deepEqual(switches, [1.81, 1.49], "A zoom that rests between the limits must not flip the map")
}

// Ring culling: a ring is skipped only when it cannot change the picture.
function unitRing(points) {
  return points.flatMap(([longitude, latitude]) => {
    const lat = latitude * Math.PI / 180
    const lon = longitude * Math.PI / 180
    return [Math.cos(lat) * Math.cos(lon), Math.cos(lat) * Math.sin(lon), Math.sin(lat)]
  })
}
function view(latitude, longitude, scale, width = 800, height = 600) {
  const lat = latitude * Math.PI / 180
  const lon = longitude * Math.PI / 180
  return {
    sinLatitude: Math.sin(lat), cosLatitude: Math.cos(lat),
    sinLongitude: Math.sin(lon), cosLongitude: Math.cos(lon),
    centreX: width / 2, centreY: height / 2,
    radius: Math.min(width, height) * 0.44 * scale, width, height
  }
}
function isCulled(bounds, v) {
  return model.ringIsCulled(bounds, v.sinLatitude, v.cosLatitude, v.sinLongitude, v.cosLongitude,
    v.centreX, v.centreY, v.radius, v.width, v.height)
}
function project(world, v) {
  const points = []
  for (let i = 0; i < world.length; i += 3) {
    const horizontal = world[i] * v.cosLongitude + world[i + 1] * v.sinLongitude
    points.push({
      x: v.centreX + (world[i + 1] * v.cosLongitude - world[i] * v.sinLongitude) * v.radius,
      y: v.centreY - (v.cosLatitude * world[i + 2] - v.sinLatitude * horizontal) * v.radius,
      depth: v.sinLatitude * world[i + 2] + v.cosLatitude * horizontal
    })
  }
  return points
}

{
  const square = unitRing([[-3, -3], [3, -3], [3, 3], [-3, 3], [-3, -3]])
  const bounds = model.ringBounds(square)
  assert.ok(bounds.edge > 0 && bounds.edge < 0.1, "A small ring has a small cap")
  assert.equal(isCulled(bounds, view(0, 0, 1)), false, "A ring in the middle of the view is drawn")
  assert.equal(isCulled(bounds, view(0, 180, 1)), true, "A ring on the far side is skipped")
  assert.equal(isCulled(bounds, view(0, 90, 1)), false, "A ring on the limb is drawn as before")
  assert.equal(isCulled(bounds, view(0, 93, 1)), false, "A ring just past the limb is drawn as before")
  assert.equal(isCulled(bounds, view(0, 0, 12, 800, 600)), false)
  assert.equal(isCulled(bounds, view(0, 40, 12)), true, "A near-side ring far off the canvas is skipped")
  assert.equal(isCulled(bounds, view(30, 0, 1.5)), false, "A near-side ring that is still on the canvas is drawn")

  const ring = unitRing([[-170, 60], [170, 60], [170, 80], [-170, 80]])
  const acrossAntimeridian = model.ringBounds(ring)
  assert.ok(acrossAntimeridian.edge < 0.5, "A ring across the antimeridian keeps a small cap")
  assert.equal(isCulled(acrossAntimeridian, view(70, 180, 1)), false, "A ring across the antimeridian is drawn when facing the view")
  assert.equal(isCulled(acrossAntimeridian, view(-30, 0, 1)), true, "A ring across the antimeridian is skipped when facing away")

  const wide = model.ringBounds(unitRing([[0, 0], [120, 0], [240, 0]]))
  assert.equal(isCulled(wide, view(0, 0, 1)), false, "A ring wider than a hemisphere is never skipped")
  assert.equal(isCulled(wide, view(0, 180, 1)), false)
  const empty = model.ringBounds([])
  assert.equal(isCulled(empty, view(0, 0, 1)), false, "A ring without points is never skipped")
}

// On the real maps, every skipped ring is off screen, and no ring that crosses the limb is skipped.
// A country's smaller islands survive simplification on the detailed map.
for (const [code, latitude, longitude] of [
  ["PT", 32.75, -16.95], ["PT", 37.78, -25.5], ["ES", 38.98, 1.43],
  ["GB", 60.3, -1.3], ["DK", 55.12, 14.9]
]) {
  assert.equal(model.countryAt(countries, latitude, longitude)?.code, code, `${code} island at ${latitude},${longitude}`)
}

// Simplifying must not push coastal cities into the sea.
for (const [code, latitude, longitude, city] of [
  ["US", 40.65, -73.95, "Brooklyn"], ["US", 40.68, -73.84, "Queens"], ["SN", 14.71, -17.45, "Dakar"],
  ["TR", 41.02, 28.96, "Istanbul"], ["BR", -12.95, -38.45, "Salvador"], ["GN", 9.56, -13.65, "Conakry"]
]) {
  assert.equal(model.countryAt(countries, latitude, longitude)?.code, code, `${city} is on land`)
}

for (const name of ["countries.json", "countries-world.json"]) {
  const features = JSON.parse(fs.readFileSync(path.join(testDir, "..", "assets", name), "utf8")).features
  const rings = []
  for (const feature of features) {
    const polygons = feature.geometry.type === "Polygon" ? [feature.geometry.coordinates] : feature.geometry.coordinates
    for (const polygon of polygons) rings.push(unitRing(polygon[0]))
  }
  const bounds = rings.map(ring => model.ringBounds(ring))
  let skipped = 0
  let drawn = 0
  let wholeWorld = 0
  let deepDrawn = 0
  for (const latitude of [-75, -40, 0, 18, 40, 62, 78]) {
    for (let longitude = -180; longitude < 180; longitude += 20) {
      for (const scale of [0.72, 1, 1.8, 3, 12, 24]) {
        const v = view(latitude, longitude, scale)
        rings.forEach((ring, index) => {
          const points = project(ring, v)
          const culled = isCulled(bounds[index], v)
          const hidden = points.every(point => point.depth < 0)
          const near = points.every(point => point.depth >= 0)
          if (!hidden && !near) {
            assert.equal(culled, false, `${name}: ring ${index} crosses the limb at ${latitude},${longitude} x${scale}`)
          }
          if (culled) {
            skipped += 1
            if (!hidden) {
              assert.ok(near, `${name}: ring ${index} skipped while partly visible`)
              const minX = Math.min(...points.map(point => point.x)) - 2
              const maxX = Math.max(...points.map(point => point.x)) + 2
              const minY = Math.min(...points.map(point => point.y)) - 2
              const maxY = Math.max(...points.map(point => point.y)) + 2
              assert.ok(maxX < 0 || minX > v.width || maxY < 0 || minY > v.height,
                `${name}: ring ${index} skipped while on the canvas at ${latitude},${longitude} x${scale}`)
            }
          } else {
            drawn += 1
            if (scale === 12) deepDrawn += 1
          }
          if (scale === 12) wholeWorld += 1
        })
      }
    }
  }
  assert.ok(skipped > drawn * 0.5, `${name}: culling should skip most rings across these views`)
  assert.ok(deepDrawn < wholeWorld * 0.2, `${name}: a deep zoom should draw few rings`)
}

console.log("RadioModel tests passed")
