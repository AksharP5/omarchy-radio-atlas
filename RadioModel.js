var radians = Math.PI / 180
var degrees = 180 / Math.PI
var estimatedLocationCache = ({})
var estimatedRegionCache = ({})
var estimatedFeatures = null
var maximumSelectionBytes = 4194304

function clamp(value, minimum, maximum) {
  return Math.max(minimum, Math.min(maximum, value))
}

function wrapLongitude(value) {
  var wrapped = (value + 180) % 360
  if (wrapped < 0) wrapped += 360
  return wrapped - 180
}

function limitKineticVelocity(x, y, maximumSpeed) {
  var velocityX = Number(x)
  var velocityY = Number(y)
  var limit = Number(maximumSpeed)
  if (!isFinite(velocityX) || !isFinite(velocityY) || !isFinite(limit) || limit <= 0)
    return { x: 0, y: 0, speed: 0 }

  var speed = Math.sqrt(velocityX * velocityX + velocityY * velocityY)
  if (!isFinite(speed) || speed <= 0) return { x: 0, y: 0, speed: 0 }
  if (speed <= limit) return { x: velocityX, y: velocityY, speed: speed }

  var ratio = limit / speed
  return { x: velocityX * ratio, y: velocityY * ratio, speed: limit }
}

function kineticLaunchVelocity(x, y, minimumSpeed, maximumSpeed) {
  var limited = limitKineticVelocity(x, y, maximumSpeed)
  var threshold = Math.max(0, Number(minimumSpeed) || 0)
  return {
    x: limited.speed >= threshold ? limited.x : 0,
    y: limited.speed >= threshold ? limited.y : 0,
    active: limited.speed >= threshold
  }
}

function kineticReleaseVelocity(nativeX, nativeY, sampledX, sampledY,
                                sampleAgeMilliseconds, maximumSampleAgeMilliseconds) {
  var nativeVelocityX = Number(nativeX)
  var nativeVelocityY = Number(nativeY)
  var sampledVelocityX = Number(sampledX)
  var sampledVelocityY = Number(sampledY)
  if (!isFinite(nativeVelocityX)) nativeVelocityX = 0
  if (!isFinite(nativeVelocityY)) nativeVelocityY = 0
  if (!isFinite(sampledVelocityX)) sampledVelocityX = 0
  if (!isFinite(sampledVelocityY)) sampledVelocityY = 0

  var nativeSpeed = Math.sqrt(
    nativeVelocityX * nativeVelocityX + nativeVelocityY * nativeVelocityY)
  var sampledSpeed = Math.sqrt(
    sampledVelocityX * sampledVelocityX + sampledVelocityY * sampledVelocityY)
  var sampleAge = Number(sampleAgeMilliseconds)
  var maximumSampleAge = Math.max(0, Number(maximumSampleAgeMilliseconds) || 0)
  var sampleIsFresh = isFinite(sampleAge) && sampleAge >= 0
    && sampleAge <= maximumSampleAge
  var sampleIsAligned = nativeSpeed === 0
    || nativeVelocityX * sampledVelocityX + nativeVelocityY * sampledVelocityY > 0
  if (sampleIsFresh && sampledSpeed > nativeSpeed && sampleIsAligned) {
    return { x: sampledVelocityX, y: sampledVelocityY }
  }
  return { x: nativeVelocityX, y: nativeVelocityY }
}

