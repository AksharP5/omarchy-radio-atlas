import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

const source = fs.readFileSync(new URL("../RadioAtlas.qml", import.meta.url), "utf8")
const names = ["youtubeLibraryDisplay", "toggleYoutubeShowAll", "setYoutubeList", "showYoutubeLibrary",
  "leaveYoutubePlaylist", "startYoutubeSort", "applyYoutubeSort", "startYoutubeRadio", "startYoutube",
  "applyYoutubeRows", "startYoutubeSearchRadio", "openYoutubePlaylist", "playSelected", "playlistScope"]
const functions = names.map(name => {
  const match = source.match(new RegExp("  function " + name + "\\([\\s\\S]*?\\n  \\}"))
  assert.ok(match, name + " is missing from RadioAtlas.qml")
  return match[0]
}).join("\n")
const model = vm.createContext({})
vm.runInContext(fs.readFileSync(new URL("../RadioModel.js", import.meta.url), "utf8"), model)

const TOGGLE = "7974783a746f67676c65"
const playlist = (id, name, music) => ({
  uuid: "yp-" + id, name, source: "youtube-playlist", playlistId: id, music })
const song = (id, name) => ({ uuid: "yt-" + id, name, source: "youtube", videoId: id })

function session() {
  const played = []
  const selections = []
  const processes = { main: [], sort: [] }
  const context = vm.createContext({
    RadioModel: model,
    Qt: { callLater(callback) { callback() } },
    mode: "youtube", youtubeView: "library", youtubeLibrary: [], youtubeLibraryLoaded: true,
    youtubeShowAll: false, youtubeSorting: false, youtubeToggleUuid: TOGGLE,
    youtubeResults: [], youtubeTracks: [], youtubePlaylistId: "", youtubePlaylistName: "",
    youtubeAutoplayId: "", youtubeRadioSeed: null, youtubeRadioQuery: "", playerError: "",
    youtubePlaylistOrigin: "library",
    youtubeError: "", youtubeLoading: false, youtubePendingRequest: null,
    youtubeSubmittedQuery: "", youtubePath: "/radio-youtube",
    selectedStation: null, keyboardSelectionVisible: false,
    searchField: { text: "" },
    keyCatcher: { forceActiveFocus() {} },
    youtubeProcess: {
      kind: "", value: "", output: "", errorOutput: "", command: [],
      get running() { return this.active || false },
      set running(value) { this.active = value; if (value) processes.main.push(this.command.slice()) },
    },
    youtubeSortProcess: {
      output: "", errorOutput: "", command: [],
      get running() { return this.active || false },
      set running(value) { this.active = value; if (value) processes.sort.push(this.command.slice()) },
    },
    setSelection(index) {
      selections.push(index)
      context.selectedStation = context.displayStations[index] || null
    },
    playStation(station, scope, stations) { played.push({ station, scope, stations }) },
    searchDebounce: { stop() {} },
  })
  vm.runInContext(`
    Object.defineProperty(globalThis, "youtubeLibraryRows", { get() {
      return youtubeLibraryDisplay(youtubeLibrary, youtubeShowAll, youtubeSorting, youtubeLibraryLoaded) } })
    Object.defineProperty(globalThis, "displayStations", { get() {
      return youtubeView === "playlist" ? youtubeTracks
        : (youtubeView === "library" ? youtubeLibraryRows : youtubeResults) } })
    ${functions}`, context)
  return { context, played, selections, processes }
}

const names_ = rows => Array.from(rows, row => row.name)

// The library hides non-music playlists behind one toggle row.
{
  const { context } = session()
  context.youtubeLibrary = [
    playlist("LM", "Liked Music", true), playlist("A", "Fado", true),
    playlist("B", "News", false), playlist("C", "Unsorted", null)]
  assert.deepEqual(names_(context.displayStations),
    ["Liked Music", "Fado", "Show 2 other playlists (H)"])
  assert.equal(context.displayStations[2].source, "youtube-toggle")
  context.youtubeSorting = true
  assert.equal(context.displayStations[2].name, "Sorting your playlists…")
  context.youtubeSorting = false
  context.youtubeShowAll = true
  assert.deepEqual(names_(context.displayStations),
    ["Liked Music", "Fado", "News", "Unsorted", "Hide non-music playlists (H)"])
  context.youtubeLibrary = [playlist("LM", "Liked Music", true), playlist("A", "Fado", true)]
  context.youtubeShowAll = false
  assert.deepEqual(names_(context.displayStations), ["Liked Music", "Fado"])
}

