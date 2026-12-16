import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

const source = fs.readFileSync(new URL("../RadioAtlas.qml", import.meta.url), "utf8")
const names = ["isYoutubeRow", "setYoutubeResults", "showYoutube", "startYoutube",
  "applyYoutubeRows", "startYoutubeSearch", "playSelected", "playlistScope"]
const functions = names.map(name => {
  const match = source.match(new RegExp("  function " + name + "\\([\\s\\S]*?\\n  \\}"))
  assert.ok(match, name + " is missing from RadioAtlas.qml")
  return match[0]
}).join("\n")
const model = vm.createContext({})
vm.runInContext(fs.readFileSync(new URL("../RadioModel.js", import.meta.url), "utf8"), model)

const videoUuid = id => Buffer.from("yt:" + id, "utf8").toString("hex")
const song = (id, name, extra = {}) => ({
  uuid: videoUuid(id),
  name,
  source: "youtube",
  videoId: id,
  url: "https://www.youtube.com/watch?v=" + id,
  uploader: "Uploader",
  duration: 180,
  ...extra,
})
const names_ = rows => Array.from(rows, row => row.name)

function session() {
  const played = []
  const selections = []
  const commands = []
  const callbacks = []
  const stats = { debounceStops: 0, cancelledFetches: 0, focuses: 0 }
  const process = {
    value: "", output: "", errorOutput: "", command: [], active: false,
    get running() { return this.active },
    set running(value) {
      this.active = value
      if (value) commands.push(Array.from(this.command))
    },
  }
  const context = vm.createContext({
    RadioModel: model,
    mode: "youtube",
    youtubeResults: [],
    youtubeLoading: false,
    youtubeError: "",
    youtubePendingRequest: null,
    youtubeSubmittedQuery: "",
    youtubePath: "/radio-youtube",
    selectedStation: null,
    selectedIndex: -1,
    keyboardSelectionVisible: false,
    searchField: { text: "" },
    keyCatcher: { forceActiveFocus() { stats.focuses += 1 } },
    fetchError: "",
    localError: "",
    activeCountryCode: "",
    activeCountryName: "",
    results: [],
    favorites: [],
    recent: [],
    searchDebounce: { stop() { stats.debounceStops += 1 }, restart() {} },
    cancelPendingFetch() { stats.cancelledFetches += 1 },
    Qt: { callLater(callback) { callbacks.push(callback) } },
    youtubeProcess: process,
    setSelection(index, fromKeyboard) {
      selections.push(index)
      context.keyboardSelectionVisible = fromKeyboard === true
      var stations = context.displayStations
      if (!Array.isArray(stations) || stations.length === 0) {
        context.selectedIndex = -1
        context.selectedStation = null
        return
      }
      context.selectedIndex = Math.max(0, Math.min(stations.length - 1, index))
      context.selectedStation = stations[context.selectedIndex]
    },
    playStation(station, scope, stations) {
      played.push({ station, scope, stations: Array.from(stations || []) })
    },
  })
  Object.defineProperty(context, "displayStations", {
    get() {
      if (context.mode === "youtube") return context.youtubeResults
      if (context.mode === "favorites") return context.favorites
      if (context.mode === "recent") return context.recent
      return context.results
    },
  })
  context.root = context
  vm.runInContext(functions, context)
  const finish = (output, { failure = false, stderr = "" } = {}) => {
    const value = process.value
    process.active = false
    context.applyYoutubeRows(value, failure, output, stderr)
  }
  context.finish = finish
  return {
    context, played, selections, commands, process, callbacks, stats,
    flush() {
      while (callbacks.length) callbacks.shift()()
    },
    finish,
  }
}

// Only YouTube video rows are YouTube rows, even in Favorites and Recent.
{
  const { context } = session()
  assert.equal(context.isYoutubeRow(song("aaaaaaaaaaa", "Song")), true)
  assert.equal(context.isYoutubeRow({ uuid: videoUuid("aaaaaaaaaaa"), name: "Saved" }), true)
  assert.equal(context.isYoutubeRow({ uuid: "custom", name: "Marked", source: "youtube" }), true)
  assert.equal(context.isYoutubeRow({ uuid: "custom", name: "Video", videoId: "aaaaaaaaaaa" }), true)
  assert.equal(context.isYoutubeRow({ uuid: "radio-station-0001", name: "Radio" }), false)
  assert.equal(context.isYoutubeRow({
    uuid: "7974703a4c4d", name: "Old playlist", source: "youtube-playlist",
  }), false)
  assert.equal(context.isYoutubeRow(null), false)
  assert.equal(context.isYoutubeRow({ name: "No uuid" }), false)
}

