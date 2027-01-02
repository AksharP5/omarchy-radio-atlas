import assert from "node:assert/strict"
import { layerEnclaves } from "../tools/layer-enclaves.mjs"

const square = (x, y, size) => [[[x, y], [x + size, y], [x + size, y + size], [x, y + size], [x, y]]]
const names = "ABCD"
const offset = { A: [0, 0], B: [6, 0], C: [0, 6], D: [6, 6] }

// Each pair is [surrounding, enclosed]. A country has a square of its own, a
// square around every country it surrounds, and a small one where the squares
// of the countries around it overlap: one spot inside all of them at once.
function countries(order, pairs) {
  return order.split("").map(code => {
    const polygons = [square(names.indexOf(code) * 100, -50, 10)]
    for (const enclosed of names) {
      const around = pairs.filter(pair => pair[1] === enclosed).map(pair => pair[0])
      const x = names.indexOf(enclosed) * 100
      if (around.includes(code)) polygons.push(square(x + offset[code][0], offset[code][1], 10))
      if (enclosed === code && around.length) polygons.push(square(x + 7.5, 7.5, 1))
    }
    return { type: "Feature", properties: { code }, geometry: { type: "MultiPolygon", coordinates: polygons } }
  })
}

const codes = features => features.map(feature => feature.properties.code).join("")
const quiet = run => {
  const log = console.log
  console.log = () => {}
  try { return run() } finally { console.log = log }
}
const layer = features => quiet(() => layerEnclaves(features))

// An enclave is drawn after the country around it; the rest keep their order.
assert.equal(codes(layer(countries("BACD", [["A", "B"]])).layered), "ABCD")
assert.equal(codes(layer(countries("ABCD", [["D", "B"]])).layered), "ACDB")

// Loops of exclaves: a second run changes nothing, and the order the file
// arrived in does not decide which member of a loop goes first.
const loops = [["A", "D"], ["B", "C"], ["C", "A"], ["C", "B"], ["D", "A"], ["D", "B"], ["D", "C"]]
for (const arrival of ["ABCD", "BADC", "ADBC", "DCBA", "CADB", "BDAC"]) {
  const once = layer(countries(arrival, loops))
  const twice = layer(once.layered)
  assert.equal(codes(twice.layered), codes(once.layered), `${arrival} settles in one run`)
  assert.deepEqual(twice.above, once.above, `${arrival} lifts the same polygons`)
  assert.equal(codes(once.layered)[0], "D", `${arrival} starts with the same country`)
}

// Two countries holding an exclave of each other: the same one goes first
// whichever is listed first, and its exclave is the one drawn again.
const pair = [["A", "B"], ["B", "A"]]
for (const arrival of ["ABCD", "BACD"]) {
  const { layered, above } = layer(countries(arrival, pair))
  assert.equal(codes(layered).replace(/[CD]/g, ""), "BA", arrival)
  assert.deepEqual(above[codes(layered).indexOf("B")], [2], arrival)
  assert.deepEqual(above[codes(layered).indexOf("A")], [], arrival)
}

// Two entries sharing a code and holding an exclave of each other: their
// shapes settle which goes first, so repeated runs keep both in place.
{
  const entry = (name, home, exclave) => ({
    type: "Feature",
    properties: { code: "AA", name },
    geometry: { type: "MultiPolygon", coordinates: [square(home, 0, 10), square(exclave, 2, 1)] }
  })
  const x = entry("X", 0, 22), y = entry("Y", 20, 2)
  const names = features => features.map(feature => feature.properties.name).join("")
  const first = layer([x, y]), second = layer(first.layered), other = layer([y, x])
  assert.equal(names(second.layered), names(first.layered))
  assert.equal(names(other.layered), names(first.layered))
  assert.deepEqual(second.above, first.above)
  assert.deepEqual(other.above, first.above)
}

console.log("layer-enclaves tests passed")