function advanceKineticRotation(state, elapsedSeconds, options) {
  var current = state || ({})
  var config = options || ({})
  var longitude = Number(current.longitude)
  var latitude = Number(current.latitude)
  var velocityX = Number(current.velocityX)
  var velocityY = Number(current.velocityY)
  var elapsed = Number(elapsedSeconds)
  if (!isFinite(longitude)) longitude = 0
  if (!isFinite(latitude)) latitude = 0
  if (!isFinite(velocityX)) velocityX = 0
  if (!isFinite(velocityY)) velocityY = 0

  var speed = Math.sqrt(velocityX * velocityX + velocityY * velocityY)
  if (!isFinite(speed) || speed <= 0 || !isFinite(elapsed) || elapsed <= 0) {
    return {
      longitude: wrapLongitude(longitude),
      latitude: latitude,
      velocityX: velocityX,
      velocityY: velocityY,
      active: speed > 0
    }
  }

  var deceleration = Number(config.deceleration)
  if (!isFinite(deceleration) || deceleration < 0) deceleration = 0
  var activeTime = deceleration > 0 ? Math.min(elapsed, speed / deceleration) : elapsed
  var nextSpeed = Math.max(0, speed - deceleration * activeTime)
  var distance = (speed + nextSpeed) * activeTime / 2
  var directionX = velocityX / speed
  var directionY = velocityY / speed
  var deltaX = directionX * distance
  var deltaY = directionY * distance

  var scale = Number(config.scale)
  if (!isFinite(scale) || scale <= 0) scale = 1
  var longitudeSensitivity = Number(config.longitudeSensitivity)
  var latitudeSensitivity = Number(config.latitudeSensitivity)
  if (!isFinite(longitudeSensitivity)) longitudeSensitivity = 0
  if (!isFinite(latitudeSensitivity)) latitudeSensitivity = 0
  var minimumLatitude = Number(config.minimumLatitude)
  var maximumLatitude = Number(config.maximumLatitude)
  if (!isFinite(minimumLatitude)) minimumLatitude = -78
  if (!isFinite(maximumLatitude)) maximumLatitude = 78

  var nextLongitude = wrapLongitude(longitude - deltaX * longitudeSensitivity / scale)
  var nextLatitude = clamp(
    latitude + deltaY * latitudeSensitivity / scale,
    minimumLatitude, maximumLatitude)
  var nextVelocityX = directionX * nextSpeed
  var nextVelocityY = directionY * nextSpeed
  if ((nextLatitude >= maximumLatitude && nextVelocityY > 0)
      || (nextLatitude <= minimumLatitude && nextVelocityY < 0))
    nextVelocityY = 0

  var remainingSpeed = Math.sqrt(
    nextVelocityX * nextVelocityX + nextVelocityY * nextVelocityY)
  return {
    longitude: nextLongitude,
    latitude: nextLatitude,
    velocityX: nextVelocityX,
    velocityY: nextVelocityY,
    active: remainingSpeed > 1e-9
  }
}

function project(latitude, longitude, centreLatitude, centreLongitude) {
  var phi = Number(latitude) * radians
  var lambda = wrapLongitude(Number(longitude) - Number(centreLongitude)) * radians
  var phi0 = Number(centreLatitude) * radians
  var cosPhi = Math.cos(phi)
  var sinPhi = Math.sin(phi)
  var cosPhi0 = Math.cos(phi0)
  var sinPhi0 = Math.sin(phi0)

  return {
    x: cosPhi * Math.sin(lambda),
    y: cosPhi0 * sinPhi - sinPhi0 * cosPhi * Math.cos(lambda),
    z: sinPhi0 * sinPhi + cosPhi0 * cosPhi * Math.cos(lambda)
  }
}

function unproject(x, y, centreLatitude, centreLongitude) {
  var rho2 = x * x + y * y
  if (rho2 > 1) return null

  var z = Math.sqrt(Math.max(0, 1 - rho2))
  var phi0 = Number(centreLatitude) * radians
  var cosPhi0 = Math.cos(phi0)
  var sinPhi0 = Math.sin(phi0)
  var latitude = Math.asin(y * cosPhi0 + z * sinPhi0)
  var longitude = Number(centreLongitude) * radians
    + Math.atan2(x, z * cosPhi0 - y * sinPhi0)

  return {
    latitude: latitude * degrees,
    longitude: wrapLongitude(longitude * degrees)
  }
}

function pointInRing(longitude, latitude, ring) {
  var inside = false
  if (!Array.isArray(ring) || ring.length < 3) return false

  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    var xi = Number(ring[i][0])
    var yi = Number(ring[i][1])
    var xj = Number(ring[j][0])
    var yj = Number(ring[j][1])
    var crosses = (yi > latitude) !== (yj > latitude)
      && longitude < (xj - xi) * (latitude - yi) / ((yj - yi) || 1e-12) + xi
    if (crosses) inside = !inside
  }
  return inside
}

function pointInPolygon(longitude, latitude, polygon) {
  if (!Array.isArray(polygon) || polygon.length === 0) return false
  if (!pointInRing(longitude, latitude, polygon[0])) return false

  for (var i = 1; i < polygon.length; i++) {
    if (pointInRing(longitude, latitude, polygon[i])) return false
  }
  return true
}

