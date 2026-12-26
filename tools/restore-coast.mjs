// Put back the parts of a simplified map that moved a town into the sea or
// across a border.
//
// Usage: node restore-coast.mjs ORIGINAL SIMPLIFIED TOWNS PRECISION
// ORIGINAL and SIMPLIFIED are GeoJSON; TOWNS has a longitude, tab and latitude on
// each line. SIMPLIFIED is changed in place.
//
// Simplifying only drops points, so every simplified edge stands for a stretch of
// the original outline. A stretch is restored when a town lies between the two, or
// when a harbour town just off the original shore ended up clearly further off.
// Restored stretches can cross a simplified edge close by; that edge is then
// restored as well, since the original outlines do not cross.
import fs from "node:fs"

const [originalPath, simplifiedPath, townsPath, precision] = process.argv.slice(2)
const digits = Math.round(-Math.log10(Number(precision)))
const round = point => point.map(value => Number(value.toFixed(digits)))
const key = point => point[0] + "," + point[1]
const ringsOf = geometry => geometry.type === "Polygon" ? geometry.coordinates : geometry.coordinates.flat()

const originals = []
const places = new Map()
for (const feature of JSON.parse(fs.readFileSync(originalPath, "utf8")).features) {
  for (const ring of ringsOf(feature.geometry)) {
    const points = []
    for (const point of ring.map(round)) if (!points.length || key(point) !== key(points.at(-1))) points.push(point)
    if (points.length > 1 && key(points[0]) === key(points.at(-1))) points.pop()
    points.forEach((point, index) => {
      if (!places.has(key(point))) places.set(key(point), [])
      places.get(key(point)).push([originals.length, index])
    })
    originals.push({ points, code: feature.properties.code })
  }
}

// Where a point is in the originals. Tools differ in how they round a half, so a
// neighbouring value counts when the exact one is missing.
function find(point) {
  const exact = places.get(key(point))
  if (exact) return exact
  const unit = 10 ** -digits
  const found = []
  for (const dx of [-unit, 0, unit]) for (const dy of [-unit, 0, unit])
    found.push(...places.get(key(round([point[0] + dx, point[1] + dy]))) || [])
  return found
}

// The original points between two neighbours in a simplified ring, or none when
// the pair is not a stretch of one original ring.
function stretches(ring, code) {
  const votes = new Map()
  for (const point of ring) for (const [id] of find(point))
    if (originals[id].code === code) votes.set(id, (votes.get(id) || 0) + 1)
  const id = [...votes].sort((a, b) => b[1] - a[1])[0]?.[0]
  if (id === undefined) return ring.slice(1).map(() => null)
  const { points } = originals[id]
  const positions = ring.map(point => find(point).find(place => place[0] === id)?.[1])
  const count = points.length
  // Going the right way round, the steps between points add up to one lap.
  let lap = 0
  for (let i = 1; i < positions.length; i++)
    if (positions[i] !== undefined && positions[i - 1] !== undefined) lap += (positions[i] - positions[i - 1] + count) % count
  const step = lap <= count ? 1 : -1
  return ring.slice(1).map((_, i) => {
    const between = []
    if (positions[i] === undefined || positions[i + 1] === undefined) return null
    for (let at = (positions[i] + step + count) % count; at !== positions[i + 1]; at = (at + step + count) % count)
      between.push(points[at])
    return between
  })
}

// Edges and towns are looked up by one-degree cell.
const cell = (x, y) => Math.floor(x) + "," + Math.floor(y)
function* cellsOf(points) {
  const xs = points.map(point => point[0]), ys = points.map(point => point[1])
  for (let x = Math.floor(Math.min(...xs)); x <= Math.floor(Math.max(...xs)); x++)
    for (let y = Math.floor(Math.min(...ys)); y <= Math.floor(Math.max(...ys)); y++) yield x + "," + y
}
const towns = new Map()
for (const line of fs.readFileSync(townsPath, "utf8").split("\n").filter(Boolean)) {
  const town = line.split("\t").map(Number)
  if (!towns.has(cell(...town))) towns.set(cell(...town), [])
  towns.get(cell(...town)).push(town)
}

