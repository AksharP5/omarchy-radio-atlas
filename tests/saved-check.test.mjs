import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

const source = fs.readFileSync(new URL("../RadioAtlas.qml", import.meta.url), "utf8")
const functions = source.match(/  function (?:checkSavedStations|startSavedCheck|applyLocalState|openWindow)\([\s\S]*?\n  \}/g).join("\n")
const stateExited = source.match(/id: stateProcess[\s\S]*?onExited: function\(exitCode\) \{([\s\S]*?)\n    \}\n  \}/)[1]
const checkExited = source.match(/id: downCheckProcess[\s\S]*?onExited: function\(exitCode\) \{([\s\S]*?)\n    \}\n  \}/)[1]
const model = vm.createContext({})
vm.runInContext(fs.readFileSync(new URL("../RadioModel.js", import.meta.url), "utf8"), model)

const range = (from, count) => Array.from({ length: count },
  (_, index) => ({ uuid: String(from + index).padStart(8, "0") + "-1234-1234-1234-123456789abc" }))

function session({ favorites = [], recent = [], loaded = true } = {}) {
  const callbacks = []
  const lookups = []
  const context = vm.createContext({
    RadioModel: model, mode: "world", fetchPath: "/radio-fetch", localError: "",
    favorites: loaded ? favorites : [], recent: loaded ? recent : [],
    savedStationsLoaded: loaded, savedCheckWaiting: false, savedCheckQueue: [],
    savedDown: {}, downCheckOutput: "", output: "",
    pendingFavoriteRequests: [], localReloadPending: false,
    refreshLocalSelection() {},
    get savedMode() { return this.mode === "favorites" || this.mode === "recent" },
    panel: { visible: true }, worldStations: [{}], keyCatcher: { forceActiveFocus() {} },
    loadState() {}, showWorld() {}, tuneRandom() {}, scheduleWorldExpansion() {},
    stateProcess: { action: "get" },
    downCheckProcess: {
      command: [],
      get running() { return this.active || false },
      set running(value) {
        this.active = value
        if (value) lookups.push(this.command[2].split(","))
      },
    },
    Qt: { callLater(callback) { callbacks.push(callback) } },
  })
  context.root = context
  vm.runInContext(`${functions}
    function checked(exitCode) {${checkExited}}
    function stateLoaded(exitCode) {${stateExited}}`, context)
  return {
    context, lookups,
    open(mode) { context.mode = mode; context.checkSavedStations() },
    load() {
      context.output = JSON.stringify({ favorites, recent })
      context.stateLoaded(0)
    },
    finish(rows, exitCode = 0) {
      context.downCheckProcess.running = false
      context.downCheckOutput = JSON.stringify(rows)
      context.checked(exitCode)
      while (callbacks.length) callbacks.shift()()
    },
    down() { return Object.keys(context.savedDown).sort() },
  }
}
const ids = stations => stations.map(row => row.uuid)
const down = row => ({ ...row, isDown: true })

const cases = {
  "every favorite is asked about, one lookup at a time"() {
    const favorites = range(0, 500)
    const run = session({ favorites })
    run.open("favorites")
    assert.equal(run.lookups.length, 1)
    for (let index = 0; index < 5; index++) run.finish((run.lookups[index] || []).map(uuid => down({ uuid })))
    assert.deepEqual(run.lookups.flat(), ids(favorites))
    assert.deepEqual(run.down(), ids(favorites))
    assert.equal(run.context.downCheckProcess.running, false)
  },
  "a list opened during a check is checked next, also when that check fails"() {
    for (const exitCode of [0, 1]) {
      const [a, b] = range(0, 2)
      const run = session({ favorites: [a], recent: [b] })
      run.open("favorites")
      run.open("recent")
      run.open("recent")
      assert.deepEqual(run.lookups, [[a.uuid]])
      run.finish([], exitCode)
      assert.deepEqual(run.lookups, [[a.uuid], [b.uuid]])
      run.finish([down(b)])
      assert.equal(run.lookups.length, 2, "Ask once, however often the list was opened")
      assert.deepEqual(run.down(), [b.uuid])
    }
  },
  "the list just opened goes before the rest of a longer one"() {
    const favorites = range(0, 300), recent = range(900, 2)
    const run = session({ favorites, recent })
    for (const mode of ["favorites", "recent", "favorites", "recent"]) run.open(mode)
    while (run.context.downCheckProcess.running) run.finish([])
    assert.deepEqual(run.lookups[1], ids(recent))
    assert.deepEqual(run.lookups.flat().sort(), ids([...favorites, ...recent]).sort())
  },
  "a list opened before the saved stations are loaded is checked once they are"() {
    const [a] = range(0, 1)
    const run = session({ favorites: [a], loaded: false })
    run.open("favorites")
    assert.equal(run.lookups.length, 0)
    run.load()
    assert.deepEqual(run.lookups, [[a.uuid]])
    run.finish([])
    run.load()
    assert.equal(run.lookups.length, 1, "A later reload does not ask again")

    const left = session({ favorites: [a], loaded: false })
    left.open("favorites")
    left.context.mode = "world"
    left.load()
    assert.equal(left.lookups.length, 0, "The list is no longer shown")
  },
  "checking one list leaves the marks of the other alone"() {
    const [a, b] = range(0, 2)
    const run = session({ favorites: [a], recent: [b] })
    run.open("favorites")
    run.finish([down(a)])
    run.open("recent")
    run.finish([down(b)])
    assert.deepEqual(run.down(), ids([a, b]))
    run.open("favorites")
    run.finish([a], 1)
    assert.deepEqual(run.down(), ids([a, b]), "A failed lookup says nothing")
    run.open("favorites")
    run.finish([a])
    assert.deepEqual(run.down(), [b.uuid], "A station that plays again loses its mark")
  },
  "reopening the window on a saved list checks it again"() {
    const [a, b] = range(0, 2)
    const favorites = [a]
    const run = session({ favorites })
    run.open("favorites")
    run.finish([down(a)])
    run.context.openWindow("{}")
    assert.equal(run.lookups.length, 1, "Wait for the saved stations to be read again")
    run.load()
    assert.equal(run.lookups.length, 2)
    run.finish([a])
    assert.deepEqual(run.down(), [])
    // A click before the stations are read must not use up the check.
    favorites.push(b)
    run.context.openWindow("{}")
    run.open("favorites")
    assert.equal(run.lookups.length, 2)
    run.load()
    assert.deepEqual(run.lookups[2], ids([a, b]), "Ask about what was just read")
    run.finish([])
    // When they cannot be read, the ones already shown are checked.
    run.context.openWindow("{}")
    run.context.stateLoaded(1)
    assert.equal(run.lookups.length, 4)
    run.finish([])
    run.context.mode = "world"
    run.context.openWindow("{}")
    run.load()
    assert.equal(run.lookups.length, 4, "Nothing to check for the other lists")
  },
}

let failures = 0
for (const [name, check] of Object.entries(cases)) {
  try {
    check()
  } catch (error) {
    failures++
    console.error(`FAIL: ${name}\n${error.message}`)
  }
}
assert.equal(failures, 0, `${failures} saved-station check tests failed`)
console.log("saved-check tests passed")