// A ring of unit vectors stored as [x, y, z, ...] is bounded by a cap: the unit
// vector nearest its middle and the angle out to its farthest point. The cap
// lets the globe skip a ring without projecting its points. A cap of 90 degrees
// or more is never skipped.
function ringBounds(world) {
  var points = Math.floor(world.length / 3)
  var x = 0
  var y = 0
  var z = 0
  for (var i = 0; i < points; i++) {
    x += world[i * 3]
    y += world[i * 3 + 1]
    z += world[i * 3 + 2]
  }

  var length = Math.sqrt(x * x + y * y + z * z)
  var never = { x: 0, y: 0, z: 1, edge: 2, reach: 2 }
  if (!(length > 1e-9)) return never
  x /= length
  y /= length
  z /= length

  var nearest = 1
  for (var point = 0; point < points; point++) {
    var dot = x * world[point * 3] + y * world[point * 3 + 1] + z * world[point * 3 + 2]
    if (dot < nearest) nearest = dot
  }

  // A little slack keeps rounding from ever hiding a point that is drawn.
  var angle = Math.acos(clamp(nearest, -1, 1)) + 1e-6
  if (angle >= Math.PI / 2) return never
  var sine = Math.sin(angle)
  return { x: x, y: y, z: z, edge: sine, reach: 2 * Math.sin(angle / 2) }
}

// True when a ring cannot change the picture: it lies wholly on the far side of
// the globe, or wholly on the near side and clear of the canvas. A ring that may
// cross the limb is never skipped, because its fill follows the limb.
function ringIsCulled(bounds, sinLatitude, cosLatitude, sinLongitude, cosLongitude,
                      centreX, centreY, radius, width, height) {
  var horizontal = bounds.x * cosLongitude + bounds.y * sinLongitude
  var depth = sinLatitude * bounds.z + cosLatitude * horizontal
  if (depth < -bounds.edge) return true
  if (depth <= bounds.edge) return false

  var screenX = centreX + (bounds.y * cosLongitude - bounds.x * sinLongitude) * radius
  var screenY = centreY - (cosLatitude * bounds.z - sinLatitude * horizontal) * radius
  var reach = bounds.reach * radius + 2
  return screenX + reach < 0 || screenX - reach > width
    || screenY + reach < 0 || screenY - reach > height
}

// Pick the detailed map once zoomed in past enterScale, and keep it until the
// zoom falls below exitScale, so a zoom that rests near the limit does not flip.
function nextCountryDetail(detailed, scale, enterScale, exitScale) {
  return scale >= (detailed ? exitScale : enterScale)
}

// Later features are drawn over earlier ones, so the last match is the one on
// top: a small territory listed after the coarse outline that swallows it. The
// polygons a feature lists as lifted are drawn after every country (Globe.qml),
// so they are looked at first.
function countryAt(features, latitude, longitude) {
  var rows = Array.isArray(features) ? features : []
  for (var pass = 0; pass < 2; pass++) {
    for (var i = rows.length - 1; i >= 0; i--) {
      var feature = rows[i]
      if (!feature || !feature.geometry) continue
      var geometry = feature.geometry
      var polygons = geometry.type === "Polygon" ? [geometry.coordinates] : geometry.coordinates
      if (!Array.isArray(polygons)) continue
      var lifted = feature.properties && Array.isArray(feature.properties.lifted) ? feature.properties.lifted : []
      if (pass === 0 && lifted.length === 0) continue

      for (var p = 0; p < polygons.length; p++) {
        if ((pass === 0) !== (lifted.indexOf(p) >= 0)) continue
        if (pointInPolygon(longitude, latitude, polygons[p])) return feature.properties || null
      }
    }
  }
  return null
}

