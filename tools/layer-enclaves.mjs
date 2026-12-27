// Draw every country after the countries whose outline surrounds it.
//
// Usage: node layer-enclaves.mjs MAP...
// Each MAP is GeoJSON and is rewritten in place when its order changes.
//
// The globe fills only the outer ring of each polygon, so an enclave (Vatican
// City, San Marino, Lesotho, the exclaves of Central Asia) must come after the
// country around it or that country's fill covers it. Features keep their
// order otherwise. Two countries can each hold an exclave of the other; no
// order draws both on top, so the one whose country code sorts last goes
// first, and its polygons inside the other are listed in its "lifted"
// property: the globe draws those again after every country.
import fs from "node:fs"

const ringsOf = geometry => geometry.type === "Polygon" ? [geometry.coordinates] : geometry.coordinates

function inside([x, y], ring) {
  let result = false
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [x1, y1] = ring[i], [x2, y2] = ring[j]
    if ((y1 > y) !== (y2 > y) && x < (x2 - x1) * (y - y1) / (y2 - y1) + x1) result = !result
  }
  return result
}

function boundsOf(ring) {
  const xs = ring.map(point => point[0]), ys = ring.map(point => point[1])
  return [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)]
}

// A point well inside a ring: the middle of the widest span across it, on a line
// that passes no vertex.
function pointIn(ring, [, south, , north]) {
  const levels = [...new Set(ring.map(point => point[1]))].sort((a, b) => a - b)
  let y = (south + north) / 2
  if (levels.includes(y)) {
    const above = levels.find(level => level > y)
    y = (y + (above ?? north)) / 2
  }
  const crossings = []
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [x1, y1] = ring[i], [x2, y2] = ring[j]
    if ((y1 > y) !== (y2 > y)) crossings.push((x2 - x1) * (y - y1) / (y2 - y1) + x1)
  }
  crossings.sort((a, b) => a - b)
  let best = null
  for (let i = 0; i + 1 < crossings.length; i += 2)
    if (!best || crossings[i + 1] - crossings[i] > best[1] - best[0]) best = [crossings[i], crossings[i + 1]]
  return best && [(best[0] + best[1]) / 2, y]
}

export function layerEnclaves(features) {
  const outlines = features.map(feature => ringsOf(feature.geometry).map(polygon => {
    const ring = polygon[0]
    const bounds = boundsOf(ring)
    return { ring, bounds, point: pointIn(ring, bounds) }
  }))
  const surrounds = (a, point) => outlines[a].some(({ ring, bounds: [west, south, east, north] }) =>
    point[0] > west && point[0] < east && point[1] > south && point[1] < north && inside(point, ring))
  // under[b] holds every feature whose outline surrounds part of feature b.
  const under = features.map(() => new Set())
  outlines.forEach((rings, b) => {
    for (const { point } of rings) {
      if (!point) continue
      outlines.forEach((_, a) => {
        if (a !== b && surrounds(a, point)) under[b].add(a)
      })
    }
  })
  // The later of two features by country code. Entries sharing a code are
  // told apart by their shapes, so the order they arrived in never matters.
  const codeOf = index => String(features[index].properties?.code ?? "")
  const shapes = new Map()
  const shapeOf = index => shapes.get(index)
    ?? shapes.set(index, JSON.stringify(features[index].geometry.coordinates)).get(index)
  const last = (a, b) => {
    if (codeOf(a) !== codeOf(b)) return codeOf(a) > codeOf(b) ? a : b
    return shapeOf(a) > shapeOf(b) ? a : b
  }
  const order = []
  const placed = new Set()
  while (order.length < features.length) {
    const waiting = features.map((_, index) => index).filter(index => !placed.has(index))
    const blocking = index => [...under[index]].filter(a => !placed.has(a))
    let next = waiting.find(index => !blocking(index).length)
    if (next === undefined) {
      // Every waiting feature is held up by a loop of exclaves: walk to the loop
      // and let one member go first. Which one depends on country codes alone,
      // so the order the file arrived in never changes the outcome.
      const path = [waiting.reduce(last)]
      const blocker = index => blocking(index).reduce(last)
      while (!path.includes(blocker(path.at(-1)))) path.push(blocker(path.at(-1)))
      next = path.slice(path.indexOf(blocker(path.at(-1)))).reduce(last)
      console.log(`${path.map(index => features[index].properties.code).join(", ")}: exclaves of each other`)
    }
    placed.add(next)
    order.push(next)
  }
  const lifted = features.filter((_, b) => [...under[b]].some(a => order.indexOf(a) < order.indexOf(b) && a > b)).length
  // Polygons still inside a country drawn after theirs, in an exclave loop.
  const above = features.map((_, b) => outlines[b].flatMap(({ point }, index) => point
    && [...under[b]].some(a => order.indexOf(a) > order.indexOf(b) && surrounds(a, point)) ? [index] : []))
  return { layered: order.map(index => features[index]), lifted, above: order.map(index => above[index]) }
}

for (const path of process.argv.slice(2)) {
  const collection = JSON.parse(fs.readFileSync(path, "utf8"))
  const { layered, lifted, above } = layerEnclaves(collection.features)
  const marked = layered.map((feature, index) => String(feature.properties.lifted ?? []) === String(above[index]))
  if (layered.every((feature, index) => feature === collection.features[index] && marked[index])) continue
  layered.forEach((feature, index) => {
    if (above[index].length) feature.properties.lifted = above[index]
    else delete feature.properties.lifted
  })
  collection.features = layered
  fs.writeFileSync(path, JSON.stringify(collection))
  console.log(`${path.split("/").pop()}: ${lifted} enclosed countries now drawn after the country around them, `
    + `${above.flat().length} polygons drawn again over the country around them`)
}