// Enter on the toggle row flips it and keeps the selection on the toggle.
{
  const { context } = session()
  context.youtubeLibrary = [playlist("LM", "Liked Music", true), playlist("B", "News", false)]
  context.setSelection(1)
  assert.equal(context.selectedStation.uuid, TOGGLE)
  context.playSelected()
  assert.equal(context.youtubeShowAll, true)
  assert.equal(context.selectedStation.uuid, TOGGLE)
  assert.deepEqual(names_(context.displayStations),
    ["Liked Music", "News", "Hide non-music playlists (H)"])
}

// Enter on a playlist opens it and plays it from its first track once loaded.
{
  const { context, played, processes } = session()
  context.youtubeLibrary = [playlist("LM", "Liked Music", true), playlist("PLfado", "Fado", true)]
  context.setSelection(1)
  context.playSelected()
  assert.equal(context.youtubeView, "playlist")
  assert.equal(context.youtubeAutoplayId, "PLfado")
  assert.equal(context.youtubePlaylistOrigin, "library")
  assert.deepEqual(Array.from(processes.main.at(-1)), ["/radio-youtube", "playlist", "PLfado"])
  assert.equal(played.length, 0)
  const tracks = [song("aaaaaaaaaaa", "One"), song("bbbbbbbbbbb", "Two"), song("ccccccccccc", "Three")]
  context.applyYoutubeRows("playlist", "PLfado", false, JSON.stringify(tracks), "")
  assert.equal(played.length, 1)
  assert.equal(played[0].station.name, "One")
  assert.equal(played[0].scope, "results")
  assert.deepEqual(names_(played[0].stations), ["One", "Two", "Three"])
  assert.equal(context.youtubeAutoplayId, "")
  // Picking a later track plays from there with the rest of the playlist queued.
  context.setSelection(2)
  context.playSelected()
  assert.equal(played.length, 2)
  assert.equal(played[1].station.name, "Three")
  assert.deepEqual(names_(played[1].stations), ["One", "Two", "Three"])
}

// A failed playlist load never autoplays later; a stale response is ignored.
{
  const { context, played } = session()
  context.youtubeLibrary = [playlist("PLfado", "Fado", true)]
  context.setSelection(0)
  context.playSelected()
  context.applyYoutubeRows("playlist", "PLfado", true, "", "radio-youtube: nope")
  assert.equal(context.youtubeAutoplayId, "")
  context.applyYoutubeRows("playlist", "PLfado", false,
    JSON.stringify([song("aaaaaaaaaaa", "One")]), "")
  assert.equal(played.length, 0)
}

// A song from search starts its mix; a failed mix falls back to the visible results.
{
  const { context, played, processes } = session()
  const results = [playlist("PLx", "Mix album", true), song("aaaaaaaaaaa", "Fado"), song("bbbbbbbbbbb", "Other")]
  context.youtubeView = "search"
  context.youtubeResults = results
  context.setSelection(1)
  context.playSelected()
  assert.deepEqual(Array.from(processes.main.at(-1)), ["/radio-youtube", "radio", "aaaaaaaaaaa"])
  assert.equal(played.length, 0)
  const mix = [song("aaaaaaaaaaa", "Fado"), song("ddddddddddd", "Next"), song("eeeeeeeeeee", "After")]
  context.applyYoutubeRows("radio", "aaaaaaaaaaa", false, JSON.stringify(mix), "")
  assert.equal(played.length, 1)
  assert.equal(played[0].station.name, "Fado")
  assert.deepEqual(names_(played[0].stations), ["Fado", "Next", "After"])
  assert.equal(context.youtubeRadioSeed, null)

  context.youtubeProcess.active = false
  context.setSelection(2)
  context.playSelected()
  context.applyYoutubeRows("radio", "bbbbbbbbbbb", true, "", "radio-youtube: no mix")
  assert.equal(played.length, 2)
  assert.equal(played[1].station.name, "Other")
  assert.deepEqual(names_(played[1].stations), names_(results))
}