function countryCentre(features, code) {
  var rows = Array.isArray(features) ? features : []
  var wanted = String(code || "").toUpperCase()

  for (var i = 0; i < rows.length; i++) {
    var feature = rows[i]
    if (!feature || !feature.geometry || !feature.properties) continue
    if (String(feature.properties.code || "").toUpperCase() !== wanted) continue

    var geometry = feature.geometry
    var polygons = geometry.type === "Polygon" ? [geometry.coordinates] : geometry.coordinates
    if (!Array.isArray(polygons)) return null

    var best = null
    for (var p = 0; p < polygons.length; p++) {
      var ring = polygons[p] && polygons[p][0]
      if (!Array.isArray(ring) || ring.length < 3) continue

      var points = []
      var previousLongitude = Number(ring[0][0])
      for (var n = 0; n < ring.length; n++) {
        var longitude = Number(ring[n][0])
        var latitude = Number(ring[n][1])
        if (!isFinite(longitude) || !isFinite(latitude)) continue
        if (points.length > 0) {
          while (longitude - previousLongitude > 180) longitude -= 360
          while (longitude - previousLongitude < -180) longitude += 360
        }
        points.push([longitude, latitude])
        previousLongitude = longitude
      }
      if (points.length < 3) continue

      var crossSum = 0
      var longitudeSum = 0
      var latitudeSum = 0
      for (var pointIndex = 0, previous = points.length - 1;
           pointIndex < points.length; previous = pointIndex++) {
        var first = points[previous]
        var second = points[pointIndex]
        var cross = first[0] * second[1] - second[0] * first[1]
        crossSum += cross
        longitudeSum += (first[0] + second[0]) * cross
        latitudeSum += (first[1] + second[1]) * cross
      }

      var area = Math.abs(crossSum)
      if (area < 1e-9 || (best && area <= best.area)) continue
      best = {
        area: area,
        latitude: latitudeSum / (3 * crossSum),
        longitude: wrapLongitude(longitudeSum / (3 * crossSum))
      }
    }

    return best ? { latitude: best.latitude, longitude: best.longitude } : null
  }

  return null
}

function countryEstimateRegion(features, code) {
  var bestPolygon = null
  var bestArea = 0

  for (var i = 0; i < features.length; i++) {
    var feature = features[i]
    if (!feature || !feature.geometry || !feature.properties) continue
    if (String(feature.properties.code || "").toUpperCase() !== code) continue

    var geometry = feature.geometry
    var polygons = geometry.type === "Polygon" ? [geometry.coordinates] : geometry.coordinates
    if (!Array.isArray(polygons)) break
    for (var p = 0; p < polygons.length; p++) {
      var ring = polygons[p] && polygons[p][0]
      if (!Array.isArray(ring) || ring.length < 3) continue
      var points = []
      var previousLongitude = Number(ring[0][0])
      for (var pointIndex = 0; pointIndex < ring.length; pointIndex++) {
        var longitude = Number(ring[pointIndex][0])
        var latitude = Number(ring[pointIndex][1])
        if (!isFinite(longitude) || !isFinite(latitude)) continue
        if (points.length > 0) {
          while (longitude - previousLongitude > 180) longitude -= 360
          while (longitude - previousLongitude < -180) longitude += 360
        }
        points.push([longitude, latitude])
        previousLongitude = longitude
      }
      if (points.length < 3) continue

      var area = 0
      for (var n = 0, previous = points.length - 1; n < points.length; previous = n++)
        area += points[previous][0] * points[n][1] - points[n][0] * points[previous][1]
      area = Math.abs(area)
      if (area > bestArea) {
        bestArea = area
        bestPolygon = [points].concat(polygons[p].slice(1))
      }
    }
    break
  }

  if (!bestPolygon) return null
  var bestRing = bestPolygon[0]
  var minimumLongitude = Infinity
  var maximumLongitude = -Infinity
  var minimumLatitude = Infinity
  var maximumLatitude = -Infinity
  for (var boundIndex = 0; boundIndex < bestRing.length; boundIndex++) {
    minimumLongitude = Math.min(minimumLongitude, bestRing[boundIndex][0])
    maximumLongitude = Math.max(maximumLongitude, bestRing[boundIndex][0])
    minimumLatitude = Math.min(minimumLatitude, bestRing[boundIndex][1])
    maximumLatitude = Math.max(maximumLatitude, bestRing[boundIndex][1])
  }

  return {
    polygon: bestPolygon,
    minimumLongitude: minimumLongitude,
    maximumLongitude: maximumLongitude,
    minimumLatitude: minimumLatitude,
    maximumLatitude: maximumLatitude
  }
}