// The YouTube tab shows the search results it already has and takes focus.
{
  const { context, stats } = session()
  const first = song("aaaaaaaaaaa", "First")
  const second = song("bbbbbbbbbbb", "Second")
  context.youtubeResults = [first, second]
  context.setSelection(1, true)
  context.mode = "world"
  context.searchField.text = "old query"
  context.fetchError = "fetch failed"
  context.localError = "local failed"
  context.activeCountryCode = "US"
  context.activeCountryName = "United States"
  context.youtubeError = "old error"
  context.showYoutube()
  assert.equal(context.mode, "youtube")
  assert.equal(context.searchField.text, "")
  assert.equal(context.fetchError, "")
  assert.equal(context.localError, "")
  assert.equal(context.activeCountryCode, "")
  assert.equal(context.activeCountryName, "")
  assert.equal(context.youtubeError, "")
  assert.equal(context.selectedStation.uuid, second.uuid)
  assert.equal(context.selectedIndex, 1)
  assert.equal(context.keyboardSelectionVisible, true)
  assert.equal(stats.debounceStops, 1)
  assert.equal(stats.cancelledFetches, 1)
  assert.equal(stats.focuses, 1)

  context.selectedStation = { uuid: "missing", name: "Missing" }
  context.showYoutube()
  assert.equal(context.selectedStation.uuid, first.uuid)
  assert.equal(context.selectedIndex, 0)
}

// Submitting a query clears the old list and asks for one anonymous search.
{
  const { context, commands, process } = session()
  const first = song("aaaaaaaaaaa", "First")
  context.youtubeResults = [first]
  context.setSelection(0)
  context.youtubeSubmittedQuery = "old"
  context.youtubeError = "old error"
  context.youtubeLoading = true

  context.startYoutubeSearch("   ")
  assert.equal(context.youtubeSubmittedQuery, "")
  assert.equal(context.youtubeError, "")
  assert.equal(context.youtubeLoading, false)
  assert.deepEqual(Array.from(context.youtubeResults), [])
  assert.equal(context.selectedStation, null)
  assert.equal(commands.length, 0)

  context.startYoutubeSearch("  fado & co  ")
  assert.equal(context.searchField.text, "fado & co")
  assert.equal(context.youtubeSubmittedQuery, "fado & co")
  assert.equal(context.youtubeError, "")
  assert.equal(context.youtubeLoading, true)
  assert.deepEqual(Array.from(context.youtubeResults), [])
  assert.equal(context.selectedStation, null)
  assert.equal(process.value, "fado & co")
  assert.deepEqual(commands.at(-1), ["/radio-youtube", "search", "fado & co"])
}

// Results replace the list while preserving a selected track, then play directly.
{
  const { context, played } = session()
  const one = song("aaaaaaaaaaa", "One")
  const two = song("bbbbbbbbbbb", "Two")
  context.startYoutubeSearch("fado")
  context.finish(JSON.stringify([one, two]))
  assert.equal(context.youtubeLoading, false)
  assert.deepEqual(names_(context.youtubeResults), ["One", "Two"])
  assert.equal(context.selectedStation.uuid, one.uuid)
  assert.equal(context.selectedIndex, 0)

  context.setSelection(1, true)
  context.finish(JSON.stringify([two, one]))
  assert.equal(context.selectedStation.uuid, two.uuid)
  assert.equal(context.selectedIndex, 0)
  assert.equal(context.keyboardSelectionVisible, true)

  context.playSelected()
  assert.equal(played.length, 1)
  assert.equal(played[0].station.uuid, two.uuid)
  assert.equal(played[0].scope, "results")
  assert.deepEqual(names_(played[0].stations), ["Two", "One"])
}

// Favorites and Recent keep their own queue scopes for mixed radio/YouTube rows.
{
  const { context, played } = session()
  const track = song("aaaaaaaaaaa", "Saved track")
  for (const [mode, scope] of [
    ["youtube", "results"], ["favorites", "favorites"], ["recent", "recent"],
    ["world", "world"], ["country", "results"], ["search", "results"],
  ]) {
    context.mode = mode
    assert.equal(context.playlistScope(), scope)
  }
  context.mode = "favorites"
  context.favorites = [track]
  context.setSelection(0, true)
  context.playSelected()
  assert.equal(played.at(-1).station.uuid, track.uuid)
  assert.equal(played.at(-1).scope, "favorites")
}

// A newer query queues behind the running search; stale rows never replace it.
{
  const { context, commands, process, flush } = session()
  const first = song("aaaaaaaaaaa", "First query")
  const third = song("ccccccccccc", "Third query")
  context.startYoutubeSearch("first")
  assert.equal(commands.length, 1)
  context.startYoutubeSearch("second")
  assert.equal(context.youtubePendingRequest, "second")
  assert.equal(context.youtubeLoading, true)
  assert.equal(commands.length, 1)
  context.startYoutubeSearch("third")
  assert.equal(context.youtubePendingRequest, "third")

  context.finish(JSON.stringify([first]))
  assert.deepEqual(Array.from(context.youtubeResults), [],
    "A stale response must not fill the list under a newer query")
  assert.equal(context.youtubeError, "")
  assert.equal(context.youtubeLoading, true)
  assert.equal(commands.length, 1)
  flush()
  assert.equal(commands.length, 2)
  assert.deepEqual(commands.at(-1), ["/radio-youtube", "search", "third"])
  assert.equal(process.value, "third")

  context.finish(JSON.stringify([third]))
  assert.deepEqual(names_(context.youtubeResults), ["Third query"])
  assert.equal(context.youtubeLoading, false)
  assert.equal(context.youtubePendingRequest, null)
}

