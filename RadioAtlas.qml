import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "RadioModel.js" as RadioModel

Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  property bool opened: false
  property var countries: []
  // Lighter map for the globe at world zoom; countries stays the detailed one.
  property var worldCountries: []
  readonly property var countryNames: {
    try {
      return JSON.parse(countryNamesFile.text() || "{}")
    } catch (error) {
      console.warn("Country names could not be loaded:", error)
      return ({})
    }
  }
  property var worldStations: []
  property var results: []
  property var favorites: []
  property var recent: []
  property string mode: "world"
  onModeChanged: if (mode !== "random") randomPlaybackPending = false
  property var youtubeResults: []
  property var youtubeLibrary: []
  property var youtubeTracks: []
  property string youtubeView: "library"
  property string youtubePlaylistId: ""
  property string youtubePlaylistName: ""
  property bool youtubeLibraryLoaded: false
  property bool youtubeLoading: false
  // Loading state of the active source only, so a background YouTube request
  // cannot hide a radio failure (or the reverse).
  readonly property bool sourceLoading: mode === "youtube" ? youtubeLoading : fetching
  property string youtubeError: ""
  property var youtubePendingRequest: null
  // The query last submitted with Enter. Responses are matched against this, not
  // the editable box, so typing after submitting does not discard the results.
  property string youtubeSubmittedQuery: ""
  // Playlists that are not music stay hidden until the user asks for them.
  property bool youtubeShowAll: false
  property bool youtubeSorting: false
  // A playlist chosen with Enter starts playing as soon as its tracks arrive.
  property string youtubeAutoplayId: ""
  // A song chosen from search results starts its mix once the mix arrives.
  property var youtubeRadioSeed: null
  property string youtubeRadioQuery: ""
  readonly property bool youtubeRadioPending: youtubeRadioSeed !== null || youtubeRadioQuery !== ""
  property string youtubePlaylistOrigin: "library"
  readonly property string youtubeToggleUuid: "7974783a746f67676c65"
  property string activeCountryCode: ""
  property string activeCountryName: ""
  property string browsedCountryCode: ""
  property bool countryCacheLoaded: false
  property bool helpVisible: false
  property int selectedIndex: -1
  property var selectedStation: null
  property bool keyboardSelectionVisible: false

  property bool fetching: false
  property bool randomPlaybackPending: false
  property string randomPlayGeneration: "0"
  property string fetchAction: ""
  property string fetchValue: ""
  property string pendingFetchAction: ""
  property string pendingFetchValue: ""
  property string fetchError: ""
  property string fetchOutput: ""
  property string fetchStderr: ""
  property string worldExpandOutput: ""
  readonly property int worldStationLimit: 5000
  property int worldExpansionMisses: 0

  property bool playerRunning: false
  property bool playerPaused: false
  property bool playerStopped: false
  property string streamError: ""
  property bool playerMuted: false
  property int playerVolume: 70
  property int reportedVolume: 70
  property int pendingVolume: -1
  property string playerTitle: ""
  property string playerOutput: ""
  property var audioOutputs: []
  property string outputsError: ""
  property bool outputMenuOpen: false
  readonly property var outputChoices: {
    var rows = [{ id: "", label: "System default" }]
    for (var i = 0; i < audioOutputs.length; i++) rows.push(audioOutputs[i])
    return rows
  }

  property var playingStation: null
  property string playingStationUuid: ""
  property string recordedStationUuid: ""
  property string lastRandomUuid: ""
  property bool playCancellationRequested: false
  property string activePlayGeneration: "0"
  property bool localStopStatusPending: false
  property var pendingPlayStation: null
  property string pendingPlayScope: ""
  property var pendingPlayStations: []
  property string pendingPlayGeneration: ""
  property bool statusReady: false
  readonly property bool playPreparing: playerActionProcess.running
    && playerActionProcess.action === "play"
  readonly property bool playerActionBusy: playerActionProcess.running || stopProcess.running
  property int playlistPosition: -1
  property int playlistCount: 0
  property string playerError: ""
  property string localError: ""
  property bool localReloadPending: false
  property var pendingFavoriteRequests: []
  property var pendingRecentRequest: null

  readonly property string fetchPath: decodeURIComponent(Qt.resolvedUrl("radio-fetch").toString().replace(/^file:\/\//, ""))
  readonly property string youtubePath: decodeURIComponent(Qt.resolvedUrl("radio-youtube").toString().replace(/^file:\/\//, ""))
  readonly property string playerPath: decodeURIComponent(Qt.resolvedUrl("radio-player").toString().replace(/^file:\/\//, ""))
  readonly property string statePath: decodeURIComponent(Qt.resolvedUrl("radio-state").toString().replace(/^file:\/\//, ""))
  readonly property string runtimePath: Quickshell.env("XDG_RUNTIME_DIR") + "/omarchy-radio-atlas"
  readonly property string countryCachePath:
    (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache")
      + "/omarchy-radio-atlas/countries"
  readonly property string statusPath: runtimePath + "/status.json"
  readonly property string playSelectionPath: runtimePath + "/play-selection.json"
  readonly property string favoriteSelectionPath: runtimePath + "/favorite-selection.json"
  readonly property string historySelectionPath: runtimePath + "/history-selection.json"

  readonly property var youtubeLibraryRows: youtubeLibraryDisplay(
    youtubeLibrary, youtubeShowAll, youtubeSorting, youtubeLibraryLoaded)
  readonly property var displayStations: mode === "youtube"
    ? (youtubeView === "playlist" ? youtubeTracks
      : (youtubeView === "library" ? youtubeLibraryRows : youtubeResults))
    : (mode === "favorites"
      ? favorites
      : (mode === "recent" ? recent : results))
  readonly property var currentGeoStations:
    RadioModel.mergeGeoStations(worldStations, displayStations, countries)
  readonly property var youtubeDetailRow: {
    var row = selectedStation
    // A radio plays tracks that are not in the visible list; show the one playing
    // instead of whichever row happens to be highlighted.
    if (playerRunning && !playerStopped && playingStation
        && RadioModel.isYoutubeUuid(playingStation.uuid)
        && (!row || row.source === "youtube")
        && RadioModel.indexByUuid(displayStations, playingStation.uuid) < 0)
      return playingStation
    if (row && root.isYoutubeRow(row)) return row
    if (playingStation && root.isYoutubeRow(playingStation)) return playingStation
    return null
  }
  readonly property string youtubeArtworkSource: {
    var row = youtubeDetailRow
    if (!row) return ""
    if (typeof row.favicon === "string" && /^https?:\/\//i.test(row.favicon))
      return row.favicon
    if (typeof row.videoId === "string" && /^[A-Za-z0-9_-]{11}$/.test(row.videoId))
      return "https://i.ytimg.com/vi/" + row.videoId + "/hqdefault.jpg"
    var derived = RadioModel.youtubeVideoId(row.uuid)
    return derived ? "https://i.ytimg.com/vi/" + derived + "/hqdefault.jpg" : ""
  }
  readonly property string playingStationName: playingStation
    ? RadioModel.cleanText(playingStation.name) : ""
  readonly property bool playingYoutube:
    RadioModel.isYoutubeUuid(playingStationUuid)

  readonly property string playingTrackTitle: {
    var title = RadioModel.cleanText(playerTitle)
    var station = playingStationName.toLowerCase()
    return title && station && title.toLowerCase() !== station ? title : ""
  }
  property string playingLogoPath: ""
  // Track metadata cleaned of leading junk and a repeated station-name prefix.
  readonly property var playingTrackParts: RadioModel.trackParts(playingTrackTitle, playingStationName)
  readonly property bool remoteMode: mode !== "favorites" && mode !== "recent"
  readonly property bool lightTheme:
    0.2126 * background.r + 0.7152 * background.g + 0.0722 * background.b > 0.5

  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.menu.border
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.56)
  property color faint: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.12)
  property color favoriteColor: lightTheme ? "#8a6100" : "#f2c94c"
  property color mapBackground: lightTheme ? "#e7e6e1" : "#090a0c"
  property color mapSphere: lightTheme ? "#d2d0ca" : "#11151a"
  property color mapLand: lightTheme ? "#a9aaa6" : "#283039"
  property color mapGrid: lightTheme ? "#3f454a" : "#7d8791"

  property bool windowFrameReady: false
  property string pendingOpenPayload: ""
  // Before mapping, panel.screen can still be Quickshell's default screen.
  readonly property var windowScreen: {
    if (panel.backingWindowVisible) return panel.screen
    var monitor = Hyprland.focusedMonitor
    return monitor ? Quickshell.screens.find(function(screen) {
      return screen.name === monitor.name
    }) || null : null
  }
  readonly property size preferredWindowSize: {
    var screen = windowScreen
    if (!screen) return Qt.size(Style.space(1180), Style.space(760))
    var monitor = Hyprland.monitorFor(screen)
    var reserved = monitor && monitor.lastIpcObject.reserved || [0, 0, 0, 0]
    var widthMargin = Math.max(Style.space(60), reserved[0] + reserved[2] + Style.space(40))
    var heightMargin = Math.max(Style.space(80), reserved[1] + reserved[3] + Style.space(40))
    return Qt.size(Math.max(1, Math.min(Style.space(1180), screen.width - widthMargin)),
      Math.max(1, Math.min(Style.space(760), screen.height - heightMargin)))
  }
  readonly property int preferredWidth: preferredWindowSize.width
  readonly property int preferredHeight: preferredWindowSize.height
  readonly property string windowPath:
    decodeURIComponent(Qt.resolvedUrl("radio-window").toString().replace(/^file:\/\//, ""))
  readonly property int cardWidth: panel.width
  readonly property int cardHeight: panel.height
  // Base outer inset (close-button edge spacing) used for every pane edge.
  readonly property int edgeInset: Style.spacing.md
  // Globe overlay labels/controls: shared inset from the map pane edges.
  readonly property int overlayInset: edgeInset * 2
  readonly property int overlaySideInset: overlayInset + Math.round(overlayMetrics.descent)
  // Tallest header control + edgeInset above/below. The outer 1px border overlaps the
  // top inset and the 1px divider overlaps the bottom one, mirroring how the outer
  // border overlaps the close button's right inset, so all three gaps read equal.
  readonly property int headerHeight: Math.ceil(Math.max(searchField.implicitHeight,
    randomButton.implicitHeight, helpButton.implicitHeight, closeButton.implicitHeight))
    + edgeInset * 2
  readonly property int sidebarWidth: Math.min(cardWidth,
    Math.max(tabRow.implicitWidth + edgeInset * 2, Math.min(Style.space(390), cardWidth * 0.39)))
  readonly property var controlSections: [
    {
      title: "KEYBOARD",
      inputWidth: 112,
      controls: [
        { input: "/", action: "Search" },
        { input: "UP / DOWN", action: "Select station" },
        { input: "ENTER", action: "Play selected station" },
        { input: "SPACE", action: "Play or pause" },
        { input: "R", action: "Tune randomly" },
        { input: "F", action: "Favorite selected station" },
        { input: "H", action: "YouTube: show or hide non-music playlists" },
        { input: "S", action: "YouTube: radio from the selected song" },
        { input: "SHIFT+ENTER", action: "YouTube: radio from the search box" },
        { input: "M", action: "Mute or unmute" },
        { input: "+ / -", action: "Change volume" },
        { input: "ESC", action: "Back, clear, or close" },
        { input: "?", action: "Show or hide controls" }
      ]
    },
    {
      title: "MOUSE AND BAR",
      inputWidth: 124,
      controls: [
        { input: "DRAG / FLICK", action: "Spin globe" },
        { input: "GLOBE WHEEL", action: "Zoom" },
        { input: "CLICK SIGNAL", action: "Play station" },
        { input: "CLICK COUNTRY", action: "Browse stations" },
        { input: "YOUTUBE TAB", action: "Browse or search YouTube Music" },
        { input: "BAR LEFT", action: "Open or close" },
        { input: "BAR MIDDLE", action: "Tune randomly" },
        { input: "BAR RIGHT", action: "Stop or resume playback" },
        { input: "BAR WHEEL", action: "Change volume" },
        { input: "SPEAKER", action: "Choose audio output" }
      ]
    }
  ]

  function isHelpKey(event) {
    return event.key === Qt.Key_Question || event.text === "?"
      || (event.key === Qt.Key_Slash && (event.modifiers & Qt.ShiftModifier))
  }

  function toggleControls() {
    helpVisible = !helpVisible
    outputMenuOpen = false
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function registerWindowSetup() {
    if (windowSetupProcess.running) return
    windowSetupProcess.command = [windowPath, String(preferredWidth), String(preferredHeight)]
    windowSetupProcess.running = true
  }

  function open(payloadJson) {
    pendingOpenPayload = payloadJson || "{}"
    Hyprland.refreshMonitors()
    registerWindowSetup()
  }

  function openWindow(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") || ({}) } catch (error) { payload = ({}) }

    opened = true
    worldExpansionMisses = 0
    if (!panel.visible) {
      windowFrameReady = false
      windowRevealTimer.stop()
    }
    panel.visible = true
    fetchError = ""
    loadState()
    if (payload.action === "random") {
      if (worldStations.length === 0) showWorld()
      tuneRandom()
    } else if (worldStations.length === 0) showWorld()
    scheduleWorldExpansion(800)
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    pendingOpenPayload = ""
    helpVisible = false
    outputMenuOpen = false
    globe.stopKineticRotation(true)
    opened = false
    windowFrameReady = false
    windowRevealTimer.stop()
    panel.visible = false
    worldExpandTimer.stop()
    if (worldExpandProcess.running) worldExpandProcess.running = false
  }

  function dismiss() {
    close()
    if (shell && typeof shell.hide === "function")
      shell.hide((manifest && manifest.id) || "akshar.radio-atlas")
  }

  function scheduleWindowReveal() {
    if (windowFrameReady || !panel.visible || !panel.backingWindowVisible) return
    windowRevealTimer.restart()
  }

  function handleHyprlandEvent(event) {
    var eventName = String(event && event.name || "")
    if (eventName === "configreloaded") {
      windowSetupReloadTimer.restart()
      return
    }
    if (!opened || eventName !== "openwindow") return
    var parts = []
    try {
      parts = event.parse(4)
    } catch (error) {
      parts = String(event && event.data || "").split(",")
    }
    var windowClass = String(parts[2] || "")
    if (windowClass === "org.omarchy.screensaver") {
      dismiss()
    }
  }

  function highlightStationCountry(station, focusGlobe) {
    if (!station) {
      activeCountryCode = ""
      activeCountryName = ""
      return
    }
    activeCountryCode = String(station.countryCode || "").toUpperCase()
    activeCountryName = String(station.country || activeCountryCode)
    if (focusGlobe !== true) return
    var latitude = Number(station.latitude)
    var longitude = Number(station.longitude)
    if (station.latitude !== null && station.longitude !== null
        && isFinite(latitude) && isFinite(longitude)) {
      globe.focusCoordinate(latitude, longitude)
    } else if (activeCountryCode) {
      globe.focusCountry(activeCountryCode)
    }
  }

  function restorePlayingCountry(focusGlobe) {
    if (playerRunning && playingStation) {
      highlightStationCountry(playingStation, focusGlobe === true)
      return
    }
    activeCountryCode = ""
    activeCountryName = ""
  }

  function setSelection(index, fromKeyboard) {
    keyboardSelectionVisible = fromKeyboard === true
    var stations = displayStations
    if (!Array.isArray(stations) || stations.length === 0) {
      selectedIndex = -1
      selectedStation = null
      return
    }
    selectedIndex = Math.max(0, Math.min(stations.length - 1, index))
    selectedStation = stations[selectedIndex]
    stationList.currentIndex = selectedIndex
    stationList.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  function moveSelection(delta) {
    if (displayStations.length === 0) return
    if (selectedIndex < 0) setSelection(delta < 0 ? displayStations.length - 1 : 0, true)
    else setSelection((selectedIndex + delta + displayStations.length) % displayStations.length, true)
    keyCatcher.forceActiveFocus()
  }

  function setStationList(nextMode, stations, preserveSelection) {
    var selectedUuid = preserveSelection && selectedStation ? selectedStation.uuid : ""
    var fromKeyboard = preserveSelection && keyboardSelectionVisible
    mode = nextMode
    if (nextMode !== "favorites" && nextMode !== "recent") results = stations
    var index = RadioModel.indexByUuid(stations, selectedUuid)
    setSelection(index >= 0 ? index : (stations.length > 0 ? 0 : -1), fromKeyboard)
  }

  function scheduleWorldExpansion(delay) {
    if (!opened || worldStations.length === 0
        || worldStations.length >= worldStationLimit || worldExpansionMisses >= 3) return
    worldExpandTimer.interval = Math.max(500, Number(delay || 1600))
    worldExpandTimer.restart()
  }

  function cancelPendingFetch() {
    pendingFetchAction = ""
    pendingFetchValue = ""
  }

  function cancelPendingPlay() {
    pendingPlayStation = null
    pendingPlayScope = ""
    pendingPlayStations = []
    pendingPlayGeneration = ""
  }

  function playerGeneration() {
    playerGenerationFile.reload()
    var value = playerGenerationFile.text().trim()
    return /^[0-9]+$/.test(value) ? value : "0"
  }

  function startFetch(action, value) {
    if (action === "random") randomPlaybackPending = true
    var nextValue = value || ""
    if (fetchProcess.running) {
      if (fetchAction === action && fetchValue === nextValue) {
        cancelPendingFetch()
        return
      }
      if (pendingFetchAction === action && pendingFetchValue === nextValue) return
      pendingFetchAction = action
      pendingFetchValue = nextValue
      fetching = true
      return
    }
    fetching = true
    fetchAction = action
    fetchValue = nextValue
    fetchError = ""
    fetchOutput = ""
    fetchStderr = ""
    fetchProcess.command = nextValue ? [fetchPath, action, nextValue] : [fetchPath, action]
    fetchProcess.running = true
  }

  function showWorld(refresh) {
    searchDebounce.stop()
    cancelPendingFetch()
    searchField.text = ""
    restorePlayingCountry(false)
    fetchError = ""
    localError = ""
    setStationList("world", worldStations)
    if (refresh !== false) startFetch("world", "")
  }

  function showFavorites() {
    searchDebounce.stop()
    cancelPendingFetch()
    searchField.text = ""
    mode = "favorites"
    restorePlayingCountry(true)
    fetchError = ""
    localError = ""
    setSelection(favorites.length > 0 ? 0 : -1)
  }

  function showRecent() {
    searchDebounce.stop()
    cancelPendingFetch()
    searchField.text = ""
    mode = "recent"
    restorePlayingCountry(true)
    fetchError = ""
    localError = ""
    setSelection(recent.length > 0 ? 0 : -1)
  }

  function isYoutubeRow(row) {
    return !!row && (row.source === "youtube" || row.source === "youtube-playlist"
      || row.source === "youtube-toggle" || typeof row.videoId === "string" || typeof row.playlistId === "string"
      || RadioModel.isYoutubeUuid(row.uuid) || RadioModel.isYoutubePlaylistUuid(row.uuid))
  }

  // The library list: music playlists, plus one row that shows or hides the rest.
  function youtubeLibraryDisplay(rows, showAll, sorting, loaded) {
    var list = Array.isArray(rows) ? rows : []
    var shown = []
    var hidden = 0
    for (var i = 0; i < list.length; i++) {
      if (showAll || list[i].music === true) shown.push(list[i])
      else hidden += 1
    }
    var others = showAll
      ? list.filter(function(row) { return row.music !== true }).length : hidden
    if (loaded && others > 0) {
      var label
      if (showAll) label = "Hide non-music playlists (H)"
      else if (sorting) label = "Sorting your playlists…"
      else label = "Show " + hidden + " other playlist" + (hidden === 1 ? "" : "s") + " (H)"
      shown.push({
        uuid: youtubeToggleUuid, name: label, source: "youtube-toggle",
        uploader: "", duration: 0, favicon: "", itemCount: 0
      })
    }
    return shown
  }

  function toggleYoutubeShowAll() {
    youtubeShowAll = !youtubeShowAll
    if (mode === "youtube" && youtubeView === "library")
      setYoutubeList("library", youtubeLibrary, true)
  }

  function setYoutubeList(view, rows, preserveSelection) {
    var selectedUuid = preserveSelection && selectedStation ? selectedStation.uuid : ""
    var fromKeyboard = preserveSelection && keyboardSelectionVisible
    mode = "youtube"
    youtubeView = view
    if (view === "search") youtubeResults = rows
    else if (view === "library") youtubeLibrary = rows
    else if (view === "playlist") youtubeTracks = rows
    var listed = view === "library"
      ? youtubeLibraryDisplay(youtubeLibrary, youtubeShowAll, youtubeSorting,
          youtubeLibraryLoaded) : rows
    var index = RadioModel.indexByUuid(listed, selectedUuid)
    setSelection(index >= 0 ? index : (listed.length > 0 ? 0 : -1), fromKeyboard)
  }

  function showYoutube() {
    searchDebounce.stop()
    cancelPendingFetch()
    searchField.text = ""
    fetchError = ""
    localError = ""
    activeCountryCode = ""
    activeCountryName = ""
    mode = "youtube"
    showYoutubeLibrary()
  }

  function showYoutubeLibrary() {
    youtubeView = "library"
    searchField.text = ""
    youtubeError = ""
    setYoutubeList("library", youtubeLibrary)
    if (!youtubeLibraryLoaded) startYoutube("library", "")
    else startYoutubeSort()
  }

  function leaveYoutubePlaylist() {
    youtubeAutoplayId = ""
    if (youtubePlaylistOrigin === "search" && youtubeResults.length > 0) {
      setYoutubeList("search", youtubeResults)
      return
    }
    showYoutubeLibrary()
  }

  function startYoutubeSort() {
    if (youtubeSortProcess.running) return
    var ids = []
    for (var i = 0; i < youtubeLibrary.length && ids.length < 40; i++) {
      var row = youtubeLibrary[i]
      if ((row.music === null || row.music === undefined)
          && /^[A-Za-z0-9_-]{2,64}$/.test(String(row.playlistId || ""))
          && row.playlistId !== "LM")
        ids.push(row.playlistId)
    }
    if (ids.length === 0) {
      youtubeSorting = false
      return
    }
    youtubeSorting = true
    youtubeSortProcess.output = ""
    youtubeSortProcess.errorOutput = ""
    youtubeSortProcess.command = [youtubePath, "classify", ids.join(",")]
    youtubeSortProcess.running = true
  }

  function applyYoutubeSort(failure, output) {
    youtubeSorting = false
    if (failure) return
    var verdicts = ({})
    var learned = 0
    try {
      var parsed = JSON.parse(output || "[]")
      if (Array.isArray(parsed)) parsed.forEach(function(row) {
        if (row && typeof row.playlistId === "string" && typeof row.music === "boolean") {
          verdicts["$" + row.playlistId] = row.music
          learned += 1
        }
      })
    } catch (error) {
      return
    }
    if (learned === 0) return
    youtubeLibrary = youtubeLibrary.map(function(row) {
      var key = "$" + row.playlistId
      if (!(key in verdicts)) return row
      var copy = ({})
      for (var field in row) copy[field] = row[field]
      copy.music = verdicts[key]
      return copy
    })
    if (mode === "youtube" && youtubeView === "library")
      setYoutubeList("library", youtubeLibrary, true)
    // More than one batch of playlists: sort the rest too.
    startYoutubeSort()
  }

  function startYoutubeSearchRadio(text) {
    var query = String(text || "").trim()
    if (!query) return
    youtubeRadioQuery = query
    youtubeError = ""
    startYoutube("searchradio", query)
  }

  function startYoutubeRadio(row) {
    if (!row || typeof row.videoId !== "string") return
    youtubeRadioSeed = row
    startYoutube("radio", row.videoId)
  }

  function startYoutube(kind, value) {
    var nextValue = String(value || "")
    if (youtubeProcess.running) {
      if (youtubeProcess.kind === kind && youtubeProcess.value === nextValue) {
        // The running request is the one wanted; drop any superseded request queued behind it.
        youtubePendingRequest = null
        return
      }
      youtubePendingRequest = { kind: kind, value: nextValue }
      youtubeLoading = true
      return
    }
    youtubeError = ""
    youtubeLoading = true
    youtubeProcess.kind = kind
    youtubeProcess.value = nextValue
    youtubeProcess.output = ""
    youtubeProcess.errorOutput = ""
    youtubeProcess.command = nextValue
      ? [youtubePath, kind, nextValue] : [youtubePath, kind]
    youtubeProcess.running = true
  }

  function applyYoutubeRows(kind, value, failure, output, stderr) {
    var rows = null
    if (!failure) {
      try {
        var parsed = JSON.parse(output || "[]")
        if (Array.isArray(parsed)) rows = parsed.filter(function(row) {
          return row && typeof row === "object"
            && typeof row.uuid === "string" && row.uuid.length <= 160
            && typeof row.name === "string" && row.name.length <= 160
        }).slice(0, 500)
      } catch (error) {
        rows = null
      }
    }

    if (failure || rows === null) {
      if (kind === "playlist") youtubeAutoplayId = ""
      if (kind === "searchradio" && value === youtubeRadioQuery) {
        youtubeRadioQuery = ""
        playerError = "Could not start radio for that search"
      }
      if (kind === "radio" && youtubeRadioSeed && youtubeRadioSeed.videoId === value) {
        // No mix available: fall back to playing the song with the visible list.
        var fallbackSeed = youtubeRadioSeed
        youtubeRadioSeed = null
        if (mode === "youtube") playStation(fallbackSeed, "results", displayStations)
      }
      var detail = String(stderr || "").split(/\r?\n/).map(function(line) {
        return line.trim()
      }).filter(function(line) { return line !== "" }).pop() || ""
      detail = detail.replace(/^radio-youtube:\s*/i, "")
        .replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").replace(/\s+/g, " ").trim()
      if (kind === "library") youtubeLibraryLoaded = false
      youtubeError = detail.slice(0, 200)
        || (kind === "library"
          ? "YouTube library is unavailable. Sign in to YouTube in your browser, then try again."
          : "YouTube is unavailable. Try again shortly.")
    } else {
      youtubeError = ""
      if (kind === "library") {
        youtubeLibrary = rows
        youtubeLibraryLoaded = true
        if (mode === "youtube" && youtubeView === "library")
          setYoutubeList("library", rows, true)
        Qt.callLater(startYoutubeSort)
      } else if (kind === "playlist" && value === youtubePlaylistId) {
        youtubeTracks = rows
        if (mode === "youtube" && youtubeView === "playlist")
          setYoutubeList("playlist", rows, true)
        if (youtubeAutoplayId === value) {
          youtubeAutoplayId = ""
          if (mode === "youtube" && youtubeView === "playlist" && rows.length > 0) {
            setSelection(0)
            playStation(rows[0], "results", rows)
          }
        }
      } else if (kind === "searchradio" && value === youtubeRadioQuery) {
        youtubeRadioQuery = ""
        if (mode === "youtube" && rows.length > 0) playStation(rows[0], "results", rows)
      } else if (kind === "radio" && youtubeRadioSeed && youtubeRadioSeed.videoId === value) {
        var seed = youtubeRadioSeed
        youtubeRadioSeed = null
        if (mode === "youtube") {
          var queue = [seed].concat(rows.filter(function(row) { return row.uuid !== seed.uuid }))
          playStation(seed, "results", queue)
        }
      } else if (kind === "search" && value === youtubeSubmittedQuery) {
        // Only the latest submitted query may fill the bound list; a superseded
        // search must not show its rows under a newer query.
        youtubeResults = rows
        if (mode === "youtube" && youtubeView === "search")
          setYoutubeList("search", rows, true)
      }
    }

    var pending = youtubePendingRequest
    youtubePendingRequest = null
    if (pending) {
      Qt.callLater(function() { root.startYoutube(pending.kind, pending.value) })
      return
    }
    youtubeLoading = false
  }

  function openYoutubePlaylist(playlistId, name, autoplay) {
    var id = String(playlistId || "")
    if (!/^[A-Za-z0-9_-]{2,64}$/.test(id)) return
    if (youtubeView !== "playlist") youtubePlaylistOrigin = youtubeView
    youtubeAutoplayId = autoplay ? id : ""
    youtubePlaylistId = id
    youtubePlaylistName = String(name || "").slice(0, 160)
    youtubeTracks = []
    youtubeError = ""
    mode = "youtube"
    setYoutubeList("playlist", [])
    startYoutube("playlist", id)
    keyCatcher.forceActiveFocus()
  }

  function startYoutubeSearch(text) {
    var query = String(text || "").trim()
    if (!query) {
      showYoutubeLibrary()
      return
    }
    if (searchField.text !== query) searchField.text = query
    youtubeSubmittedQuery = query
    youtubeError = ""
    youtubeResults = []
    setYoutubeList("search", [])
    startYoutube("search", query)
  }

  function previewSearch(text) {
    var query = String(text || "").trim()
    if (!query) {
      showWorld()
      return false
    }
    restorePlayingCountry(false)
    fetchError = ""
    setStationList("search", RadioModel.searchStations(worldStations, query, 150, countryNames))
    return true
  }

  function search(text) {
    var query = String(text || "").trim()
    if (mode === "youtube") {
      startYoutubeSearch(query)
      return
    }
    if (!previewSearch(query)) return
    startFetch("search", query)
  }

  function browseCountry(code, name) {
    var countryCode = String(code || "").toUpperCase()
    if (!/^[A-Z]{2}$/.test(countryCode)) return
    var countryName = String(name || "")
    if (!countryName) {
      for (var i = 0; i < countries.length; i++) {
        var properties = countries[i] && countries[i].properties
        if (String(properties && properties.code || "").toUpperCase() !== countryCode) continue
        countryName = String(properties.name || "")
        break
      }
    }
    if (!countryName) countryName = countryCode
    searchDebounce.stop()
    cancelPendingFetch()
    if (mode !== "country" || browsedCountryCode !== countryCode)
      countryCacheLoaded = false
    browsedCountryCode = countryCode
    var cachedStations = RadioModel.stationsForCountry(worldStations, countryCode)
    worldStations = RadioModel.prioritizeStations(
      cachedStations, worldStations, worldStationLimit)
    setStationList("country", cachedStations)
    activeCountryCode = countryCode
    activeCountryName = countryName
    fetchError = ""
    searchField.text = countryName
    startFetch("country", countryCode)
    keyCatcher.forceActiveFocus()
  }

  function applyCountryStations(code, stations) {
    if (mode !== "country" || code !== browsedCountryCode) return
    var countryStations = RadioModel.mergeStations(results, stations, 500)
    worldStations = RadioModel.prioritizeStations(
      countryStations, worldStations, worldStationLimit)
    setStationList("country", countryStations, true)
  }

  function applyCountryCache(raw) {
    if (mode !== "country") return
    try {
      if (typeof raw !== "string" || raw.length > 4194304)
        throw new Error("Country cache is too large")
      var stations = JSON.parse(raw)
      if (!Array.isArray(stations) || stations.length > 25)
        throw new Error("Country cache is not a station list")
      for (var i = 0; i < stations.length; i++) {
        if (!stations[i] || stations[i].countryCode !== browsedCountryCode)
          throw new Error("Country cache does not match this country")
      }
      countryCacheLoaded = true
      applyCountryStations(browsedCountryCode, stations)
    } catch (error) {
      console.warn("Country cache could not be loaded:", error)
    }
  }

  function tuneRandom() {
    searchDebounce.stop()
    cancelPendingFetch()
    searchField.text = ""
    setStationList("random", [])
    restorePlayingCountry(false)
    fetchError = ""
    randomPlayGeneration = playerGeneration()
    startFetch("random", randomExclusions())
  }

  function randomExclusions() {
    var output = []
    var seen = ({})

    function append(uuid) {
      var value = String(uuid || "")
      if (!/^[0-9A-Fa-f-]{20,64}$/.test(value) || seen["$" + value]) return
      if (RadioModel.isYoutubeUuid(value) || RadioModel.isYoutubePlaylistUuid(value)) return
      seen["$" + value] = true
      output.push(value)
    }

    append(playingStationUuid)
    append(lastRandomUuid)
    for (var i = 0; i < recent.length && output.length < 32; i++)
      append(recent[i] && recent[i].uuid)
    return output.join(",")
  }

  function activateMapStation(station) {
    var index = RadioModel.indexByUuid(displayStations, station.uuid)
    if (index < 0) {
      index = RadioModel.indexByUuid(worldStations, station.uuid)
      if (index < 0) return
      showWorld(false)
    }
    setSelection(index)
    playSelected()
  }

  function playlistScope() {
    if (mode === "world") return "world"
    if (mode === "favorites") return "favorites"
    if (mode === "recent") return "recent"
    return "results"
  }

  function playSelected(generation) {
    if (!selectedStation) return
    if (mode === "youtube") {
      var row = selectedStation
      if (row.source === "youtube-toggle") {
        toggleYoutubeShowAll()
        return
      }
      // Choosing a playlist or album plays it; its tracks stay on screen to skip around.
      if (row.source === "youtube-playlist") {
        openYoutubePlaylist(row.playlistId, row.name, true)
        return
      }
      // A single song from search continues into its mix instead of stopping.
      if (row.source === "youtube" && youtubeView === "search") {
        startYoutubeRadio(row)
        return
      }
    }
    playStation(selectedStation, playlistScope(), displayStations, generation)
  }

  function writeSelection(fileView, path, rows) {
    if (!Array.isArray(rows) || rows.length === 0 || rows.length > 500) return false
    var text = JSON.stringify(rows) + "\n"
    if (RadioModel.utf8Length(text) > RadioModel.maximumSelectionBytes) return false
    // FileView skips identical text, even when its previous write failed.
    fileView.path = ""
    fileView.path = path
    fileView.saveSucceeded = false
    fileView.setText(text)
    return fileView.saveSucceeded
  }

  function playStation(station, scope, stations, generation) {
    if (!station) return
    var requestedGeneration = generation || playerGeneration()
    if (playerActionBusy) {
      pendingPlayStation = station
      pendingPlayScope = scope
      pendingPlayStations = Array.isArray(stations) ? stations.slice(0) : []
      pendingPlayGeneration = requestedGeneration
      return
    }
    if (requestedGeneration !== playerGeneration()) return
    cancelPendingPlay()
    var playerScope = scope
    if (scope === "world" || scope === "results") {
      var rows = RadioModel.stationWindow(stations, station.uuid, 500)
      if (!writeSelection(playSelectionFile, playSelectionPath, rows)) {
        playerError = "Could not prepare this station"
        return
      }
      playerScope = "selection"
    }
    playCancellationRequested = false
    activePlayGeneration = requestedGeneration
    highlightStationCountry(station, true)
    playerError = ""
    playerActionProcess.action = "play"
    playerActionProcess.output = ""
    playerActionProcess.errorOutput = ""
    playerActionProcess.command = [playerPath, "play", station.uuid, playerScope]
    playerActionProcess.running = true
  }

  function playPendingStation() {
    if (!pendingPlayStation || playerActionBusy) return
    var station = pendingPlayStation
    var scope = pendingPlayScope
    var stations = pendingPlayStations
    var generation = pendingPlayGeneration
    cancelPendingPlay()
    if (generation && generation !== playerGeneration()) return
    playStation(station, scope, stations)
  }

  function playerAction(action) {
    if (playerActionBusy) return
    playerError = ""
    playerActionProcess.action = action
    playerActionProcess.output = ""
    playerActionProcess.errorOutput = ""
    playerActionProcess.command = [playerPath, action]
    playerActionProcess.running = true
  }

  function stopPlayer() {
    randomPlaybackPending = false
    cancelPendingPlay()
    if (stopProcess.running || playCancellationRequested) return
    if (playerActionProcess.running && !playPreparing) return
    if (playPreparing) playCancellationRequested = true
    playerError = ""
    localStopStatusPending = true
    stopProcess.output = ""
    stopProcess.command = [playerPath, "stop"]
    stopProcess.running = true
  }

  function applyPlayerState(raw) {
    try {
      if (typeof raw !== "string" || raw.length > 65536)
        throw new Error("Player status is too large")
      var state = JSON.parse(raw || "{}")
      var previousUuid = playingStationUuid
      var playbackWasStopped = !playerRunning || playerStopped
      var nextPlayingStation = state.station && typeof state.station === "object"
        && String(state.station.uuid || "") ? state.station : null
      var nextPlayingUuid = nextPlayingStation ? String(nextPlayingStation.uuid) : ""
      playerRunning = state.running === true
      playerPaused = state.paused === true
      playerStopped = state.stopped === true
      playingLogoPath = playerRunning && !playerStopped && typeof state.artwork === "string"
        && state.artwork.indexOf("file:///") === 0 ? state.artwork : ""
      if (!playbackWasStopped && (!playerRunning || playerStopped) && !localStopStatusPending) {
        var generation = playerGeneration()
        if (randomPlaybackPending && randomPlayGeneration !== generation)
          randomPlaybackPending = false
        if (pendingPlayStation && pendingPlayGeneration !== generation) cancelPendingPlay()
        if (playPreparing && activePlayGeneration !== generation) playCancellationRequested = true
      }
      streamError = String(state.error || "").replace(/[\r\n\t]+/g, " ").slice(0, 200)
      playerMuted = state.muted === true
      playerOutput = /^[A-Za-z0-9._:+-]{0,160}$/.test(String(state.output || ""))
        ? String(state.output) : ""
      var nextVolume = Math.round(Number(state.volume === undefined ? 70 : state.volume))
      reportedVolume = isFinite(nextVolume) ? Math.max(0, Math.min(100, nextVolume)) : 70
      if (pendingVolume < 0) playerVolume = reportedVolume
      playerTitle = String(state.title || (nextPlayingStation && nextPlayingStation.name) || "")
        .replace(/[\r\n\t]+/g, " ").slice(0, 512)
      playlistPosition = Number(state.playlistPosition === undefined ? -1 : state.playlistPosition)
      playlistCount = Number(state.playlistCount || 0)

      var playingChanged = playerRunning && nextPlayingUuid && nextPlayingUuid !== previousUuid
      playingStation = nextPlayingStation
      playingStationUuid = playerRunning ? nextPlayingUuid : ""
      if (playerError === "Player status is unavailable") playerError = ""
      if (!playerRunning) recordedStationUuid = ""

      var matchingIndex = nextPlayingUuid
        ? RadioModel.indexByUuid(displayStations, nextPlayingUuid) : -1
      if (playingChanged && matchingIndex >= 0) setSelection(matchingIndex)

      if (playingChanged) highlightStationCountry(nextPlayingStation, true)
      if (state.loaded === true && nextPlayingUuid && nextPlayingUuid !== recordedStationUuid) {
        recordedStationUuid = nextPlayingUuid
        if (!RadioModel.isYoutubeUuid(nextPlayingUuid)) recordPlayed(nextPlayingUuid)
      }
      return state
    } catch (error) {
      playerError = "Player status is unavailable"
    }
  }

  function setPlayerVolume(value) {
    pendingVolume = Math.max(0, Math.min(100, Math.round(value)))
    playerVolume = pendingVolume
    playerError = ""
    volumeTimer.restart()
  }

  function changePlayerVolume(delta) {
    var current = pendingVolume >= 0 ? pendingVolume : playerVolume
    setPlayerVolume(current + delta)
  }

  function flushPlayerVolume() {
    if (stopProcess.running) {
      volumeTimer.restart()
      return
    }
    if (volumeProcess.running || pendingVolume < 0) return
    volumeProcess.submittedVolume = pendingVolume
    volumeProcess.output = ""
    volumeProcess.errorOutput = ""
    volumeProcess.command = [root.playerPath, "volume", String(pendingVolume)]
    volumeProcess.running = true
  }

  function refreshOutputs() {
    if (outputsProcess.running) return
    outputsError = ""
    outputsProcess.output = ""
    outputsProcess.errorOutput = ""
    outputsProcess.command = [playerPath, "outputs"]
    outputsProcess.running = true
  }

  function setAudioOutputs(outputs) {
    var focusedId = outputList.activeFocus && outputList.currentItem
      ? outputList.currentItem.modelData.id : null
    audioOutputs = outputs
    if (focusedId === null) return
    Qt.callLater(function() {
      if (!root.outputMenuOpen || !outputList.activeFocus) return
      var index = root.outputChoices.findIndex(function(row) { return row.id === focusedId })
      if (index < 0) {
        outputButton.forceActiveFocus()
        return
      }
      outputList.currentIndex = index
      outputList.positionViewAtIndex(index, ListView.Contain)
    })
  }

  function selectOutput(value) {
    var sink = String(value || "")
    if (outputProcess.running) return
    playerError = ""
    outputProcess.output = ""
    outputProcess.errorOutput = ""
    outputProcess.command = sink
      ? [playerPath, "output", sink]
      : [playerPath, "output"]
    outputProcess.running = true
  }

  function toggleOutputMenu() {
    if (outputMenuOpen) {
      outputMenuOpen = false
      return
    }
    outputMenuOpen = true
    refreshOutputs()
  }

  function outputLabel(sink) {
    for (var i = 0; i < audioOutputs.length; i++) {
      if (audioOutputs[i].id === sink) return audioOutputs[i].label
    }
    return sink
  }

  function loadState() {
    if (stateProcess.running) {
      localReloadPending = true
      return
    }
    localReloadPending = false
    stateProcess.action = "get"
    stateProcess.output = ""
    stateProcess.errorOutput = ""
    stateProcess.command = [statePath, "get"]
    stateProcess.running = true
  }

  function requestLocalStateReload() {
    localReloadPending = true
    Qt.callLater(reloadLocalStateWhenIdle)
  }

  function reloadLocalStateWhenIdle() {
    if (!localReloadPending || stateProcess.running || historyProcess.running
        || pendingFavoriteRequests.length > 0 || pendingRecentRequest) return
    loadState()
  }

  function applyLocalState(raw) {
    try {
      var state = JSON.parse(raw || "{}")
      favorites = Array.isArray(state.favorites) ? state.favorites : []
      recent = Array.isArray(state.recent) ? state.recent : []
      localError = ""
    } catch (error) {
      localError = "Saved stations could not be loaded"
    }
  }

  function isFavorite(uuid) {
    return RadioModel.indexByUuid(favorites, uuid) >= 0
  }

  function toggleFavorite(uuid) {
    if (!uuid) return
    if (RadioModel.isYoutubeUuid(uuid) || RadioModel.isYoutubePlaylistUuid(uuid)) return
    if (localError === "Favorite could not be updated") localError = ""
    var request = { uuid: uuid, rows: [] }
    var index = RadioModel.indexByUuid(displayStations, uuid)
    if (remoteMode && index >= 0) {
      request.rows = [displayStations[index]]
    } else if (uuid === playingStationUuid) {
      var station = playlistStation(uuid)
      if (station) request.rows = [station]
    }
    pendingFavoriteRequests = pendingFavoriteRequests.concat([request])
    startNextFavorite()
  }

  function startNextFavorite() {
    if (stateProcess.running) return
    if (pendingFavoriteRequests.length === 0) {
      if (localReloadPending) requestLocalStateReload()
      return
    }
    var request = pendingFavoriteRequests[0]
    pendingFavoriteRequests = pendingFavoriteRequests.slice(1)
    var command = [statePath, "favorite", request.uuid]
    if (request.rows.length > 0) {
      if (!writeSelection(favoriteSelectionFile, favoriteSelectionPath, request.rows)) {
        localError = "Favorite could not be updated"
        Qt.callLater(startNextFavorite)
        return
      }
      command.push("selection")
    }
    stateProcess.action = "favorite"
    stateProcess.output = ""
    stateProcess.errorOutput = ""
    stateProcess.command = command
    stateProcess.running = true
  }

  function playlistStation(uuid) {
    try {
      playlistFile.readSucceeded = false
      playlistFile.reload()
      var raw = playlistFile.text()
      if (!playlistFile.readSucceeded) throw new Error("Playback queue is unavailable")
      if (raw.length > 4194304) throw new Error("Playback queue is too large")
      var stations = JSON.parse(raw)
      if (!Array.isArray(stations) || stations.length > 500)
        throw new Error("Playback queue is not a station list")
      var index = RadioModel.indexByUuid(stations, uuid)
      return index >= 0 ? stations[index] : null
    } catch (error) {
      console.warn("Playback station could not be captured:", error)
      return null
    }
  }

  function recordPlayed(uuid) {
    if (!uuid) return
    pendingRecentRequest = { uuid: uuid, station: playlistStation(uuid) }
    startRecordPlayed()
  }

  function startRecordPlayed() {
    if (historyProcess.running || !pendingRecentRequest) return
    var request = pendingRecentRequest
    pendingRecentRequest = null
    historyProcess.output = ""
    historyProcess.errorOutput = ""
    historyProcess.command = [statePath, "played", request.uuid]
    if (request.station && writeSelection(historySelectionFile, historySelectionPath, [request.station]))
      historyProcess.command = [statePath, "played", request.uuid, "selection"]
    historyProcess.running = true
  }

  function refreshLocalSelection() {
    if (mode !== "favorites" && mode !== "recent") return
    var stations = displayStations
    var preferredUuid = selectedStation ? selectedStation.uuid : playingStationUuid
    var index = preferredUuid ? RadioModel.indexByUuid(stations, preferredUuid) : -1
    if (index < 0 && stations.length > 0) index = Math.min(Math.max(selectedIndex, 0), stations.length - 1)
    setSelection(index, keyboardSelectionVisible)
  }

  function emptyStateText() {
    if (fetchError) return fetchError
    if (localError) return localError
    if (mode === "youtube") {
      if (youtubeError) return youtubeError
      if (youtubeView === "search")
        return "No YouTube results match “" + youtubeSubmittedQuery + "”"
      if (youtubeView === "playlist") return "No tracks were found in this playlist"
      return "Search YouTube Music, or sign in to YouTube in your browser to browse playlists"
    }
    if (mode === "favorites") return "No favorites yet · Select a station and press F"
    if (mode === "recent") return "No listening history yet"
    if (mode === "search") return "No stations match “" + String(searchField.text || "").trim() + "”"
    if (mode === "country") return "No working stations found in " + (activeCountryName || "this country")
    return "No working stations found"
  }

  FileView {
    path: decodeURIComponent(Qt.resolvedUrl("assets/countries.json").toString().replace(/^file:\/\//, ""))
    watchChanges: false
    printErrors: true
    onLoaded: {
      try {
        var collection = JSON.parse(text())
        root.countries = Array.isArray(collection.features) ? collection.features : []
      } catch (error) {
        root.countries = []
        root.fetchError = "Map data could not be loaded"
      }
    }
  }

  FileView {
    path: decodeURIComponent(Qt.resolvedUrl("assets/countries-world.json").toString().replace(/^file:\/\//, ""))
    watchChanges: false
    printErrors: true
    onLoaded: {
      try {
        var collection = JSON.parse(text())
        root.worldCountries = Array.isArray(collection.features) ? collection.features : []
      } catch (error) {
        // The globe falls back to the detailed map.
        root.worldCountries = []
      }
    }
  }

  FileView {
    id: countryNamesFile
    path: decodeURIComponent(Qt.resolvedUrl("assets/country-search.json").toString().replace(/^file:\/\//, ""))
    blockLoading: true
    watchChanges: false
    printErrors: true
  }

  FileView {
    id: countryCacheFile
    path: root.mode === "country" && root.browsedCountryCode
      ? root.countryCachePath + "/" + root.browsedCountryCode + ".json" : ""
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applyCountryCache(text())
  }

  FileView {
    path: root.statusReady ? root.statusPath : ""
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.applyPlayerState(text())
    onFileChanged: reload()
  }

  FileView {
    id: playerGenerationFile
    path: root.runtimePath + "/player.generation"
    preload: false
    // A cached counter could release playback canceled by a newer Stop.
    blockAllReads: true
    watchChanges: false
    printErrors: false
  }

  FileView {
    id: playSelectionFile
    property bool saveSucceeded: false
    path: root.playSelectionPath
    preload: false
    watchChanges: false
    blockWrites: true
    atomicWrites: true
    printErrors: true
    onSaved: saveSucceeded = true
  }

  FileView {
    id: favoriteSelectionFile
    property bool saveSucceeded: false
    path: root.favoriteSelectionPath
    preload: false
    watchChanges: false
    blockWrites: true
    atomicWrites: true
    printErrors: true
    onSaved: saveSucceeded = true
  }

  FileView {
    id: playlistFile
    property bool readSucceeded: false
    path: root.runtimePath + "/playlist.json"
    preload: false
    blockAllReads: true
    watchChanges: false
    printErrors: false
    onLoaded: readSucceeded = true
  }

  FileView {
    id: historySelectionFile
    property bool saveSucceeded: false
    path: root.historySelectionPath
    preload: false
    watchChanges: false
    blockWrites: true
    atomicWrites: true
    printErrors: true
    onSaved: saveSucceeded = true
  }

  property bool trackCopied: false
  readonly property string trackCopyText: playingTrackParts.artist
    ? playingTrackParts.artist + " - " + playingTrackParts.title
    : playingTrackParts.title

  function copyTrack() {
    if (!trackCopyText) return
    Quickshell.clipboardText = trackCopyText
    trackCopied = true
    trackCopiedTimer.restart()
  }

  Timer {
    id: trackCopiedTimer
    interval: 1200
    onTriggered: root.trackCopied = false
  }

  RadioProcess {
    id: windowSetupProcess
    command: []
    onExited: function(exitCode) {
      if (!root.pendingOpenPayload) return
      // The helper uses exit 2 when Lua window rules are unavailable.
      if (exitCode !== 0 && exitCode !== 2) {
        console.warn("Radio Atlas window setup failed with exit code", exitCode)
        root.dismiss()
        return
      }
      if (command[1] !== String(root.preferredWidth) || command[2] !== String(root.preferredHeight)) {
        root.registerWindowSetup()
        return
      }
      var payload = root.pendingOpenPayload
      root.pendingOpenPayload = ""
      root.openWindow(payload)
    }
  }

  RadioProcess {
    id: statusInitProcess
    command: []
    onExited: function(exitCode) {
      if (exitCode === 0) root.statusReady = true
    }
  }

  RadioProcess {
    id: fetchProcess
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.fetchOutput = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.fetchStderr = text
    }
    onExited: function(exitCode) {
      var completedOutput = root.fetchOutput
      root.fetchOutput = ""
      var stations = null
      if (exitCode === 0) {
        try {
          var parsed = JSON.parse(completedOutput || "[]")
          if (Array.isArray(parsed)) stations = parsed
        } catch (error) {
          stations = null
        }
      }
      if (root.fetchAction === "world" && stations !== null)
        root.worldStations = RadioModel.mergeStations(
          root.worldStations, stations, root.worldStationLimit)
      if (root.fetchAction === "world" && stations !== null)
        root.scheduleWorldExpansion(1200)

      if (root.pendingFetchAction) {
        var nextAction = root.pendingFetchAction
        var nextValue = root.pendingFetchValue
        root.pendingFetchAction = ""
        root.pendingFetchValue = ""
        root.fetching = false
        Qt.callLater(function() {
          if (root.mode !== nextAction) return
          if (nextAction === "random" && (!root.randomPlaybackPending
              || (!root.localStopStatusPending
                && root.randomPlayGeneration !== root.playerGeneration()))) {
            root.randomPlaybackPending = false
            return
          }
          if (nextAction === "search"
              && String(searchField.text || "").trim() !== nextValue) return
          if (nextAction === "country" && root.browsedCountryCode !== nextValue) return
          root.startFetch(nextAction,
            nextAction === "random" ? root.randomExclusions() : nextValue)
        })
        return
      }

      var playRandom = root.fetchAction === "random" && root.randomPlaybackPending
        && (root.localStopStatusPending || root.randomPlayGeneration === root.playerGeneration())
      if (root.fetchAction === "random") root.randomPlaybackPending = false
      root.fetching = false
      if (root.mode !== root.fetchAction) return
      if (root.fetchAction === "search"
          && String(searchField.text || "").trim() !== root.fetchValue) return
      if (root.fetchAction === "country"
          && root.fetchValue !== root.browsedCountryCode) return
      if (exitCode !== 0) {
        root.fetchError = root.displayStations.length > 0
          ? "Showing cached stations · Radio Browser is unavailable"
          : "Radio Browser is unavailable · Try again shortly"
        return
      }
      if (stations === null) {
        root.fetchError = "Station data was not valid"
        return
      }
      root.fetchError = ""

      if (root.fetchAction === "world") {
        root.setStationList("world", root.worldStations, true)
      } else if (root.fetchAction === "country") {
        if (!root.countryCacheLoaded)
          root.applyCountryStations(root.fetchValue, stations)
        countryCacheFile.reload()
      } else if (root.fetchAction === "search") {
        root.setStationList("search", stations, true)
      } else if (root.fetchAction === "random") {
        root.setStationList("random", stations)
        if (stations.length > 0 && playRandom) {
          root.lastRandomUuid = String(stations[0].uuid || "")
          root.playSelected(root.randomPlayGeneration)
        }
      }

    }
  }

  RadioProcess {
    id: youtubeProcess
    property string kind: ""
    property string value: ""
    property string output: ""
    property string errorOutput: ""
    command: []
    timeoutSeconds: 240
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: youtubeProcess.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: youtubeProcess.errorOutput = text
    }
    onExited: function(exitCode) {
      var finishedKind = kind
      var finishedValue = value
      var finishedOutput = output
      var finishedError = errorOutput
      output = ""
      errorOutput = ""
      root.applyYoutubeRows(finishedKind, finishedValue, exitCode !== 0,
        finishedOutput, finishedError)
    }
  }

  RadioProcess {
    id: youtubeSortProcess
    property string output: ""
    property string errorOutput: ""
    command: []
    timeoutSeconds: 240
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: youtubeSortProcess.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: youtubeSortProcess.errorOutput = text
    }
    onExited: function(exitCode) {
      var finished = output
      output = ""
      errorOutput = ""
      root.applyYoutubeSort(exitCode !== 0, finished)
    }
  }

  RadioProcess {
    id: worldExpandProcess
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.worldExpandOutput = text
    }
    onExited: function(exitCode) {
      var output = root.worldExpandOutput
      root.worldExpandOutput = ""
      if (!root.opened) return
      root.worldExpansionMisses += 1
      if (exitCode !== 0) {
        root.scheduleWorldExpansion(30000)
        return
      }

      var stations = null
      try {
        var parsed = JSON.parse(output || "[]")
        if (Array.isArray(parsed)) stations = parsed
      } catch (error) {
        stations = null
      }
      if (stations === null || stations.length === 0) {
        root.scheduleWorldExpansion(30000)
        return
      }

      var merged = RadioModel.mergeStations(
        root.worldStations, stations, root.worldStationLimit)
      var added = merged.length - root.worldStations.length
      if (added === 0) {
        root.scheduleWorldExpansion(10000)
        return
      }
      root.worldExpansionMisses = 0
      root.worldStations = merged
      if (root.mode === "world") root.setStationList("world", merged, true)
      root.scheduleWorldExpansion(1600)
    }
  }

  RadioProcess {
    id: volumeProcess
    property int submittedVolume: -1
    property string output: ""
    property string errorOutput: ""
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: volumeProcess.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: volumeProcess.errorOutput = text
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        if (root.pendingVolume === submittedVolume) {
          root.pendingVolume = -1
          root.playerVolume = root.reportedVolume
        } else {
          Qt.callLater(root.flushPlayerVolume)
        }
        root.playerError = "Could not change volume"
        return
      }

      root.statusReady = true
      root.playerError = ""
      if (root.pendingVolume === submittedVolume) {
        root.pendingVolume = -1
        root.playerVolume = root.reportedVolume
        return
      }
      Qt.callLater(root.flushPlayerVolume)
    }
  }

  RadioProcess {
    id: outputsProcess
    property string output: ""
    property string errorOutput: ""
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: outputsProcess.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: outputsProcess.errorOutput = text
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.outputsError = "Audio outputs are unavailable"
        root.setAudioOutputs([])
        return
      }
      var parsed = null
      try {
        var document = JSON.parse(outputsProcess.output || "{}")
        if (document && Array.isArray(document.outputs)) parsed = document.outputs
      } catch (error) {
        parsed = null
      }
      if (parsed === null) {
        root.outputsError = "Audio outputs are unavailable"
        root.setAudioOutputs([])
        return
      }
      root.setAudioOutputs(parsed.filter(function(row) {
        return row && typeof row === "object"
          && /^[A-Za-z0-9._:+-]{1,160}$/.test(String(row.id || ""))
      }).map(function(row) {
        return {
          id: String(row.id),
          label: String(row.label || row.id).replace(/[\r\n\t]+/g, " ").slice(0, 160)
        }
      }))
      root.outputsError = ""
    }
  }

  RadioProcess {
    id: outputProcess
    property string output: ""
    property string errorOutput: ""
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: outputProcess.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: outputProcess.errorOutput = text
    }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.statusReady = true
        root.playerError = ""
        root.outputMenuOpen = false
        return
      }
      root.playerError = "Could not change audio output"
    }
  }

  RadioProcess {
    id: playerActionProcess
    property string action: ""
    property string output: ""
    property string errorOutput: ""
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: playerActionProcess.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: playerActionProcess.errorOutput = text
    }
    onExited: function(exitCode) {
      var canceled = playerActionProcess.action === "play"
        && (root.playCancellationRequested
          || root.activePlayGeneration !== root.playerGeneration())
      root.playCancellationRequested = false
      if (exitCode !== 0 && !canceled) {
        root.playerError = playerActionProcess.action === "play"
          ? "Could not play this station" : "Player action failed"
      }
      if (exitCode === 0) root.statusReady = true
      Qt.callLater(root.playPendingStation)
    }
  }

  RadioProcess {
    id: stopProcess
    property string output: ""
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: stopProcess.output = text
    }
    onExited: function(exitCode) {
      var state = null
      if (exitCode !== 0) root.playerError = "Could not stop the player"
      else {
        // Apply Stop's acknowledgment before releasing newer playback requests.
        state = root.applyPlayerState(stopProcess.output)
        root.statusReady = true
      }
      var generation = root.playerGeneration()
      // Only this Stop's increment can preserve requests made while it was running.
      var canceledGeneration = state && state.stopGeneration === generation
        ? state.canceledGeneration : null
      if (root.pendingPlayStation && root.pendingPlayGeneration === canceledGeneration)
        root.pendingPlayGeneration = generation
      if (root.randomPlaybackPending && root.randomPlayGeneration === canceledGeneration)
        root.randomPlayGeneration = generation
      if (root.pendingPlayStation && root.pendingPlayGeneration !== generation)
        root.cancelPendingPlay()
      if (root.randomPlaybackPending && root.randomPlayGeneration !== generation)
        root.randomPlaybackPending = false
      root.localStopStatusPending = false
      Qt.callLater(root.playPendingStation)
    }
  }

  RadioProcess {
    id: stateProcess
    property string action: ""
    property string output: ""
    property string errorOutput: ""
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: stateProcess.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: stateProcess.errorOutput = text
    }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        if (stateProcess.action === "get") {
          var mutationError = root.localError === "Favorite could not be updated"
            || root.localError === "Listening history could not be updated" ? root.localError : ""
          root.applyLocalState(output)
          if (mutationError && !root.localError) root.localError = mutationError
          root.refreshLocalSelection()
        } else {
          if (root.localError === "Favorite could not be updated") root.localError = ""
          root.localReloadPending = true
        }
      } else {
        root.localError = stateProcess.action === "favorite"
          ? "Favorite could not be updated" : "Saved stations could not be loaded"
      }

      if (root.pendingFavoriteRequests.length > 0) {
        Qt.callLater(root.startNextFavorite)
        return
      }
      if (root.localReloadPending) root.requestLocalStateReload()
    }
  }

  RadioProcess {
    id: historyProcess
    property string output: ""
    property string errorOutput: ""
    command: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: historyProcess.output = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: historyProcess.errorOutput = text
    }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        if (root.localError === "Listening history could not be updated") root.localError = ""
        root.localReloadPending = true
      } else {
        root.localError = "Listening history could not be updated"
      }

      if (root.pendingRecentRequest) {
        Qt.callLater(root.startRecordPlayed)
        return
      }
      if (root.localReloadPending) root.requestLocalStateReload()
    }
  }

  Timer {
    id: searchDebounce
    interval: 300
    repeat: false
    onTriggered: root.startFetch("search", String(searchField.text || "").trim())
  }

  Timer {
    id: worldExpandTimer
    interval: 1600
    repeat: false
    onTriggered: {
      if (!root.opened || worldExpandProcess.running
          || root.worldStations.length >= root.worldStationLimit) return
      root.worldExpandOutput = ""
      worldExpandProcess.command = [root.fetchPath, "world-more"]
      worldExpandProcess.running = true
    }
  }

  Timer {
    id: windowSetupReloadTimer
    interval: 100
    repeat: false
    onTriggered: root.registerWindowSetup()
  }

  Timer {
    id: windowRevealTimer
    interval: 50
    repeat: false
    onTriggered: {
      if (panel.visible && panel.backingWindowVisible) root.windowFrameReady = true
    }
  }

  Timer {
    id: volumeTimer
    interval: 90
    repeat: false
    onTriggered: root.flushPlayerVolume()
  }

  Component.onCompleted: {
    registerWindowSetup()
    statusInitProcess.command = [playerPath, "status"]
    statusInitProcess.running = true
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) { root.handleHyprlandEvent(event) }
  }

  FloatingWindow {
    id: panel
    visible: false
    title: "Radio Atlas"
    color: root.background
    implicitWidth: root.preferredWidth
    implicitHeight: root.preferredHeight
    minimumSize: Qt.size(Math.min(Style.space(800), root.preferredWidth), Math.min(Style.space(560), root.preferredHeight))
    HyprlandWindow.opacity: root.windowFrameReady ? 1 : 0

    onVisibleChanged: {
      if (visible) root.scheduleWindowReveal()
      if (!visible && root.opened) root.dismiss()
    }
    onBackingWindowVisibleChanged: root.scheduleWindowReveal()
    onWidthChanged: root.scheduleWindowReveal()
    onHeightChanged: root.scheduleWindowReveal()

    BorderSurface {
      id: card
      anchors.fill: parent
      color: root.background
      // Theme [menu] border is bright; keep the window edge subtle so the globe reads flush.
      borderSpec: Border.flat(root.faint, 1)
      radius: Style.cornerRadius

      Keys.priority: Keys.AfterItem
      Keys.onPressed: function(event) {
        if (root.outputMenuOpen && event.key === Qt.Key_Escape) {
          root.outputMenuOpen = false
          keyCatcher.forceActiveFocus()
          event.accepted = true
          return
        }

        if (searchField.activeFocus) {
          if (event.key === Qt.Key_Escape) {
            if (searchField.text) {
              searchField.clear()
              if (root.mode === "youtube") root.showYoutubeLibrary()
              else root.showWorld()
            }
            else keyCatcher.forceActiveFocus()
            event.accepted = true
          }
          return
        }

        if (root.helpVisible) {
          if (event.key === Qt.Key_Escape || root.isHelpKey(event)) {
            root.toggleControls()
            event.accepted = true
          }
          return
        }

        if (event.key === Qt.Key_Escape) {
          if (root.mode === "youtube" && root.youtubeView === "playlist")
            root.leaveYoutubePlaylist()
          else if (root.mode === "youtube" && root.youtubeView !== "library")
            root.showYoutubeLibrary()
          else
            root.dismiss()
          event.accepted = true
        } else if (root.isHelpKey(event)) {
          root.toggleControls()
          event.accepted = true
        } else if (event.key === Qt.Key_Slash) {
          searchField.forceActiveFocus()
          searchField.selectAll()
          event.accepted = true
        } else if (event.key === Qt.Key_Up) {
          root.moveSelection(-1)
          event.accepted = true
        } else if (event.key === Qt.Key_Down) {
          root.moveSelection(1)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          root.playSelected()
          event.accepted = true
        } else if (event.key === Qt.Key_Space) {
          if (root.playerRunning) root.playerAction("toggle")
          else root.playSelected()
          event.accepted = true
        } else if (event.key === Qt.Key_R) {
          root.tuneRandom()
          event.accepted = true
        } else if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal) {
          root.changePlayerVolume(5)
          event.accepted = true
        } else if (event.key === Qt.Key_Minus) {
          root.changePlayerVolume(-5)
          event.accepted = true
        } else if (event.key === Qt.Key_M) {
          root.playerAction("mute")
          event.accepted = true
        } else if (event.key === Qt.Key_S && root.mode === "youtube" && root.selectedStation
            && root.selectedStation.source === "youtube"
            && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
          root.startYoutubeRadio(root.selectedStation)
          event.accepted = true
        } else if (event.key === Qt.Key_H && root.mode === "youtube"
            && root.youtubeView === "library") {
          root.toggleYoutubeShowAll()
          event.accepted = true
        } else if (event.key === Qt.Key_F && root.selectedStation && root.mode !== "youtube") {
          root.toggleFavorite(root.selectedStation.uuid)
          event.accepted = true
        }
      }

      MouseArea {
        id: cardMouse
        anchors.fill: parent
        onClicked: keyCatcher.forceActiveFocus()
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        z: 1
      }

      Item {
        id: header
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.headerHeight
        z: 2

        Text {
          id: title
          anchors.left: parent.left
          anchors.leftMargin: root.edgeInset
          anchors.right: searchField.left
          anchors.rightMargin: Style.spacing.sm
          anchors.verticalCenter: parent.verticalCenter
          text: "RADIO ATLAS"
          textFormat: Text.PlainText
          color: root.foreground
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.heading
          font.bold: true
          elide: Text.ElideRight
        }

        SearchField {
          id: searchField
          anchors.right: randomButton.left
          anchors.rightMargin: Style.spacing.sm
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(Style.space(330), card.width * 0.32)
          placeholderText: root.mode === "youtube"
            ? "Search YouTube Music" : "Search station, country, or genre"
          maximumLength: 128
          foreground: root.foreground
          accent: root.accent
          onTextEdited: {
            if (root.mode === "youtube") return
            if (!root.previewSearch(text)) return
            searchDebounce.restart()
          }
          onAccepted: {
            searchDebounce.stop()
            root.search(text)
          }
          onAlternateAccepted: {
            searchDebounce.stop()
            if (root.mode === "youtube") root.startYoutubeSearchRadio(text)
            else root.search(text)
          }
        }

        Button {
          id: randomButton
          anchors.right: helpButton.left
          anchors.rightMargin: Style.spacing.xs
          anchors.verticalCenter: parent.verticalCenter
          iconText: "\uf074"
          tooltipText: "Tune randomly (R)"
          focusable: true
          foreground: root.foreground
          accent: root.accent
          onClicked: root.tuneRandom()
        }

        Button {
          id: helpButton
          anchors.right: closeButton.left
          anchors.rightMargin: Style.spacing.xs
          anchors.verticalCenter: parent.verticalCenter
          text: "?"
          implicitWidth: randomButton.implicitWidth
          implicitHeight: randomButton.implicitHeight
          tooltipText: root.helpVisible ? "Hide controls (?)" : "Show controls (?)"
          selected: root.helpVisible
          focusable: true
          foreground: root.foreground
          accent: root.accent
          Accessible.role: Accessible.Button
          Accessible.name: tooltipText
          onClicked: root.toggleControls()
        }

        Button {
          id: closeButton
          anchors.right: parent.right
          anchors.rightMargin: root.edgeInset
          anchors.verticalCenter: parent.verticalCenter
          iconText: "\uf00d"
          tooltipText: "Close"
          focusable: true
          foreground: root.foreground
          accent: root.accent
          onClicked: root.dismiss()
        }

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 1
          color: root.faint
        }
      }

      Item {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        visible: !root.helpVisible
        z: 2

        Item {
          id: mapPane
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.right: sidebar.left

          Globe {
            id: globe
            anchors.fill: parent
            visible: root.mode !== "youtube"
            // Equal inset on all sides so the globe doesn't merge with the window border.
            anchors.margins: root.edgeInset
            countries: root.countries
            worldCountries: root.worldCountries
            stations: root.currentGeoStations
            selectedStation: root.playingStation || root.selectedStation
            activeCountryCode: root.activeCountryCode
            backgroundColor: root.mapBackground
            sphereColor: root.mapSphere
            landColor: root.mapLand
            gridColor: root.mapGrid
            outlineColor: root.lightTheme ? "#3c4247" : "#9099a3"
            signalColor: root.lightTheme ? "#202428" : "#d9dee3"
            accentColor: root.accent
            textColor: root.foreground
            fontFamily: Style.font.menuFamily
            tooltipFontSize: Style.font.bodySmall
            tooltipDetailFontSize: Style.font.caption
            onInteractionStarted: {
              root.keyboardSelectionVisible = false
              keyCatcher.forceActiveFocus()
            }
            onPointerMoved: root.keyboardSelectionVisible = false
            onStationActivated: function(station) { root.activateMapStation(station) }
            onCountryActivated: function(code, name) { root.browseCountry(code, name) }
          }

          Item {
            id: youtubePane
            anchors.fill: parent
            anchors.margins: root.edgeInset
            visible: root.mode === "youtube"
            clip: true
            readonly property var row: root.youtubeDetailRow
            readonly property bool isPlaylist: !!row && row.source === "youtube-playlist"
            readonly property string rowMeta: {
              if (!row) return ""
              var parts = [RadioModel.youtubeDescription(row)]
              if (root.youtubeView === "playlist" && root.youtubePlaylistName)
                parts.push(root.youtubePlaylistName)
              return parts.filter(function(part) { return part !== "" }).join(" · ")
            }

            Rectangle {
              id: youtubeArtworkFrame
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: Math.max(Style.space(150), Math.min(parent.height * 0.54, width * 9 / 16))
              radius: Style.cornerRadius
              color: root.mapSphere
              border.color: root.faint
              border.width: 1
              clip: true

              Image {
                id: youtubeArtwork
                anchors.fill: parent
                source: root.youtubeArtworkSource
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                smooth: true
                sourceSize.width: Math.max(1, Math.round(width))
                sourceSize.height: Math.max(1, Math.round(height))
              }

              Text {
                anchors.centerIn: parent
                width: parent.width - Style.spacing.panelPadding * 2
                visible: youtubeArtwork.status !== Image.Ready
                text: root.youtubeLoading ? "LOADING FROM YOUTUBE" : "YOUTUBE MUSIC"
                textFormat: Text.PlainText
                color: root.dim
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
              }
            }

            Button {
              id: youtubeBackButton
              visible: root.youtubeView !== "library"
              anchors.right: youtubeArtworkFrame.right
              anchors.top: youtubeArtworkFrame.top
              anchors.rightMargin: Style.spacing.sm
              anchors.topMargin: Style.spacing.sm
              text: "Library"
              tooltipText: "Back to your YouTube playlists"
              focusable: true
              foreground: root.foreground
              background: root.background
              bordered: true
              accent: root.accent
              fontSize: Style.font.caption
              onClicked: root.showYoutubeLibrary()
            }

            Text {
              id: youtubeDetailTitle
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: youtubeArtworkFrame.bottom
              anchors.topMargin: Style.spacing.md
              text: youtubePane.row ? RadioModel.cleanText(youtubePane.row.name) : "YouTube Music"
              textFormat: Text.PlainText
              color: root.foreground
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.heading
              font.bold: true
              wrapMode: Text.Wrap
              maximumLineCount: 2
              elide: Text.ElideRight
            }

            Text {
              id: youtubeDetailMeta
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: youtubeDetailTitle.bottom
              anchors.topMargin: Style.spacing.xs
              text: root.youtubeRadioPending ? "Starting radio…"
                : (youtubePane.row ? youtubePane.rowMeta
                  : (root.youtubeLoading ? "Loading your library…"
                    : "Search above or choose a playlist."))
              textFormat: Text.PlainText
              color: root.dim
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
              maximumLineCount: 2
              elide: Text.ElideRight
            }

            Text {
              id: youtubeDetailHint
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              text: youtubePane.isPlaylist ? "Press Enter to open this playlist"
                : (youtubePane.row && youtubePane.row.source === "youtube"
                  ? "Press Enter to play this track"
                  : "Choose a playlist or search YouTube Music")
              textFormat: Text.PlainText
              color: root.dim
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          Rectangle {
            id: zoomControls
            visible: root.mode !== "youtube"
            anchors.right: parent.right
            anchors.rightMargin: root.overlaySideInset
            anchors.bottom: signalCount.top
            anchors.bottomMargin: root.overlayInset
            width: Style.space(34)
            height: Style.space(69)
            radius: Style.cornerRadius
            color: root.background
            border.color: root.faint
            border.width: 1
            z: 2

            Accessible.role: Accessible.Pane
            Accessible.name: "Zoom controls"

            // Keep disabled controls from passing clicks to stations underneath.
            MouseArea {
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton
            }

            Button {
              id: zoomInButton
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              height: Style.space(34)
              iconText: "\uf067"
              tooltipText: "Zoom in"
              focusable: true
              foreground: globe.canZoomIn ? root.foreground : root.dim
              accent: root.accent
              opacity: globe.canZoomIn ? 1.0 : 0.4
              enabled: globe.canZoomIn
              radius: zoomControls.radius
              bottomLeftRadius: 0
              bottomRightRadius: 0
              background: "transparent"
              horizontalPadding: 0
              verticalPadding: 0
              Accessible.role: Accessible.Button
              Accessible.name: "Zoom in"
              Accessible.onPressAction: if (enabled) clicked()
              onClicked: {
                globe.zoomIn()
                keyCatcher.forceActiveFocus()
              }
            }

            Rectangle {
              id: zoomDivider
              anchors.top: zoomInButton.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: root.faint
            }

            Button {
              id: zoomOutButton
              anchors.top: zoomDivider.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              iconText: "\uf068"
              tooltipText: "Zoom out"
              focusable: true
              foreground: globe.canZoomOut ? root.foreground : root.dim
              accent: root.accent
              opacity: globe.canZoomOut ? 1.0 : 0.4
              enabled: globe.canZoomOut
              radius: zoomControls.radius
              topLeftRadius: 0
              topRightRadius: 0
              background: "transparent"
              horizontalPadding: 0
              verticalPadding: 0
              Accessible.role: Accessible.Button
              Accessible.name: "Zoom out"
              Accessible.onPressAction: if (enabled) clicked()
              onClicked: {
                globe.zoomOut()
                keyCatcher.forceActiveFocus()
              }
            }
          }

          Text {
            id: mapHint
            visible: root.mode !== "youtube"
            anchors.left: parent.left
            anchors.leftMargin: root.overlaySideInset
            anchors.right: signalCount.left
            anchors.rightMargin: Style.spacing.md
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.overlayInset
            text: root.fetchError || root.localError
              ? root.fetchError || root.localError
              : (root.activeCountryName
                ? root.activeCountryName + " · click another country to browse"
                : "Drag or flick to spin · wheel to zoom · click a signal or country")
            textFormat: Text.PlainText
            color: root.fetchError || root.localError ? root.urgent : root.dim
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          // Caption text sits on its line box, so the visible bottom gap includes the
          // descent; side insets add the same amount so all edges read equal.
          FontMetrics {
            id: overlayMetrics
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            id: signalCount
            visible: root.mode !== "youtube"
            anchors.right: parent.right
            anchors.rightMargin: root.overlaySideInset
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.overlayInset
            text: root.currentGeoStations.length + " signals"
            textFormat: Text.PlainText
            color: root.dim
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
          }
        }

        Rectangle {
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.right: sidebar.left
          width: 1
          color: root.faint
        }

        Item {
          id: sidebar
          width: root.sidebarWidth
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.bottom: parent.bottom

          Item {
            id: tabs
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Style.spacing.controlHeight + root.edgeInset * 2

            Row {
              id: tabRow
              anchors.left: parent.left
              anchors.leftMargin: root.edgeInset
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.xs

              Button {
                id: worldTab
                text: "World"
                selected: root.mode === "world"
                focusable: true
                foreground: root.foreground
                accent: root.accent
                fontSize: Style.font.caption
                onClicked: root.showWorld()
              }
              Button {
                id: favoritesTab
                text: "Favorites"
                selected: root.mode === "favorites"
                focusable: true
                foreground: root.foreground
                accent: root.accent
                fontSize: Style.font.caption
                onClicked: root.showFavorites()
              }
              Button {
                id: recentTab
                text: "Recent"
                selected: root.mode === "recent"
                focusable: true
                foreground: root.foreground
                accent: root.accent
                fontSize: Style.font.caption
                onClicked: root.showRecent()
              }
              Button {
                id: youtubeTab
                text: "YouTube"
                selected: root.mode === "youtube"
                focusable: true
                foreground: root.foreground
                accent: root.accent
                fontSize: Style.font.caption
                onClicked: root.showYoutube()
              }
            }

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              height: 1
              color: root.faint
            }

            // Always-visible active tab marker; Button fill is overridden by hover/focus.
            Rectangle {
              readonly property Item tab: root.mode === "favorites" ? favoritesTab
                : root.mode === "recent" ? recentTab
                : root.mode === "youtube" ? youtubeTab : worldTab
              x: tabRow.x + tab.x
              width: tab.width
              anchors.bottom: parent.bottom
              height: 2
              color: root.accent
              z: 1
            }
          }

          ListView {
            id: stationList
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: tabs.bottom
            anchors.bottom: playerPanel.top
            clip: true
            model: root.displayStations
            currentIndex: root.selectedIndex
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 500
            interactive: !root.outputMenuOpen

            QQC.ScrollBar.vertical: QQC.ScrollBar {}

            HoverHandler {
              parent: stationList
              property point lastPosition: Qt.point(-1, -1)
              onHoveredChanged: if (!hovered) lastPosition = Qt.point(-1, -1)
              onPointChanged: {
                // Scrolling changes local hover coordinates without moving the pointer.
                var position = point.scenePosition
                if (!hovered || (position.x === lastPosition.x
                    && position.y === lastPosition.y)) return
                lastPosition = position
                position = stationList.mapFromItem(null, position.x, position.y)
                var row = stationList.itemAt(position.x + stationList.contentX,
                  position.y + stationList.contentY)
                if (stationList.interactive && row && position.x < row.selectionWidth
                    && (row.index !== root.selectedIndex || root.keyboardSelectionVisible))
                  root.setSelection(row.index)
              }
            }

            delegate: Rectangle {
              id: stationRow
              required property var modelData
              required property int index
              readonly property real selectionWidth: rowMouse.width

              width: stationList.width
              height: Style.space(64)
              color: root.playingStationUuid === stationRow.modelData.uuid
                ? Style.selectedFillFor(root.foreground, root.accent)
                : (rowMouse.containsMouse
                  ? Style.hoverFillFor(root.foreground, root.accent)
                  : "transparent")

              Accessible.name: modelData.name + ", " + (root.mode === "youtube"
                ? RadioModel.youtubeDetails(modelData) : RadioModel.stationMeta(modelData))
              Accessible.role: Accessible.ListItem
              Accessible.selected: root.selectedIndex === index
              Accessible.onPressAction: {
                root.setSelection(stationRow.index)
                root.playSelected()
              }

              Rectangle {
                visible: root.playingStationUuid === stationRow.modelData.uuid
                  || (root.keyboardSelectionVisible && root.selectedIndex === stationRow.index)
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 2
                color: root.accent
                z: 1
              }

              Rectangle {
                anchors.fill: parent
                visible: root.keyboardSelectionVisible
                  && root.selectedIndex === stationRow.index
                  && root.playingStationUuid !== stationRow.modelData.uuid
                  && !rowMouse.containsMouse
                color: "transparent"
                border.color: root.accent
                border.width: 1
              }

              Text {
                anchors.left: parent.left
                anchors.leftMargin: root.edgeInset
                anchors.right: favoriteButton.left
                anchors.rightMargin: Style.spacing.sm
                anchors.top: parent.top
                anchors.topMargin: Style.space(10)
                text: RadioModel.cleanText(stationRow.modelData.name)
                horizontalAlignment: Text.AlignLeft
                textFormat: Text.PlainText
                color: root.foreground
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                font.bold: root.playingStationUuid === stationRow.modelData.uuid
                elide: Text.ElideRight
              }

              Text {
                anchors.left: parent.left
                anchors.leftMargin: root.edgeInset
                anchors.right: favoriteButton.left
                anchors.rightMargin: Style.spacing.sm
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Style.space(9)
                text: root.mode === "youtube"
                  ? RadioModel.youtubeDetails(stationRow.modelData)
                  : RadioModel.stationDetails(stationRow.modelData, 2)
                horizontalAlignment: Text.AlignLeft
                textFormat: Text.PlainText
                color: root.dim
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }

              Button {
                id: favoriteButton
                anchors.right: parent.right
                anchors.rightMargin: root.edgeInset
                anchors.verticalCenter: parent.verticalCenter
                visible: root.mode !== "youtube"
                iconText: root.isFavorite(stationRow.modelData.uuid) ? "\uf005" : "\uf006"
                tooltipText: root.isFavorite(stationRow.modelData.uuid) ? "Remove favorite" : "Add favorite"
                foreground: root.isFavorite(stationRow.modelData.uuid)
                  ? root.favoriteColor : root.foreground
                accent: root.accent
                onClicked: root.toggleFavorite(stationRow.modelData.uuid)
              }

              MouseArea {
                id: rowMouse
                anchors.left: parent.left
                anchors.right: favoriteButton.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.setSelection(stationRow.index)
                  root.playSelected()
                  keyCatcher.forceActiveFocus()
                }
              }

              Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: root.faint
              }
            }

            Text {
              anchors.centerIn: parent
              width: parent.width - Style.spacing.panelPadding * 2
              visible: (!root.sourceLoading || !root.remoteMode)
                && root.displayStations.length === 0
              text: root.emptyStateText()
              textFormat: Text.PlainText
              color: root.fetchError || root.localError ? root.urgent : root.dim
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.Wrap
            }

            Text {
              anchors.centerIn: parent
              visible: root.sourceLoading && root.remoteMode
                && root.displayStations.length === 0
              text: root.mode === "youtube" ? "LOADING FROM YOUTUBE" : "LOADING STATIONS"
              textFormat: Text.PlainText
              color: root.dim
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            id: playerPanel
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Math.max(Style.space(126), Math.max(stationLogo.visible ? stationLogo.height : 0,
                nowPlaying.height + (trackLine.visible ? Math.ceil(trackLine.font.pixelSize * 1.4) + Style.spacing.xxs : 0)
                + playerStatus.height + Style.spacing.xs)
              + playerControls.implicitHeight + root.edgeInset * 3 + Style.spacing.md)
            // Subtle tint + stronger divider so the block reads apart from the list.
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.04)

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: 1
              color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.2)
            }

            Rectangle {
              id: stationLogo
              // Only shown once a real logo has loaded; otherwise the name takes its place.
              visible: root.playerRunning && !root.playerStopped && stationLogoImage.status === Image.Ready
              anchors.left: parent.left
              anchors.leftMargin: root.edgeInset
              anchors.top: parent.top
              anchors.topMargin: root.edgeInset * 2
              width: Style.space(38)
              height: width
              radius: Style.cornerRadius
              clip: true
              color: "transparent"

              Image {
                id: stationLogoImage
                anchors.fill: parent
                source: root.playingLogoPath
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: true
                smooth: true
                sourceSize.width: width * 2
                sourceSize.height: height * 2
              }
            }

            Text {
              id: nowPlaying
              horizontalAlignment: Text.AlignLeft
              anchors.left: stationLogo.visible ? stationLogo.right : parent.left
              anchors.leftMargin: Style.spacing.md
              anchors.right: playingFavoriteButton.left
              anchors.rightMargin: Style.spacing.xs
              anchors.top: parent.top
              anchors.topMargin: root.edgeInset * 2
              text: root.playerRunning && !root.playerStopped
                ? (root.playingStationName || root.playerTitle || "Unknown station")
                : "Nothing playing"
              textFormat: Text.PlainText
              color: root.foreground
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.body
              font.bold: root.playerRunning
              elide: Text.ElideRight
            }

            Text {
              id: trackLine
              horizontalAlignment: Text.AlignLeft
              anchors.left: nowPlaying.left
              anchors.right: nowPlaying.right
              anchors.top: nowPlaying.bottom
              anchors.topMargin: Style.spacing.xxs
              visible: root.playerRunning && !root.playerStopped && root.playingTrackParts.title !== ""
              text: root.playingTrackParts.artist
                ? root.playingTrackParts.title + " · " + root.playingTrackParts.artist
                : root.playingTrackParts.title
              textFormat: Text.PlainText
              color: root.foreground

              MouseArea {
                id: trackCopyMouse
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.min(parent.width, parent.implicitWidth)
                enabled: parent.visible && root.trackCopyText !== ""
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                activeFocusOnTab: true
                // A disabled MouseArea keeps focus and would swallow Space and Enter.
                onEnabledChanged: if (!enabled && activeFocus) keyCatcher.forceActiveFocus()
                Accessible.role: Accessible.Button
                Accessible.name: (root.trackCopied ? "Copied: " : "Copy: ") + root.trackCopyText
                Accessible.onPressAction: root.copyTrack()
                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                      || event.key === Qt.Key_Space) {
                    root.copyTrack()
                    event.accepted = true
                  }
                }
                onClicked: root.copyTrack()

                BorderOverlay {
                  borderSpec: trackCopyMouse.activeFocus
                    ? Border.controlSpec("focus", root.foreground, root.accent) : Border.none()
                }

                PanelToolTip {
                  visible: trackCopyMouse.containsMouse || root.trackCopied
                  text: (root.trackCopied ? "Copied: " : "Copy: ") + root.trackCopyText
                  delay: root.trackCopied ? 0 : 400
                }
              }
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }

            Text {
              id: playerStatus
              horizontalAlignment: Text.AlignLeft
              anchors.left: nowPlaying.left
              anchors.right: nowPlaying.right
              anchors.top: trackLine.visible ? trackLine.bottom : nowPlaying.bottom
              anchors.topMargin: Style.spacing.xs
              text: root.playerError
                ? root.playerError
                : root.streamError ? root.streamError + " · Play to retry, or Next"
                : (!root.playerRunning
                  ? (root.mode === "youtube" ? "Choose a track to begin" : "Choose a signal to begin")
                : (root.playerStopped ? "Stopped" : root.playerPaused ? "Paused" : "Live")
                  + (root.playlistCount > 1 ? " · " + root.playlistCount
                    + (root.playingYoutube ? " tracks queued" : " stations queued") : ""))
              textFormat: Text.PlainText
              color: root.playerError || root.streamError ? root.urgent : root.dim
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            Button {
              id: playingFavoriteButton
              anchors.right: parent.right
              anchors.rightMargin: root.edgeInset
              anchors.top: parent.top
              anchors.topMargin: root.edgeInset * 2
              visible: root.playerRunning && root.playingStationUuid !== ""
                && !root.playingYoutube
              iconText: root.isFavorite(root.playingStationUuid) ? "\uf005" : "\uf006"
              tooltipText: root.isFavorite(root.playingStationUuid)
                ? "Remove playing station from favorites"
                : "Add playing station to favorites"
              focusable: true
              foreground: root.isFavorite(root.playingStationUuid)
                ? root.favoriteColor : root.foreground
              accent: root.accent
              Accessible.role: Accessible.Button
              Accessible.name: tooltipText
              onClicked: root.toggleFavorite(root.playingStationUuid)
            }

            GridLayout {
              id: playerControls
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.leftMargin: root.edgeInset
              anchors.rightMargin: root.edgeInset
              anchors.bottomMargin: root.edgeInset
              columns: width < transportControls.implicitWidth
                + outputControls.implicitWidth - volumeSlider.Layout.preferredWidth
                + volumeSlider.Layout.minimumWidth + columnSpacing ? 1 : 2
              columnSpacing: Style.spacing.xs + Style.spacing.md
              rowSpacing: Style.spacing.xs

              Row {
                id: transportControls
                Layout.alignment: Qt.AlignLeft | Qt.AlignBottom
                spacing: Style.spacing.xs

                Button {
                  iconText: "\uf048"
                  implicitWidth: playerIconMetrics.buttonWidth
                  implicitHeight: playerIconMetrics.buttonHeight
                  tooltipText: "Previous station"
                  enabled: root.playerRunning && !root.playerActionBusy
                  focusable: true
                  foreground: root.foreground
                  accent: root.accent
                  onClicked: root.playerAction("previous")
                }
                Button {
                  iconText: root.playerRunning && !root.playerStopped && !root.playerPaused ? "\uf04c" : "\uf04b"
                  implicitWidth: playerIconMetrics.buttonWidth
                  implicitHeight: playerIconMetrics.buttonHeight
                  tooltipText: root.streamError ? "Retry station"
                    : root.playerRunning && !root.playerStopped && !root.playerPaused ? "Pause" : "Play"
                  enabled: !root.playerActionBusy
                  focusable: true
                  foreground: root.foreground
                  accent: root.accent
                  onClicked: root.playerRunning ? root.playerAction("toggle") : root.playSelected()
                }
                Button {
                  iconText: "\uf051"
                  implicitWidth: playerIconMetrics.buttonWidth
                  implicitHeight: playerIconMetrics.buttonHeight
                  tooltipText: "Next station"
                  enabled: root.playerRunning && !root.playerActionBusy
                  focusable: true
                  foreground: root.foreground
                  accent: root.accent
                  onClicked: root.playerAction("next")
                }
                Button {
                  iconText: "\uf04d"
                  implicitWidth: playerIconMetrics.buttonWidth
                  implicitHeight: playerIconMetrics.buttonHeight
                  tooltipText: "Stop"
                  enabled: (root.playerRunning || root.playPreparing || root.randomPlaybackPending)
                    && !stopProcess.running
                    && !root.playCancellationRequested
                    && (!playerActionProcess.running || root.playPreparing)
                  focusable: true
                  foreground: root.foreground
                  accent: root.accent
                  onClicked: root.stopPlayer()
                }
              }

              RowLayout {
                id: outputControls
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignRight | Qt.AlignBottom
                spacing: Style.spacing.xs

                Button {
                  id: muteButton
                  iconText: root.playerMuted || root.playerVolume === 0 ? "\uf026" : "\uf028"
                  implicitWidth: playerIconMetrics.muteWidth
                  implicitHeight: playerIconMetrics.buttonHeight

                  // Fixed widths: transport buttons share the widest transport icon and
                  // mute uses its wider state, so toggling icons never shifts the row.
                  Item {
                    id: playerIconMetrics
                    visible: false
                    readonly property real buttonWidth: Math.max(metricPlay.implicitWidth, metricPause.implicitWidth,
                      metricPrevious.implicitWidth, metricNext.implicitWidth, metricStop.implicitWidth)
                    readonly property real muteWidth: Math.max(metricMuted.implicitWidth, metricVolume.implicitWidth)
                    readonly property real buttonHeight: Math.max(metricPlay.implicitHeight, metricVolume.implicitHeight,
                      metricOutput.implicitHeight)
                    Button { id: metricPlay; iconText: "\uf04b"; focusable: true }
                    Button { id: metricPause; iconText: "\uf04c"; focusable: true }
                    Button { id: metricPrevious; iconText: "\uf048"; focusable: true }
                    Button { id: metricNext; iconText: "\uf051"; focusable: true }
                    Button { id: metricStop; iconText: "\uf04d"; focusable: true }
                    Button { id: metricMuted; iconText: "\uf026"; focusable: true }
                    Button { id: metricVolume; iconText: "\uf028"; focusable: true }
                    Button { id: metricOutput; iconText: "\uf0a1"; focusable: true }
                  }
                  tooltipText: root.playerMuted ? "Unmute" : "Mute (M)"
                  active: root.playerMuted
                  enabled: root.playerRunning && !root.playerActionBusy
                  focusable: true
                  foreground: root.foreground
                  accent: root.accent
                  onClicked: root.playerAction("mute")
                }

                PanelSlider {
                  id: volumeSlider
                  Layout.fillWidth: true
                  Layout.minimumWidth: knobSize * 2
                  Layout.preferredWidth: Style.space(116)
                  minimum: 0
                  maximum: 100
                  step: 1
                  integer: true
                  value: root.playerVolume
                  trackColor: root.faint
                  fillColor: root.accent
                  knobColor: root.foreground
                  tickColor: root.background
                  enabled: !stopProcess.running
                  Accessible.name: "Radio volume"
                  onMoved: function(nextVolume) { root.setPlayerVolume(nextVolume) }
                  onRightClicked: root.playerAction("mute")

                  // Floating value label; outside the layout so nothing reflows.
                  Text {
                    id: volumePercent
                    visible: volumeSlider._hot || muteButton.hot
                    text: Math.round(volumeSlider.liveValue) + "%"
                    x: Math.max(0, Math.min(parent.width - width,
                      parent.width * volumeSlider.progress - width / 2))
                    anchors.bottom: parent.top
                    anchors.bottomMargin: Style.spacing.xxs
                    textFormat: Text.PlainText
                    color: root.dim
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Button {
                  id: outputButton
                  Layout.preferredHeight: playerIconMetrics.buttonHeight
                  Layout.leftMargin: Style.spacing.md
                  iconText: "\uf0a1"
                  tooltipText: root.playerOutput
                    ? "Audio output: " + root.outputLabel(root.playerOutput)
                    : "Choose audio output"
                  active: root.playerOutput !== ""
                  enabled: !stopProcess.running && !outputProcess.running
                  focusable: true
                  foreground: root.foreground
                  accent: root.accent
                  onClicked: root.toggleOutputMenu()
                }
              }
            }
          }

          MouseArea {
            visible: root.outputMenuOpen
            anchors.fill: parent
            z: 2
            onClicked: root.outputMenuOpen = false
          }

          Rectangle {
            id: outputMenu
            visible: root.outputMenuOpen
            onVisibleChanged: {
              if (!visible && outputList.activeFocus) keyCatcher.forceActiveFocus()
            }
            readonly property point buttonPosition: {
              sidebar.width
              sidebar.height
              outputControls.x
              outputControls.y
              return outputButton.mapToItem(
                sidebar, outputButton.width / 2, 0)
            }
            x: Math.max(Style.spacing.sm, Math.min(
              parent.width - width - Style.spacing.sm,
              buttonPosition.x - width / 2))
            y: buttonPosition.y - height - Style.spacing.xs
            z: 3
            width: Math.min(Style.space(300), parent.width - Style.spacing.md * 2)
            height: outputMenuColumn.implicitHeight + Style.spacing.md * 2
            radius: Style.cornerRadius
            color: root.background
            border.color: root.faint
            border.width: 1

            Accessible.role: Accessible.Pane
            Accessible.name: "Audio output"

            Column {
              id: outputMenuColumn
              anchors.top: parent.top
              anchors.topMargin: Style.spacing.md
              anchors.left: parent.left
              anchors.right: parent.right
              spacing: Style.spacing.xs

              Text {
                id: outputMenuTitle
                anchors.left: parent.left
                anchors.leftMargin: Style.spacing.xs
                text: "AUDIO OUTPUT"
                textFormat: Text.PlainText
                color: root.dim
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              ListView {
                id: outputList
                width: parent.width
                height: Math.min(contentHeight, Style.space(320), Math.max(0,
                  outputMenu.buttonPosition.y - Style.spacing.xs - Style.spacing.sm
                    - Style.spacing.md * 2 - outputMenuTitle.height - outputMenuColumn.spacing))
                model: root.outputChoices
                spacing: Style.spacing.xs
                // Retain output buttons so scrolling cannot reorder Tab traversal.
                // A fixed buffer: binding to contentHeight loops (the buffer creates
                // delegates, which changes contentHeight) and goes negative when empty.
                cacheBuffer: 10000
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                QQC.ScrollBar.vertical: QQC.ScrollBar {
                  policy: QQC.ScrollBar.AsNeeded
                }

                delegate: Button {
                  id: outputOption
                  required property int index
                  required property var modelData
                  width: ListView.view.width
                  leftAlign: true
                  text: outputOption.modelData.label
                  selected: outputOption.modelData.id === root.playerOutput
                  focusable: true
                  foreground: root.foreground
                  accent: root.accent
                  Accessible.role: Accessible.Button
                  Accessible.name: outputOption.modelData.label
                  onActiveFocusChanged: {
                    if (activeFocus) {
                      outputList.currentIndex = index
                      outputList.positionViewAtIndex(index, ListView.Contain)
                    }
                  }
                  onClicked: root.selectOutput(outputOption.modelData.id)
                }
              }

              Text {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.spacing.xs
                visible: root.audioOutputs.length === 0 && !outputsProcess.running
                text: root.outputsError || "No other audio outputs found"
                textFormat: Text.PlainText
                color: root.outputsError ? root.urgent : root.dim
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.Wrap
              }
            }
          }
        }
      }

      Flickable {
        id: controlsPane
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: card.borderLeft
        anchors.rightMargin: card.borderRight
        anchors.bottomMargin: card.borderBottom
        visible: root.helpVisible
        clip: true
        contentWidth: width
        contentHeight: Math.max(height, controlsContent.height + Style.spacing.panelPadding * 2)
        boundsBehavior: Flickable.StopAtBounds
        z: 2
        Accessible.role: Accessible.Pane
        Accessible.name: "Radio Atlas controls"

        Rectangle {
          parent: controlsPane
          anchors.fill: parent
          color: root.background
          z: -1
        }

        QQC.ScrollBar.vertical: QQC.ScrollBar {}

        Column {
          id: controlsContent
          anchors.horizontalCenter: parent.horizontalCenter
          y: Math.max(Style.spacing.panelPadding, (controlsPane.height - height) / 2)
          width: Math.min(parent.width - Style.spacing.panelPadding * 2, Style.space(920))
          height: implicitHeight
          spacing: Style.space(24)

          Text {
            text: "CONTROLS"
            textFormat: Text.PlainText
            color: root.foreground
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.heading
            font.bold: true
          }

          Grid {
            id: controlsColumns
            width: parent.width
            height: implicitHeight
            columns: width >= Style.space(640) ? 2 : 1
            columnSpacing: Style.space(72)
            rowSpacing: Style.space(24)

            Repeater {
              model: root.controlSections

              delegate: Column {
                id: controlSection
                required property var modelData
                width: (controlsColumns.width - controlsColumns.columnSpacing * (controlsColumns.columns - 1))
                  / controlsColumns.columns
                height: implicitHeight

                Text {
                  width: parent.width
                  height: Style.space(36)
                  text: controlSection.modelData.title
                  textFormat: Text.PlainText
                  color: root.dim
                  font.family: Style.font.menuFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  verticalAlignment: Text.AlignVCenter
                }

                Repeater {
                  model: controlSection.modelData.controls

                  delegate: Item {
                    required property var modelData
                    width: controlSection.width
                    height: Style.space(38)

                    Text {
                      id: controlInput
                      anchors.left: parent.left
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(controlSection.modelData.inputWidth)
                      text: modelData.input
                      textFormat: Text.PlainText
                      color: root.foreground
                      font.family: Style.font.menuFamily
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      elide: Text.ElideRight
                    }

                    Text {
                      anchors.left: controlInput.right
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      text: modelData.action
                      textFormat: Text.PlainText
                      color: root.dim
                      font.family: Style.font.menuFamily
                      font.pixelSize: Style.font.body
                      elide: Text.ElideRight
                    }

                    Rectangle {
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.bottom: parent.bottom
                      height: 1
                      color: root.faint
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