function estimatedCountryLocation(features, code, key) {
  if (!Array.isArray(features)) return null
  if (estimatedFeatures !== features) {
    estimatedFeatures = features
    estimatedRegionCache = ({})
    estimatedLocationCache = ({})
  }
  var wanted = String(code || "").toUpperCase()
  var cacheKey = "$" + wanted + ":" + String(key || wanted)
  if (estimatedLocationCache[cacheKey] !== undefined)
    return estimatedLocationCache[cacheKey]
  var regionKey = "$" + wanted
  if (estimatedRegionCache[regionKey] === undefined)
    estimatedRegionCache[regionKey] = countryEstimateRegion(features, wanted)
  var region = estimatedRegionCache[regionKey]
  if (!region) return null

  var seed = 2166136261
  var source = String(key || wanted)
  for (var character = 0; character < source.length; character++) {
    seed ^= source.charCodeAt(character)
    seed = Math.imul(seed, 16777619)
  }
  seed >>>= 0

  function random() {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
    return seed / 4294967296
  }

  for (var attempt = 0; attempt < 96; attempt++) {
    var candidateLongitude = region.minimumLongitude
      + random() * (region.maximumLongitude - region.minimumLongitude)
    var candidateLatitude = region.minimumLatitude
      + random() * (region.maximumLatitude - region.minimumLatitude)
    if (pointInPolygon(candidateLongitude, candidateLatitude, region.polygon)) {
      var location = {
        latitude: candidateLatitude,
        longitude: wrapLongitude(candidateLongitude)
      }
      estimatedLocationCache[cacheKey] = location
      return location
    }
  }
  var centre = countryCentre(features, wanted)
  if (centre) estimatedLocationCache[cacheKey] = centre
  return centre
}

function stationPosition(station, width, height, scale, centreLatitude, centreLongitude) {
  if (!station || station.latitude === null || station.longitude === null) return null
  var point = project(station.latitude, station.longitude, centreLatitude, centreLongitude)
  if (point.z < 0) return null
  var radius = Math.min(width, height) * 0.44 * scale
  return {
    x: width / 2 + point.x * radius,
    y: height / 2 - point.y * radius,
    z: point.z
  }
}

function nearestVisibleStation(stations, centreLatitude, centreLongitude, excludedUuid,
                               width, height, scale) {
  var rows = Array.isArray(stations) ? stations : []
  var excluded = String(excludedUuid || "")
  var viewportWidth = Number(width)
  var viewportHeight = Number(height)
  var viewportScale = Number(scale)
  var constrainToViewport = isFinite(viewportWidth) && viewportWidth > 0
    && isFinite(viewportHeight) && viewportHeight > 0
    && isFinite(viewportScale) && viewportScale > 0
  var viewportRadius = constrainToViewport
    ? Math.min(viewportWidth, viewportHeight) * 0.44 * viewportScale : 0
  var nearest = null
  var nearestDepth = -Infinity
  var preferred = null
  var preferredDepth = -Infinity

  for (var i = 0; i < rows.length; i++) {
    var station = rows[i]
    if (!station || station.latitude === null || station.longitude === null) continue
    var latitude = Number(station.latitude)
    var longitude = Number(station.longitude)
    if (!isFinite(latitude) || !isFinite(longitude)) continue
    var point = project(latitude, longitude, centreLatitude, centreLongitude)
    if (!isFinite(point.z) || point.z < 0) continue
    if (constrainToViewport) {
      var screenX = viewportWidth / 2 + point.x * viewportRadius
      var screenY = viewportHeight / 2 - point.y * viewportRadius
      if (screenX < 0 || screenX > viewportWidth
          || screenY < 0 || screenY > viewportHeight)
        continue
    }
    if (point.z > nearestDepth) {
      nearest = station
      nearestDepth = point.z
    }
    if (String(station.uuid || "") !== excluded && point.z > preferredDepth) {
      preferred = station
      preferredDepth = point.z
    }
  }

  return preferred || nearest
}

// Listed coordinates are sometimes far out at sea while the listing names a
// country. A point this far from that country, with no mapped land nearby, is
// treated as a mistake and the station is placed inside its country instead.
// The map lacks many small islands, so a row that radio-place has checked
// against its town index ("locationChecked": true) is left to that judgement.
var strandedDistance = 2000
var strandedShore = 300
var strandedFeatures = null
var strandedOutlines = ({})
var strandedResults = ({})
var strandedCount = 0
var strandedLimit = 20000