// Escape from a playlist returns to the search it came from, or else the library.
{
  const { context } = session()
  const results = [playlist("PLx", "Album", true), song("aaaaaaaaaaa", "Fado")]
  context.youtubeView = "search"
  context.youtubeResults = results
  context.setSelection(0)
  context.playSelected()
  assert.equal(context.youtubePlaylistOrigin, "search")
  context.leaveYoutubePlaylist()
  assert.equal(context.youtubeView, "search")
  assert.deepEqual(names_(context.displayStations), ["Album", "Fado"])
  context.youtubePlaylistOrigin = "library"
  context.youtubeView = "playlist"
  context.leaveYoutubePlaylist()
  assert.equal(context.youtubeView, "library")
}

// Sorting asks only about unsorted playlists and merges the verdicts.
{
  const { context, processes } = session()
  context.youtubeLibrary = [
    playlist("LM", "Liked Music", true), playlist("A", "Fado", true),
    playlist("PLnews00000", "News", null), playlist("PLfado00000", "Old fado", null)]
  context.startYoutubeSort()
  assert.equal(context.youtubeSorting, true)
  assert.deepEqual(Array.from(processes.sort.at(-1)), ["/radio-youtube", "classify", "PLnews00000,PLfado00000"])
  context.youtubeSortProcess.active = false
  context.applyYoutubeSort(false, JSON.stringify([
    { playlistId: "PLnews00000", music: false }, { playlistId: "PLfado00000", music: true }]))
  assert.equal(context.youtubeSorting, false)
  assert.deepEqual(names_(context.displayStations),
    ["Liked Music", "Fado", "Old fado", "Show 1 other playlist (H)"])
  // A failed run leaves everything as it was.
  context.youtubeLibrary = [playlist("PLnews00000", "News", null)]
  context.applyYoutubeSort(true, "")
  assert.equal(context.youtubeLibrary[0].music, null)
  assert.equal(context.youtubeSorting, false)
}

// "Radio from this song" works on a track inside a playlist and replaces its queue.
{
  const { context, played, processes } = session()
  const tracks = [song("aaaaaaaaaaa", "One"), song("bbbbbbbbbbb", "Two")]
  context.youtubeView = "playlist"
  context.youtubeTracks = tracks
  context.setSelection(1)
  context.startYoutubeRadio(context.selectedStation)
  assert.deepEqual(Array.from(processes.main.at(-1)), ["/radio-youtube", "radio", "bbbbbbbbbbb"])
  context.applyYoutubeRows("radio", "bbbbbbbbbbb", false, JSON.stringify([
    song("bbbbbbbbbbb", "Two"), song("ccccccccccc", "Similar")]), "")
  assert.equal(played.length, 1)
  assert.deepEqual(names_(played[0].stations), ["Two", "Similar"])
}

// "Radio from this search" plays the returned stream; a stale or failed one does not.
{
  const { context, played, processes } = session()
  context.startYoutubeSearchRadio("  fado  ")
  assert.deepEqual(Array.from(processes.main.at(-1)), ["/radio-youtube", "searchradio", "fado"])
  assert.equal(context.youtubeRadioQuery, "fado")
  context.applyYoutubeRows("searchradio", "other", false,
    JSON.stringify([song("aaaaaaaaaaa", "Stale")]), "")
  assert.equal(played.length, 0)
  context.youtubeProcess.active = false
  context.applyYoutubeRows("searchradio", "fado", false, JSON.stringify([
    song("aaaaaaaaaaa", "One"), song("bbbbbbbbbbb", "Two")]), "")
  assert.equal(played.length, 1)
  assert.deepEqual(names_(played[0].stations), ["One", "Two"])
  assert.equal(context.youtubeRadioQuery, "")

  context.youtubeProcess.active = false
  context.startYoutubeSearchRadio("zzzz")
  context.applyYoutubeRows("searchradio", "zzzz", true, "", "radio-youtube: No songs match that search.")
  assert.equal(played.length, 1)
  assert.equal(context.youtubeRadioQuery, "")
  assert.equal(context.playerError, "Could not start radio for that search")
  context.startYoutubeSearchRadio("   ")
  assert.equal(context.youtubeRadioQuery, "")
}

console.log("YouTube flow tests passed")
