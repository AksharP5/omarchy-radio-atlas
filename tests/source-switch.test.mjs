import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

const source = fs.readFileSync(new URL("../RadioAtlas.qml", import.meta.url), "utf8")
const functions = source.match(/  function (?:setSource|saveSource|restoreSource|startFetch|cancelPendingFetch|showWorld|setStationList|randomExclusions|applyCountryCache|applyCountryStations|emptyStateText)\([\s\S]*?\n  \}/g).join("\n")
const complete = source.match(/id: fetchProcess[\s\S]*?onExited: function\(exitCode\) \{([\s\S]*?)\n    \}\n  \}/)[1]
const expandComplete = source.match(/id: worldExpandProcess[\s\S]*?onExited: function\(exitCode\) \{([\s\S]*?)\n    \}\n  \}/)[1]
const expandStart = source.match(/id: worldExpandTimer[\s\S]*?onTriggered: \{([\s\S]*?)\n    \}/)[1]
const sourceSaved = source.match(/id: sourceProcess[\s\S]*?onExited: ([^\n]+)/)[1]
assert.match(source, /Key_T\) \{\n\s+root\.setSource\(root\.tvSource \? "radio" : "tv"\)/)
assert.match(source, /"\/omarchy-radio-atlas" \+ \(tvSource \? "\/tv" : ""\) \+ "\/countries"/)
const model = vm.createContext({})
vm.runInContext(fs.readFileSync(new URL("../RadioModel.js", import.meta.url), "utf8"), model)

const radio = index => ({ uuid: `${String(index).padStart(8, "0")}-1111-1111-1111-aaaaaaaaaaaa`,
  name: `Station ${index}`, countryCode: "US" })
const tv = index => ({ kind: "tv", uuid: `TvAAAAAAAAAA${String(index).padStart(2, "0")}`,
  name: `Channel ${index}`, countryCode: "US" })

const ids = rows => Array.from(rows, row => row.uuid)

function session() {
  const requests = []
  const expansions = []
  const saves = []
  const callbacks = []
  const scheduled = []
  const context = vm.createContext({
    RadioModel: model,
    mediaSource: "radio",
    fetchSource: "radio",
    worldExpandSource: "radio",
    sourceRestored: false,
    sourceSavePending: false,
    parkedWorldStations: [],
    opened: true,
    mode: "world",
    worldStationLimit: 5000,
    worldExpansionMisses: 0,
    worldExpandOutput: "",
    worldStations: [radio(1)],
    results: [radio(1)],
    favorites: [],
    recent: [],
    playingStation: null,
    playingStationUuid: "",
    lastRandomUuid: "",
    browsedCountryCode: "",
    countryCacheLoaded: false,
    activeCountryName: "",
    selectedStation: null,
    keyboardSelectionVisible: false,
    fetchPath: "/radio-fetch",
    tvFetchPath: "/radio-tv-fetch",
    statePath: "/radio-state",
    fetchAction: "",
    fetchValue: "",
    pendingFetchAction: "",
    pendingFetchValue: "",
    fetchError: "",
    localError: "",
    fetchOutput: "",
    fetchStderr: "",
    fetching: false,
    randomPlaybackPending: false,
    randomPlayGeneration: "0",
    localStopStatusPending: false,
    playerGeneration() { return "0" },
    searchField: { text: "" },
    searchDebounce: { stop() {} },
    worldExpandTimer: { stop() { this.stopped = true } },
    countryCacheFile: { reload() {} },
    fetchProcess: {
      command: [],
      get running() { return this.active || false },
      set running(value) {
        this.active = value
        if (value) requests.push(Array.from(this.command))
      },
    },
    worldExpandProcess: {
      command: [],
      get running() { return this.active || false },
      set running(value) {
        this.active = value
        if (value) expansions.push(Array.from(this.command))
      },
    },
    sourceProcess: {
      command: [],
      get running() { return this.active || false },
      set running(value) {
        this.active = value
        if (value) saves.push(Array.from(this.command))
      },
    },
    setSelection() {},
    restorePlayingCountry() {},
    scheduleWorldExpansion(delay) { scheduled.push(delay) },
    keyCatcher: { forceActiveFocus() {} },
    console: { warn() {} },
    Qt: { callLater(callback) { callbacks.push(callback) } },
  })
  context.root = context
  for (const [name, get] of Object.entries({
    tvSource: () => context.mediaSource === "tv",
    itemNoun: () => context.mediaSource === "tv" ? "channel" : "station",
    itemNounPlural: () => context.mediaSource === "tv" ? "channels" : "stations",
    sourceService: () => context.mediaSource === "tv" ? "Famelack" : "Radio Browser",
    activeFetchPath: () => context.mediaSource === "tv" ? context.tvFetchPath : context.fetchPath,
    displayStations: () => context.mode === "favorites" ? context.favorites
      : context.mode === "recent" ? context.recent : context.results,
  })) Object.defineProperty(context, name, { get })
  vm.runInContext(`${functions}
    function complete(exitCode) {${complete}}
    function expandComplete(exitCode) {${expandComplete}}
    function expandStart() {${expandStart}}
    function sourceSaved() {${sourceSaved}}`, context)
  return {
    context, requests, expansions, saves, scheduled,
    finish(rows, exitCode = 0) {
      context.fetchProcess.running = false
      context.fetchOutput = JSON.stringify(rows)
      context.complete(exitCode)
      while (callbacks.length) callbacks.shift()()
    },
  }
}