// Re-submitting the running query cancels a superseded request behind it.
{
  const { context, commands, flush } = session()
  const first = song("aaaaaaaaaaa", "First query")
  context.startYoutubeSearch("first")
  context.startYoutubeSearch("second")
  context.startYoutubeSearch("first")
  assert.equal(context.youtubePendingRequest, null)
  context.finish(JSON.stringify([first]))
  assert.deepEqual(names_(context.youtubeResults), ["First query"])
  assert.equal(context.youtubeLoading, false)
  flush()
  assert.equal(commands.length, 1)
}

// Stale failures stay silent while the queued query still runs.
{
  const { context, commands, flush } = session()
  const second = song("bbbbbbbbbbb", "Second")
  context.startYoutubeSearch("first")
  context.startYoutubeSearch("second")
  context.finish("", { failure: true, stderr: "radio-youtube: stale failure" })
  assert.equal(context.youtubeError, "")
  assert.equal(context.youtubeLoading, true)
  flush()
  assert.equal(commands.length, 2)
  assert.equal(commands.at(-1)[2], "second")
  context.finish(JSON.stringify([second]))
  assert.deepEqual(names_(context.youtubeResults), ["Second"])
  assert.equal(context.youtubeLoading, false)
}

// Failures report only the final diagnostic line, bounded and cleaned.
{
  const { context } = session()
  context.startYoutubeSearch("fado")
  context.finish("", {
    failure: true,
    stderr: "WARNING: ignored\nradio-youtube: Sign in to confirm\u0000 you're not a bot\n",
  })
  assert.equal(context.youtubeError, "Sign in to confirm you're not a bot")
  assert.equal(context.youtubeLoading, false)
  assert.deepEqual(Array.from(context.youtubeResults), [])

  context.startYoutubeSearch("fado")
  context.finish("", { failure: true, stderr: "radio-youtube: nope" })
  assert.equal(context.youtubeError, "nope")

  context.startYoutubeSearch("fado")
  context.finish("", { failure: true, stderr: " \n\t " })
  assert.equal(context.youtubeError, "YouTube is unavailable. Try again shortly.")

  context.startYoutubeSearch("fado")
  context.finish("not json")
  assert.equal(context.youtubeError, "YouTube is unavailable. Try again shortly.")
  assert.equal(context.youtubeLoading, false)
}

// Malformed rows are dropped and the list remains bounded.
{
  const { context } = session()
  const valid = song("aaaaaaaaaaa", "Valid")
  context.startYoutubeSearch("fado")
  const rows = [
    null,
    "not a row",
    { name: "Missing uuid" },
    { uuid: 42, name: "Number uuid" },
    { uuid: "x" },
    { uuid: "u".repeat(161), name: "Long uuid" },
    { uuid: "fine", name: "n".repeat(161) },
    valid,
  ]
  context.finish(JSON.stringify(rows))
  assert.deepEqual(Array.from(context.youtubeResults, row => [row.uuid, row.name]),
    [[valid.uuid, valid.name]])

  const many = Array.from({ length: 510 }, (_, index) => ({
    uuid: "row-" + index, name: "Row " + index, source: "youtube",
  }))
  context.startYoutubeSearch("many")
  context.finish(JSON.stringify(many))
  assert.equal(context.youtubeResults.length, 500)
  assert.equal(context.youtubeResults[0].uuid, "row-0")
  assert.equal(context.youtubeResults[499].uuid, "row-499")
}

// A background search fills the YouTube results without changing another view.
{
  const { context } = session()
  const radio = { uuid: "radio-station-0001", name: "Radio" }
  const track = song("aaaaaaaaaaa", "Track")
  context.mode = "world"
  context.results = [radio]
  context.setSelection(0, true)
  context.youtubeSubmittedQuery = "fado"
  context.startYoutube("fado")
  context.finish(JSON.stringify([track]))
  assert.deepEqual(Array.from(context.youtubeResults, row => row.uuid), [track.uuid])
  assert.equal(context.selectedStation.uuid, radio.uuid)
  assert.equal(context.selectedIndex, 0)
  assert.equal(context.youtubeLoading, false)
  assert.equal(context.youtubeError, "")
}

console.log("YouTube flow tests passed")