// An outline as unit vectors: the corners, and for each edge the pole of its
// great circle plus two vectors bounding the lune that holds the edge.
function outlinePoints(features, code) {
  var corners = []
  var edges = []
  for (var i = 0; i < features.length; i++) {
    var feature = features[i]
    if (!feature || !feature.geometry || !feature.properties) continue
    if (code !== null && String(feature.properties.code || "").toUpperCase() !== code) continue
    var geometry = feature.geometry
    var polygons = geometry.type === "Polygon" ? [geometry.coordinates] : geometry.coordinates
    if (!Array.isArray(polygons)) continue
    for (var p = 0; p < polygons.length; p++) {
      var ring = polygons[p] && polygons[p][0]
      if (!Array.isArray(ring)) continue
      var previous = null
      for (var n = 0; n < ring.length; n++) {
        var longitude = Number(ring[n][0]) * radians
        var latitude = Number(ring[n][1]) * radians
        if (!isFinite(longitude) || !isFinite(latitude)) continue
        var cosLatitude = Math.cos(latitude)
        var point = [cosLatitude * Math.cos(longitude), cosLatitude * Math.sin(longitude), Math.sin(latitude)]
        corners.push(point[0], point[1], point[2])
        if (previous) {
          var a = previous
          var poleX = a[1] * point[2] - a[2] * point[1]
          var poleY = a[2] * point[0] - a[0] * point[2]
          var poleZ = a[0] * point[1] - a[1] * point[0]
          var length = Math.sqrt(poleX * poleX + poleY * poleY + poleZ * poleZ)
          if (length > 1e-12) {
            poleX /= length
            poleY /= length
            poleZ /= length
            edges.push(poleX, poleY, poleZ,
              poleY * a[2] - poleZ * a[1], poleZ * a[0] - poleX * a[2], poleX * a[1] - poleY * a[0],
              point[1] * poleZ - point[2] * poleY, point[2] * poleX - point[0] * poleZ, point[0] * poleY - point[1] * poleX)
          }
        }
        previous = point
      }
    }
  }
  return { corners: corners, edges: edges }
}

function countryOutline(features, code) {
  if (strandedFeatures !== features) {
    strandedFeatures = features
    strandedOutlines = ({})
    strandedResults = ({})
    strandedCount = 0
  }
  var cacheKey = code === null ? "*" : "$" + code
  if (strandedOutlines[cacheKey] === undefined)
    strandedOutlines[cacheKey] = outlinePoints(features, code)
  return strandedOutlines[cacheKey]
}

// True when some part of the outline, corner or edge, is within distance km.
// Distances are along the sphere; a point is near an edge when it is near the
// edge's great circle and inside the lune that holds the edge.
function outlineWithin(outline, latitude, longitude, distance) {
  var phi = latitude * radians
  var lambda = longitude * radians
  var x = Math.cos(phi) * Math.cos(lambda)
  var y = Math.cos(phi) * Math.sin(lambda)
  var z = Math.sin(phi)
  var angle = Math.min(Math.PI, distance / 6371)
  var near = Math.cos(angle)
  var corners = outline.corners
  for (var i = 0; i < corners.length; i += 3) {
    if (x * corners[i] + y * corners[i + 1] + z * corners[i + 2] >= near) return true
  }
  var across = Math.sin(Math.min(Math.PI / 2, angle))
  var edges = outline.edges
  for (var e = 0; e < edges.length; e += 9) {
    var off = x * edges[e] + y * edges[e + 1] + z * edges[e + 2]
    if (off > across || off < -across) continue
    if (x * edges[e + 3] + y * edges[e + 4] + z * edges[e + 5] >= 0
        && x * edges[e + 6] + y * edges[e + 7] + z * edges[e + 8] >= 0) return true
  }
  return false
}