// A world fetch that finishes after the switch must not reach the TV list.
{
  const run = session()
  run.context.startFetch("world", "")
  assert.deepEqual(run.requests, [["/radio-fetch", "world"]])
  run.context.setSource("tv")
  assert.equal(run.context.mediaSource, "tv")
  assert.equal(run.context.mode, "world")
  assert.deepEqual(Array.from(run.context.worldStations), [], "TV starts with its own empty globe")
  assert.equal(run.context.parkedWorldStations.length, 1, "The radio globe is kept for the way back")
  assert.equal(run.requests.length, 1, "The TV world fetch waits for the running fetch")
  assert.equal(run.context.pendingFetchAction, "world")
  assert.deepEqual(run.saves, [["/radio-state", "source", "tv"]])
  run.finish([radio(2), radio(3)])
  assert.deepEqual(Array.from(run.context.worldStations), [], "Radio results must not appear as TV")
  assert.equal(run.context.fetchError, "")
  assert.deepEqual(run.requests[1], ["/radio-tv-fetch", "world"])
  run.finish([tv(1), tv(2)])
  assert.deepEqual(ids(run.context.worldStations), [tv(1).uuid, tv(2).uuid])
  assert.deepEqual(ids(run.context.results), [tv(1).uuid, tv(2).uuid])

  // Switching back restores the radio globe at once and refreshes it.
  run.context.setSource("radio")
  assert.deepEqual(ids(run.context.worldStations), [radio(1).uuid])
  assert.equal(run.context.parkedWorldStations.length, 2)
  assert.deepEqual(run.requests[2], ["/radio-fetch", "world"])
  assert.deepEqual(run.saves.at(-1), ["/radio-state", "source", "tv"],
    "A second save waits for the first to finish")
  assert.equal(run.context.sourceSavePending, true)
  run.context.sourceProcess.running = false
  run.context.sourceSaved()
  assert.deepEqual(run.saves.at(-1), ["/radio-state", "source", "radio"])
  run.context.setSource("radio")
  assert.equal(run.requests.length, 3, "Choosing the shown source again does nothing")
}

// A failed fetch from the other source must not show an error.
{
  const run = session()
  run.context.startFetch("world", "")
  run.context.setSource("tv")
  run.finish([], 1)
  assert.equal(run.context.fetchError, "")
  run.finish([], 1)
  assert.equal(run.context.fetchError, "Famelack is unavailable · Try again shortly")
  assert.equal(run.context.emptyStateText(), run.context.fetchError)
  run.context.fetchError = ""
  assert.equal(run.context.emptyStateText(), "No working channels found")
}

// Background globe expansion is dropped when it belongs to the other source.
{
  const run = session()
  run.context.expandStart()
  assert.deepEqual(run.expansions, [["/radio-fetch", "world-more"]])
  run.context.setSource("tv")
  assert.equal(run.context.worldExpandProcess.running, false)
  run.context.worldExpandOutput = JSON.stringify([radio(4)])
  run.context.expandComplete(0)
  assert.deepEqual(Array.from(run.context.worldStations), [])
  assert.equal(run.context.worldExpansionMisses, 0)
  run.context.expandStart()
  assert.deepEqual(run.expansions[1], ["/radio-tv-fetch", "world-more"])
}

// The saved source applies once, without fetching while the panel is closed.
{
  const run = session()
  run.context.opened = false
  run.context.restoreSource(JSON.stringify({ source: "tv" }))
  assert.equal(run.context.mediaSource, "tv")
  assert.deepEqual(run.requests, [], "Restoring must not fetch before the panel opens")
  assert.deepEqual(run.saves, [], "Restoring must not rewrite the saved source")
  run.context.restoreSource(JSON.stringify({ source: "radio" }))
  assert.equal(run.context.mediaSource, "tv", "Later saved-state reads keep the shown source")

  const chosen = session()
  chosen.context.setSource("tv")
  chosen.context.restoreSource(JSON.stringify({ source: "radio" }))
  assert.equal(chosen.context.mediaSource, "tv", "A choice made before the first read wins")

  for (const raw of ["{", "{}", JSON.stringify({ source: "podcasts" })]) {
    const invalid = session()
    invalid.context.restoreSource(raw)
    assert.equal(invalid.context.mediaSource, "radio")
  }
}

// Random tuning only excludes ids from the source being shown.
{
  const run = session()
  run.context.recent = [radio(5), tv(5), radio(6), tv(6), { uuid: "bad id" }, null]
  run.context.playingStation = tv(7)
  run.context.playingStationUuid = tv(7).uuid
  assert.equal(run.context.randomExclusions(), [radio(5).uuid, radio(6).uuid].join(","))
  run.context.setSource("tv")
  assert.equal(run.context.randomExclusions(), [tv(7).uuid, tv(5).uuid, tv(6).uuid].join(","))
}

// A TV country can list more channels than a radio country cache holds.
{
  const run = session()
  const channels = Array.from({ length: 26 }, (_, index) => tv(index))
  run.context.mode = "country"
  run.context.browsedCountryCode = "US"
  run.context.results = []
  run.context.applyCountryCache(JSON.stringify(channels))
  assert.equal(run.context.countryCacheLoaded, false, "Radio country caches stay limited to 25")
  run.context.mediaSource = "tv"
  run.context.applyCountryCache(JSON.stringify(channels))
  assert.equal(run.context.countryCacheLoaded, true)
  assert.equal(run.context.results.length, 26)
}

console.log("Source switch tests passed")
