import QtQuick 6.5
import QtTest
import "../.." as Atlas

TestCase {
  id: testCase
  name: "Globe"
  when: windowShown
  width: 800
  height: 600
  visible: true

  Atlas.Globe {
    id: globe
    width: 800
    height: 600
  }

  SignalSpy {
    id: selectionChanges
    target: globe
    signalName: "selectedStationUuidChanged"
  }

  SignalSpy {
    id: activations
    target: globe
    signalName: "stationActivated"
  }

  Component {
    id: countedGlobe
    Atlas.Globe {
      width: 800
      height: 600
      property var colorConversions: ({ count: 0 })
      function withAlpha(color, alpha) {
        colorConversions.count += 1
        return Qt.rgba(color.r, color.g, color.b, alpha)
      }
    }
  }

  Canvas {
    id: markerCanvas
    width: 800
    height: 600
    visible: false
    property bool reference: false
    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      if (reference) testCase.paintReferenceMarkers(ctx)
      else globe.paintSignals(ctx)
    }
  }

  function init() {
    globe.stopZoomAnimation()
    globe.stopKineticRotation(true)
    markerCanvas.visible = false
    globe.centreLatitude = 0
    globe.centreLongitude = 0
    globe.globeScale = 1
    globe.stations = []
    globe.selectedStation = null
    globe.highlightedStation = null
    globe.signalColor = "#d9dee3"
    globe.accentColor = "#ff8a3d"
    selectionChanges.clear()
    activations.clear()
  }

  function cleanup() {
    globe.stopZoomAnimation()
    globe.stopKineticRotation(true)
  }

  function test_dragRotatesWithoutActivatingStation() {
    globe.stations = [{ uuid: "centre", latitude: 0, longitude: 0 }]
    waitForRendering(globe)
    mouseMove(globe, 400, 300, 20)
    mouseDrag(globe, 400, 300, 75, 20, Qt.LeftButton, Qt.NoModifier, 20)
    verify(globe.centreLongitude < 0)
    verify(globe.centreLatitude > 0)
    compare(activations.count, 0)
  }

  function test_kineticRotationMovesAndHighlightsLanding() {
    globe.stations = [{ uuid: "landing", latitude: 0, longitude: 0 }]
    waitForRendering(globe)
    verify(globe.startKineticRotation(150, 0))
    tryVerify(function() {
      if (globe.highlightedStation) return true
      // A stalled frame cancels motion without a landing. Retry that launch.
      if (globe.kineticVelocityX === 0) globe.startKineticRotation(150, 0)
      return false
    })
    verify(globe.centreLongitude < 0)
    compare(globe.centreLatitude, 0)
    compare(globe.kineticVelocityX, 0)
    compare(globe.kineticVelocityY, 0)
    compare(globe.highlightedStation.uuid, "landing")
    compare(activations.count, 0)
  }

  function test_statusUpdatePreservesLandingHighlight() {
    globe.selectedStation = { uuid: "playing", name: "Radio", latitude: 0, longitude: 0 }
    globe.highlightedStation = { uuid: "landing", latitude: 0, longitude: 5 }
    selectionChanges.clear()

    globe.selectedStation = { uuid: "playing", name: "Updated metadata", latitude: 0, longitude: 0 }
    compare(selectionChanges.count, 0)
    compare(globe.highlightedStation.uuid, "landing")

    globe.selectedStation = { uuid: "different", latitude: 0, longitude: 10 }
    compare(selectionChanges.count, 1)
    compare(globe.highlightedStation, null)
  }

  function test_themeChangeRepaintsWithoutInteraction() {
    globe.backgroundColor = "#000000"
    tryVerify(function() { return Qt.colorEqual(grabImage(globe).pixel(2, 2), "#000000") })
    globe.backgroundColor = "#ffffff"
    tryVerify(function() { return Qt.colorEqual(grabImage(globe).pixel(2, 2), "#ffffff") })
  }

  function test_hoverTracksStationsUnderStationaryPointer() {
    globe.stations = [
      { uuid: "first", name: "First", latitude: 0, longitude: 0 },
      { uuid: "second", name: "Second", latitude: 0, longitude: 90 }
    ]
    waitForRendering(globe)
    mouseMove(globe, 400, 300, 20)
    tryVerify(function() { return globe.hoveredStation && globe.hoveredStation.uuid === "first" })

    globe.focusCoordinate(0, 90)
    tryVerify(function() { return globe.hoveredStation && globe.hoveredStation.uuid === "second" },
      5000, "Hover text must follow the station now under the pointer")
    compare(globe.stationUnderPointer(400, 300).uuid, "second")

    globe.stations = [{ uuid: "replacement", name: "Replacement", latitude: 0, longitude: 90 }]
    tryVerify(function() { return globe.hoveredStation && globe.hoveredStation.uuid === "replacement" },
      5000, "Refreshed markers must refresh hover text")
    globe.stations = []
    tryCompare(globe, "hoveredStation", null)

    globe.stations = [{ uuid: "arriving", name: "Arriving", latitude: 0, longitude: 90 }]
    tryVerify(function() { return globe.hoveredStation && globe.hoveredStation.uuid === "arriving" },
      5000, "New markers must be found without moving the pointer")

    mouseMove(globe, -10, -10, 20)
    tryCompare(globe, "hoveredStation", null)
    globe.stations = [{ uuid: "outside", name: "Outside", latitude: 0, longitude: 90 }]
    waitForRendering(globe)
    compare(globe.hoveredStation, null, "Repainting must preserve a pointer exit")
  }

  function test_offscreenMarkersAreSkippedButEdgeMarkersRemainClickable() {
    globe.globeScale = 3
    var edgeLongitude = Math.asin((-6 - globe.width / 2) / globe.radius()) * 180 / Math.PI
    var edge = { uuid: "edge", latitude: 0, longitude: edgeLongitude }
    globe.stations = [
      { uuid: "centre", latitude: 0, longitude: 0 },
      { uuid: "offscreen", latitude: 0, longitude: 60 },
      { uuid: "back", latitude: 0, longitude: 180 },
      edge
    ]
    globe.selectedStation = edge
    var arcs = []
    var context = {
      beginPath: function() {},
      save: function() {},
      restore: function() {},
      clip: function() {},
      arc: function(x, y, radius) { arcs.push({ x: x, y: y, radius: radius }) },
      fill: function() {},
      stroke: function() {}
    }
    globe.paintSignals(context)
    compare(arcs.length, 4, "clip circle plus the two visible station fills and the selected ring")
    compare(arcs[0].radius, globe.radius() - 0.5)
    compare(arcs[3].radius, 8.5)
    compare(globe.stationUnderPointer(0, globe.height / 2).uuid, "edge")
    compare(globe.stationUnderPointer(globe.width / 2, globe.height / 2).uuid, "centre")

    globe.centreLongitude = 180
    globe.paintSignals(context)
    compare(globe.stationUnderPointer(globe.width / 2, globe.height / 2).uuid, "back")
  }

  function test_selectedMarkerRingStaysInsideTheSphere() {
    globe.globeScale = 1
    globe.centreLatitude = 0
    globe.centreLongitude = 0
    globe.stations = [{ uuid: "limb", latitude: 0, longitude: 89 }]
    globe.selectedStation = globe.stations[0]
    waitForRendering(globe)
    var image = grabImage(globe)
    var centreX = globe.width / 2
    var centreY = Math.round(globe.height / 2)
    var x = Math.round(centreX + globe.radius() + 6)
    verify(x < globe.width)
    verify(Qt.colorEqual(image.pixel(x, centreY), globe.backgroundColor),
      "selection ring leaked to " + image.pixel(x, centreY))
    var station = globe.preparedStations[0]
    verify(station.visible)
    verify(!Qt.colorEqual(image.pixel(Math.round(station.screenX), Math.round(station.screenY)),
      globe.backgroundColor))
  }

  function test_activeCountryOutlineStaysInsideTheSphere() {
    globe.stations = []
    globe.selectedStation = null
    globe.globeScale = 1
    globe.centreLatitude = 0
    globe.centreLongitude = 0
    // A border that zigzags across the left limb, like a jagged inland border seen edge-on.
    var ring = [[-70, -20]]
    for (var latitude = -20; latitude <= 20; latitude += 2)
      ring.push([latitude % 4 === 0 ? -89.4 : -90.6, latitude])
    ring.push([-70, 20], [-70, -20])
    globe.countries = [{ properties: { code: "LM" }, geometry: { type: "Polygon", coordinates: [ring] } }]
    globe.activeCountryCode = "LM"
    wait(100)
    var image = grabImage(globe)
    var edge = globe.width / 2 - globe.radius()
    var leaks = []
    for (var y = globe.height / 2 - 120; y <= globe.height / 2 + 120; y += 2) {
      for (var offset = 1; offset <= 3; offset++) {
        // The grey sphere outline antialiases here; only the orange accent is a leak.
        var colour = image.pixel(Math.round(edge - offset), Math.round(y))
        if (colour.r - colour.b > 0.04) leaks.push(offset + "px at y=" + y)
      }
    }
    globe.activeCountryCode = ""
    compare(leaks.join(", "), "", "the active outline must not spill past the limb")
  }

  function test_zoomControls() {
    globe.globeScale = 1
    verify(globe.canZoomIn)
    verify(globe.canZoomOut)

    globe.zoomIn(2)
    tryCompare(globe, "globeScale", 2)
    verify(globe.canZoomIn)
    verify(globe.canZoomOut)

    globe.zoomOut(2)
    tryCompare(globe, "globeScale", 1)

    globe.stopZoomAnimation()
    globe.globeScale = globe.maximumScale
    verify(!globe.canZoomIn)
    verify(globe.canZoomOut)
    globe.zoomIn(2)
    compare(globe.globeScale, globe.maximumScale)

    globe.globeScale = globe.minimumScale
    verify(globe.canZoomIn)
    verify(!globe.canZoomOut)
    globe.zoomOut(2)
    compare(globe.globeScale, globe.minimumScale)
  }

  function test_signalClickStopsButtonZoom() {
    globe.stations = [{ uuid: "clicked", latitude: 0, longitude: 48 }]
    waitForRendering(globe)
    globe.zoomIn()
    wait(30)
    globe.paintSignals({
      beginPath: function() {}, save: function() {}, restore: function() {},
      clip: function() {}, arc: function() {},
      fill: function() {}, stroke: function() {}
    })
    var point = globe.preparedStations[0]
    verify(point.visible)
    var x = point.screenX
    var y = point.screenY
    mousePress(globe, x, y, Qt.LeftButton, Qt.NoModifier, 0)
    var pressedScale = globe.globeScale
    wait(250)
    compare(globe.globeScale, pressedScale, "Zoom must stop when the pointer presses the map")
    mouseRelease(globe, x, y, Qt.LeftButton, Qt.NoModifier, 0)
    compare(activations.count, 1, "The pressed signal must remain under the pointer")
    compare(activations.signalArguments[0][0].uuid, "clicked")
  }

  function test_markerColorsAreConvertedOncePerPaint() {
    var item = createTemporaryObject(countedGlobe, testCase)
    verify(item)
    var rows = []
    for (var i = 0; i < 5000; i++)
      rows.push({ uuid: "station-" + i, latitude: 0, longitude: 0 })
    item.stations = rows
    item.selectedStation = rows[1]
    item.highlightedStation = rows[3]
    item.colorConversions.count = 0
    var fills = 0
    var brushChanges = 0
    var context = {
      beginPath: function() {},
      save: function() {},
      restore: function() {},
      clip: function() {},
      arc: function() {},
      fill: function() { fills += 1 },
      stroke: function() {}
    }
    Object.defineProperty(context, "fillStyle", {
      set: function(value) { brushChanges++ }
    })
    item.paintSignals(context)
    compare(fills, 5000)
    compare(item.colorConversions.count, 3)
    compare(brushChanges, 5)
    compare(context.globalAlpha, 1)
  }

  function test_countryDrawingStylesAreReused() {
    var item = createTemporaryObject(countedGlobe, testCase)
    var countries = []
    for (var i = 0; i < 100; i++) countries.push({
      properties: { code: String.fromCharCode(65 + Math.floor(i / 26)) + String.fromCharCode(65 + i % 26) },
      geometry: { type: "Polygon", coordinates: [[[-3, -3], [3, -3], [3, 3], [-3, 3], [-3, -3]]] }
    })
    item.countries = countries
    item.centreLatitude = 0
    item.centreLongitude = 0
    item.activeCountryCode = "BA"
    var styleChanges = 0
    var fillColor = null
    var fills = []
    var saved = []
    var context = {
      beginPath: function() {}, moveTo: function() {}, lineTo: function() {}, closePath: function() {},
      arc: function() {}, clip: function() {},
      save: function() { saved.push(fillColor) }, restore: function() { fillColor = saved.pop() },
      fill: function() { fills.push(fillColor) }, stroke: function() {}
    }
    for (var style of ["fillStyle", "strokeStyle", "lineWidth"])
      Object.defineProperty(context, style, {
        set: style === "fillStyle" ? function(value) { styleChanges++; fillColor = value }
          : function(value) { styleChanges++ }
      })
    item.paintCountries(context, 400, 300, item.radius())
    compare(fills.length, 100)
    compare(styleChanges, 6, "land styles are set once and restored after the active country")
    verify(Qt.colorEqual(fills[0], item.withAlpha(item.landColor, 0.9)))
    verify(Qt.colorEqual(fills[26], item.withAlpha(item.accentColor, 0.38)))
    verify(Qt.colorEqual(fills[27], item.withAlpha(item.landColor, 0.9)))
  }

  function countFilledCountries(item) {
    var fills = 0
    var context = {
      beginPath: function() {}, moveTo: function() {}, lineTo: function() {}, closePath: function() {},
      arc: function() {}, clip: function() {}, save: function() {}, restore: function() {},
      fill: function() { fills++ }, stroke: function() {}
    }
    for (var style of ["fillStyle", "strokeStyle", "lineWidth"])
      Object.defineProperty(context, style, { set: function(value) {} })
    item.paintCountries(context, item.width / 2, item.height / 2, item.radius())
    return fills
  }

  function squareCountry(code, longitude, latitude) {
    return {
      properties: { code: code },
      geometry: { type: "Polygon", coordinates: [[
        [longitude - 3, latitude - 3], [longitude + 3, latitude - 3],
        [longitude + 3, latitude + 3], [longitude - 3, latitude + 3], [longitude - 3, latitude - 3]
      ]] }
    }
  }

  function test_liftedExclavesAreDrawnAfterEveryCountry() {
    var item = createTemporaryObject(countedGlobe, testCase)
    var first = squareCountry("AA", 0, 0)
    var exclave = squareCountry("AA", 20, 0).geometry.coordinates
    first.geometry = { type: "MultiPolygon", coordinates: [first.geometry.coordinates, exclave] }
    first.properties.lifted = [1]
    item.countries = [first, squareCountry("BB", 20, 0)]
    compare(item.preparedDetailed.map(function(country) { return country.code + country.rings.length }).join(),
      "AA1,BB1,AA1", "the exclave inside BB is drawn after it")
    compare(item.preparedDetailed[2].rings[0].world, item.prepareCoordinates(exclave[0], false))

    // A click lands on what is drawn on top.
    var clicked = []
    item.countryActivated.connect(function(code) { clicked.push(code) })
    item.globeScale = 2
    item.centreLatitude = 0
    item.centreLongitude = 20
    item.activateAt(item.width / 2, item.height / 2)
    item.centreLongitude = 0
    item.activateAt(item.width / 2, item.height / 2)
    compare(clicked.join(), "AA,AA", "the exclave, then the country itself")
    first.properties.lifted = []
    item.countries = [first, squareCountry("BB", 20, 0)]
    item.centreLongitude = 20
    item.activateAt(item.width / 2, item.height / 2)
    compare(clicked.join(), "AA,AA,BB", "unlifted, the exclave is under BB")
  }

  function test_hiddenAndOffCanvasCountriesAreNotDrawn() {
    var item = createTemporaryObject(countedGlobe, testCase)
    item.countries = [
      squareCountry("AA", 0, 0),      // facing the view
      squareCountry("BB", 180, 0),    // far side
      squareCountry("CC", 90, 0),     // crosses the limb
      squareCountry("DD", 0, 60),     // near side, on the canvas at world zoom
      squareCountry("EE", 40, 0)      // near side, off the canvas when zoomed in
    ]
    item.centreLatitude = 0
    item.centreLongitude = 0
    item.globeScale = 1
    compare(countFilledCountries(item), 4, "world zoom skips only the far side")
    item.globeScale = 12
    compare(countFilledCountries(item), 2, "a deep zoom draws what is on the canvas and what may cross the limb")
    item.globeScale = 1
    item.centreLongitude = 180
    compare(countFilledCountries(item), 2, "the far side comes into view when rotated")
    item.activeCountryCode = "BB"
    item.centreLongitude = 0
    compare(countFilledCountries(item), 4, "an active country on the far side is skipped like any other")
  }

  function regionCountry(code, name, halfSize, detailPoints) {
    var ring = []
    for (var i = 0; i < detailPoints; i++) {
      var angle = Math.PI * 2 * i / detailPoints
      ring.push([halfSize * Math.cos(angle), halfSize * Math.sin(angle)])
    }
    ring.push(ring[0])
    return { properties: { code: code, name: name }, geometry: { type: "Polygon", coordinates: [ring] } }
  }

  function test_zoomSelectsTheMatchingMap() {
    var item = createTemporaryObject(countedGlobe, testCase)
    item.countries = [regionCountry("DD", "Detailed", 5, 40)]
    item.worldCountries = [regionCountry("WW", "World", 8, 6)]
    item.centreLatitude = 0
    item.centreLongitude = 0
    var detailedPoints = item.preparedDetailed[0].rings[0].world.length
    var worldPoints = item.preparedWorld[0].rings[0].world.length
    verify(detailedPoints > worldPoints)

    item.globeScale = 1
    compare(item.detailActive, false)
    compare(item.preparedCountries[0].rings[0].world.length, worldPoints, "world zoom draws the world map")
    item.globeScale = 1.79
    compare(item.detailActive, false)
    item.globeScale = 1.8
    compare(item.detailActive, true)
    compare(item.preparedCountries[0].rings[0].world.length, detailedPoints, "a close zoom draws the detailed map")
    item.globeScale = 1.7
    compare(item.detailActive, true, "the detailed map stays until the zoom drops below the exit limit")
    item.globeScale = 1.5
    compare(item.detailActive, false)
    compare(item.preparedCountries[0].rings[0].world.length, worldPoints)
  }

  function test_countryClicksUseTheMapThatIsDrawn() {
    var item = createTemporaryObject(countedGlobe, testCase)
    item.countries = [regionCountry("DD", "Detailed", 5, 40)]
    item.worldCountries = [regionCountry("WW", "World", 8, 6)]
    item.centreLatitude = 0
    item.centreLongitude = 0
    var clicked = []
    item.countryActivated.connect(function(code, name) { clicked.push(code + ":" + name) })

    item.globeScale = 1
    item.activateAt(item.width / 2, item.height / 2)
    item.globeScale = 2
    item.activateAt(item.width / 2, item.height / 2)
    compare(clicked.join(","), "WW:World,DD:Detailed")

    // Beyond the detailed outline but inside the world one, only the world map answers.
    item.globeScale = 1
    item.activateAt(item.width / 2 + item.radius() * Math.sin(7 * Math.PI / 180), item.height / 2)
    item.globeScale = 2
    item.activateAt(item.width / 2 + item.radius() * Math.sin(7 * Math.PI / 180), item.height / 2)
    compare(clicked.join(","), "WW:World,DD:Detailed,WW:World")
  }

  function test_detailedMapIsAlwaysUsedWithoutAWorldMap() {
    var item = createTemporaryObject(countedGlobe, testCase)
    item.countries = [regionCountry("DD", "Detailed", 5, 40)]
    item.globeScale = 1
    compare(item.detailActive, true)
    compare(item.preparedCountries, item.preparedDetailed)
    compare(item.hitCountries, item.countries)
    item.worldCountries = [regionCountry("WW", "World", 8, 6)]
    compare(item.detailActive, false, "the world map takes over at world zoom once it loads")
    item.worldCountries = []
    compare(item.detailActive, true)
    compare(item.preparedCountries, item.preparedDetailed)
  }

  // Keep the original per-marker brush-alpha path as a pixel reference.
  function paintReferenceMarkers(ctx) {
    for (var i = 0; i < globe.preparedStations.length; i++) {
      var row = globe.preparedStations[i]
      if (!row.visible) continue
      var selected = globe.selectedStation && row.station.uuid === globe.selectedStation.uuid
      var highlighted = globe.highlightedStation
        && row.station.uuid === globe.highlightedStation.uuid && !selected
      ctx.beginPath()
      ctx.arc(row.screenX, row.screenY,
        selected ? 4.2 : (highlighted ? 3.7 : 1.7 + row.depth * 1.25), 0, Math.PI * 2)
      ctx.fillStyle = selected || highlighted
        ? globe.accentColor : globe.withAlpha(globe.signalColor, 0.42 + row.depth * 0.48)
      ctx.fill()
      if (selected || highlighted) {
        ctx.beginPath()
        ctx.arc(row.screenX, row.screenY, selected ? 8.5 : 7.5, 0, Math.PI * 2)
        ctx.strokeStyle = globe.withAlpha(globe.accentColor, selected ? 0.72 : 0.92)
        ctx.lineWidth = selected ? 1.2 : 1.4
        ctx.stroke()
      }
    }
  }

  function test_markerOpacityMatchesReference_data() {
    return [
      { tag: "opaque", signal: "#d9dee3", accent: "#ff8a3d" },
      { tag: "translucent", signal: "#40d9dee3", accent: "#80ff8a3d" }
    ]
  }

  function test_markerOpacityMatchesReference(data) {
    // Ordinary markers surround both active styles, including overlaps.
    globe.stations = [
      { uuid: "ordinary", latitude: 0, longitude: -10 },
      { uuid: "selected", latitude: 0, longitude: -5 },
      { uuid: "overlap", latitude: 0, longitude: -5 },
      { uuid: "highlighted", latitude: 0, longitude: 5 },
      { uuid: "last", latitude: 0, longitude: 5.4 }
    ]
    globe.selectedStation = globe.stations[1]
    globe.highlightedStation = globe.stations[3]
    globe.signalColor = data.signal
    globe.accentColor = data.accent
    markerCanvas.reference = false
    markerCanvas.visible = true
    markerCanvas.requestPaint()
    waitForRendering(markerCanvas)
    var actual = grabImage(markerCanvas)
    markerCanvas.reference = true
    markerCanvas.requestPaint()
    waitForRendering(markerCanvas)
    var expected = grabImage(markerCanvas)
    verify(actual.alpha(377, 300) > 0)
    for (var y = 288; y <= 312; y++) {
      for (var x = 345; x <= 438; x++) {
        // Compare premultiplied colors: nearly transparent antialiased pixels
        // amplify rounding when converted back to straight RGB.
        var actualAlpha = actual.alpha(x, y) / 255
        var expectedAlpha = expected.alpha(x, y) / 255
        verify(Math.abs(actual.alpha(x, y) - expected.alpha(x, y)) <= 3)
        verify(Math.abs(actual.red(x, y) * actualAlpha
          - expected.red(x, y) * expectedAlpha) <= 3)
        verify(Math.abs(actual.green(x, y) * actualAlpha
          - expected.green(x, y) * expectedAlpha) <= 3)
        verify(Math.abs(actual.blue(x, y) * actualAlpha
          - expected.blue(x, y) * expectedAlpha) <= 3)
      }
    }
  }
}