// A bounding box proves nothing: Russia's spans every longitude. Most stations
// are within reach of a corner of their own country, which ends the check early.
function strandedLocation(features, code, latitude, longitude) {
  if (!Array.isArray(features)) return false
  var wanted = String(code || "").toUpperCase()
  latitude = Number(latitude)
  longitude = Number(longitude)
  if (!wanted || !isFinite(latitude) || !isFinite(longitude)) return false

  var outline = countryOutline(features, wanted)
  if (!outline.corners.length) return false

  var cacheKey = wanted + ":" + latitude + ":" + longitude
  if (strandedResults[cacheKey] === undefined) {
    // Lists come and go while the map stays; start again rather than keep
    // every point ever judged.
    if (strandedCount >= strandedLimit) {
      strandedResults = ({})
      strandedCount = 0
    }
    strandedCount += 1
    strandedResults[cacheKey] = !outlineWithin(outline, latitude, longitude, strandedDistance)
      && countryAt(features, latitude, longitude) === null
      && !outlineWithin(countryOutline(features, null), latitude, longitude, strandedShore)
  }
  return strandedResults[cacheKey]
}

// Where a station's dot is drawn: its listed point, or a point inside its
// country when it has none or the listed one is stranded. Null when neither
// is known.
function mapLocation(row, countries) {
  var missing = row.latitude === null || row.longitude === null
  if (missing || (row.locationChecked !== true
      && strandedLocation(countries, row.countryCode, row.latitude, row.longitude))) {
    var estimate = estimatedCountryLocation(countries, row.countryCode, row.uuid)
    if (estimate) return { latitude: estimate.latitude, longitude: estimate.longitude, estimated: true }
    // Keep the listed point when the country has no shape to fall back on.
    if (missing) return null
  }
  return { latitude: row.latitude, longitude: row.longitude, estimated: false }
}

// The point the globe turns to for a station: its dot. Null when it has none.
function focusLocation(row, countries) {
  var spot = mapLocation(row, countries)
  if (!spot) return null
  var latitude = Number(spot.latitude)
  var longitude = Number(spot.longitude)
  if (!isFinite(latitude) || !isFinite(longitude)) return null
  return { latitude: latitude, longitude: longitude }
}

function mergeGeoStations(primary, secondary, countries) {
  var rows = mergeStations(primary, secondary, 5500)
  var output = []
  for (var i = 0; i < rows.length; i++) {
    var row = rows[i]
    var spot = mapLocation(row, countries)
    if (!spot) continue
    if (spot.estimated) {
      var estimated = ({})
      for (var key in row) estimated[key] = row[key]
      estimated.latitude = spot.latitude
      estimated.longitude = spot.longitude
      estimated.estimatedLocation = true
      output.push(estimated)
    } else {
      output.push(row)
    }
    if (output.length >= 5500) break
  }
  return output
}

function combineStations(groups, maximum, replaceDuplicates) {
  var output = []
  var seen = ({})
  var limit = Math.max(1, Number(maximum || 500))

  for (var g = 0; g < groups.length; g++) {
    var rows = Array.isArray(groups[g]) ? groups[g] : []
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i]
      if (!row || !row.uuid) continue
      var key = "$" + row.uuid
      if (seen[key] !== undefined) {
        if (replaceDuplicates && g > 0) output[seen[key]] = row
        continue
      }
      if (output.length >= limit) continue
      seen[key] = output.length
      output.push(row)
    }
  }
  return output
}

function mergeStations(primary, secondary, maximum) {
  return combineStations([primary, secondary], maximum, true)
}

function prioritizeStations(priority, fallback, maximum) {
  return combineStations([priority, fallback], maximum, false)
}

function searchStations(stations, query, maximum, countryNames) {
  var rows = Array.isArray(stations) ? stations : []
  var wanted = String(query || "").trim().toLowerCase()
  if (!wanted) return []
  var resolvedCountry = countryNames && countryNames[wanted]
  var countryCode = typeof resolvedCountry === "string" ? resolvedCountry : ""

  var output = []
  var limit = Math.max(1, Number(maximum || 150))
  for (var i = 0; i < rows.length && output.length < limit; i++) {
    var station = rows[i]
    if (!station) continue
    if (countryCode && String(station.countryCode || "").toUpperCase() === countryCode) {
      output.push(station)
      continue
    }
    var fields = [
      station.name,
      countryCode ? "" : station.country,
      countryCode ? "" : station.countryCode,
      station.state,
      station.language,
      station.tags,
      station.codec
    ]
    for (var fieldIndex = 0; fieldIndex < fields.length; fieldIndex++) {
      if (String(fields[fieldIndex] || "").toLowerCase().indexOf(wanted) < 0) continue
      output.push(station)
      break
    }
  }
  return output
}