function inside([x, y], polygon) {
  let result = false
  for (let i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    const [x1, y1] = polygon[i], [x2, y2] = polygon[j]
    if ((y1 > y) !== (y2 > y) && x < (x2 - x1) * (y - y1) / (y2 - y1) + x1) result = !result
  }
  return result
}

const side = (a, b, c) => Math.sign((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]))
const crosses = (a, b, c, d) => side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0

const collection = JSON.parse(fs.readFileSync(simplifiedPath, "utf8"))
const edges = []
const lines = []
for (const feature of collection.features) {
  for (const ring of ringsOf(feature.geometry)) {
    const line = stretches(ring, feature.properties.code).map((between, i) =>
      ({ from: ring[i], to: ring[i + 1], between: between || [], unknown: !between, restored: false }))
    edges.push(...line)
    lines.push({ ring, line })
  }
}
const edgesIn = new Map()
for (const edge of edges) for (const name of cellsOf([edge.from, edge.to])) {
  if (!edgesIn.has(name)) edgesIn.set(name, [])
  edgesIn.get(name).push(edge)
}

// Kilometres from a town to a line.
function distance([x, y], line) {
  const scale = Math.cos(y * Math.PI / 180)
  let best = Infinity
  for (let i = 1; i < line.length; i++) {
    const ax = (line[i - 1][0] - x) * scale, ay = line[i - 1][1] - y
    const dx = (line[i][0] - x) * scale - ax, dy = line[i][1] - y - ay
    const length = dx * dx + dy * dy
    const along = length ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / length)) : 0
    best = Math.min(best, Math.hypot(ax + along * dx, ay + along * dy))
  }
  return best * 111.2
}
const nearShore = 8    // a town this close to the original outline belongs to it
const pushedOff = 2    // and may end up this much further off

const originalsIn = new Map()
for (const { points } of originals) for (const name of cellsOf(points)) {
  if (!originalsIn.has(name)) originalsIn.set(name, [])
  originalsIn.get(name).push(points)
}
const harbours = new Map()
for (const [name, list] of towns)
  harbours.set(name, list.filter(town => !(originalsIn.get(name) || []).some(points => inside(town, points))))

const pending = []
const restore = edge => {
  if (edge.restored || !edge.between.length) return
  edge.restored = true
  pending.push(edge)
}
// The cells within nearShore of a stretch, which can reach past its own cells.
function* cellsNear(points) {
  const xs = points.map(point => point[0]), ys = points.map(point => point[1])
  const dy = nearShore / 111.2
  const widest = Math.min(89, Math.max(...ys.map(Math.abs)) + dy)
  const dx = dy / Math.cos(widest * Math.PI / 180)
  yield* cellsOf([[Math.min(...xs) - dx, Math.min(...ys) - dy], [Math.max(...xs) + dx, Math.max(...ys) + dy]])
}
for (const edge of edges) {
  if (!edge.between.length) continue
  const area = [edge.from, ...edge.between, edge.to]
  for (const name of cellsOf(area))
    if ((towns.get(name) || []).some(town => inside(town, area))) restore(edge)
  if (edge.restored) continue
  for (const name of cellsNear(area))
    if ((harbours.get(name) || []).some(town => {
      const off = distance(town, area)
      return off < nearShore && distance(town, [edge.from, edge.to]) > off + pushedOff
    })) restore(edge)
}
const forTowns = pending.length
while (pending.length) {
  const edge = pending.pop()
  const path = [edge.from, ...edge.between, edge.to]
  for (let i = 1; i < path.length; i++)
    for (const name of cellsOf([path[i - 1], path[i]]))
      for (const other of edgesIn.get(name) || [])
        if (!other.restored && other.between.length && crosses(path[i - 1], path[i], other.from, other.to)) restore(other)
}

const unmatched = edges.filter(edge => edge.unknown).length
let added = 0
for (const { ring, line } of lines) {
  const points = [ring[0]]
  for (const edge of line) {
    if (edge.restored) points.push(...edge.between)
    if (edge.restored) added += edge.between.length
    points.push(edge.to)
  }
  ring.splice(0, ring.length, ...points)
}
fs.writeFileSync(simplifiedPath, JSON.stringify(collection))
console.log(`Restored ${edges.filter(edge => edge.restored).length} stretches (${forTowns} for towns), ${added} points` +
  (unmatched ? `; ${unmatched} edges are not in the original` : ""))