function stationsForCountry(stations, code, maximum) {
  var rows = Array.isArray(stations) ? stations : []
  var wanted = String(code || "").toUpperCase()
  if (!wanted) return []

  var output = []
  var limit = Math.max(1, Number(maximum || 150))
  for (var i = 0; i < rows.length && output.length < limit; i++) {
    if (String(rows[i] && rows[i].countryCode || "").toUpperCase() === wanted)
      output.push(rows[i])
  }
  return output
}

function utf8Length(text) {
  var bytes = 0
  for (var i = 0; i < text.length; i++) {
    var code = text.charCodeAt(i)
    if (code <= 0x7f) bytes++
    else if (code <= 0x7ff) bytes += 2
    else if (code >= 0xd800 && code <= 0xdbff
             && i + 1 < text.length
             && text.charCodeAt(i + 1) >= 0xdc00 && text.charCodeAt(i + 1) <= 0xdfff) {
      bytes += 4
      i++
    } else bytes += 3
  }
  return bytes
}

function stationWindow(stations, uuid, maximum) {
  var rows = Array.isArray(stations) ? stations : []
  var index = indexByUuid(rows, uuid)
  if (index < 0) return []

  var limit = Math.min(rows.length, Math.max(1, Number(maximum || 500)))
  while (true) {
    var before = Math.floor((limit - 1) / 2)
    var start = (index - before + rows.length) % rows.length
    var output = []
    for (var i = 0; i < limit; i++) output.push(rows[(start + i) % rows.length])
    if (utf8Length(JSON.stringify(output)) + 1 <= maximumSelectionBytes) return output
    if (limit === 1) return []
    limit = Math.max(1, Math.floor(limit / 2))
  }
}

function compactTags(tags, maximum) {
  var raw = String(tags || "")
  var parts = raw.split(",")
  var output = []
  var limit = Math.max(1, Number(maximum || 2))
  for (var i = 0; i < parts.length && output.length < limit; i++) {
    var part = cleanText(parts[i])
    if (part && output.indexOf(part) === -1) output.push(part)
  }
  return output.join(" · ")
}

// Strip control, zero-width and bidi-control characters, collapse spaces, trim.
function cleanText(value) {
  return String(value === undefined || value === null ? "" : value)
    .replace(/[\u0000-\u001f\u007f-\u009f\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]/g, "")
    .replace(/\s+/g, " ")
    .trim()
}

// Split stream metadata into artist/title. A leading station name is removed
// only when it is the whole title or is followed by a separator, so
// "Rockwell - ..." on a station called "Rock" stays intact.
function trackParts(rawTitle, stationName) {
  var title = cleanText(rawTitle).replace(/^[\s:|\-–—·]+/, "").trim()
  var station = cleanText(stationName)
  if (station && title.toLowerCase().indexOf(station.toLowerCase()) === 0) {
    var rest = title.slice(station.length)
    if (rest === "") title = ""
    else if (/^(\s+[-–—|·:\/]\s+|\s*[:|·]\s*)/.test(rest))
      title = rest.replace(/^[\s:|\-–—·\/]+/, "").trim()
  }
  var split = title.match(/^(.+?)\s+[-–—]\s+(.+)$/)
  return split ? { artist: split[1].trim(), title: split[2].trim() } : { artist: "", title: title }
}

function joinParts(parts) {
  var output = []
  for (var i = 0; i < parts.length; i++) {
    var part = cleanText(parts[i]).replace(/^[·|,\-\s]+|[·|,\-\s]+$/g, "")
    if (part && output.indexOf(part) === -1) output.push(part)
  }
  return output.join(" · ")
}

function stationMeta(station) {
  if (!station) return ""
  return joinParts([station.countryCode, station.codec,
    Number(station.bitrate) > 0 ? Number(station.bitrate) + " kbps" : ""])
}

function stationDetails(station, tagLimit) {
  if (!station) return ""
  var tags = compactTags(station.tags, tagLimit)
  return joinParts([stationMeta(station)].concat(tags ? tags.split(" · ") : []))
}

function indexByUuid(stations, uuid) {
  var rows = Array.isArray(stations) ? stations : []
  for (var i = 0; i < rows.length; i++) if (rows[i].uuid === uuid) return i
  return -1
}
