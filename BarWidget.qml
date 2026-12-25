import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

BarWidget {
  id: root

  moduleName: "akshar.radio-atlas"

  property bool playerRunning: false
  property bool playerPaused: false
  property bool playerStopped: false
  property string streamError: ""
  property bool playerMuted: false
  property int playerVolume: 70
  property int reportedVolume: 70
  property int pendingVolume: -1
  property string playerTitle: ""
  property bool playingTv: false
  property bool statusReady: false
  property bool playerStateReady: false
  readonly property string playerPath: decodeURIComponent(Qt.resolvedUrl("radio-player").toString().replace(/^file:\/\//, ""))
  readonly property string statusPath: Quickshell.env("XDG_RUNTIME_DIR") + "/omarchy-radio-atlas/status.json"

  function singleLineText(value, limit) {
    return String(value || "").replace(/[\r\n\t]+/g, " ").slice(0, limit)
  }

  function safeTooltipText(value) {
    return root.singleLineText(value, 160).replace(/</g, "‹").replace(/>/g, "›")
  }

  function applyPlayerState(raw) {
    try {
      if (typeof raw !== "string" || raw.length > 65536) return
      var state = JSON.parse(raw || "{}")
      root.playerRunning = state.running === true
      root.playerPaused = state.paused === true
      root.playerStopped = state.stopped === true
      root.streamError = root.singleLineText(state.error || "", 200)
      root.playerMuted = state.muted === true
      var nextVolume = Math.round(Number(state.volume === undefined ? 70 : state.volume))
      root.reportedVolume = isFinite(nextVolume)
        ? Math.max(0, Math.min(100, nextVolume)) : 70
      if (root.pendingVolume < 0) root.playerVolume = root.reportedVolume
      root.playerTitle = root.singleLineText(
        state.title || (state.station && state.station.name) || "", 160)
      root.playingTv = !!state.station && state.station.kind === "tv"
      root.playerStateReady = true
    } catch (error) {
      return
    }
  }

  function runPlayerAction(action) {
    if (stopProcess.running) return
    var process = action === "stop" ? stopProcess : actionProcess
    if (process.running) return
    process.command = [root.playerPath, action]
    process.running = true
  }

  function changeVolume(delta) {
    if (delta === 0) return
    var current = pendingVolume >= 0 ? pendingVolume : playerVolume
    pendingVolume = Math.max(0, Math.min(100, current + (delta > 0 ? 5 : -5)))
    playerVolume = pendingVolume
    flushVolume()
  }

  function flushVolume() {
    if (volumeProcess.running || pendingVolume < 0) return
    volumeProcess.submittedVolume = pendingVolume
    volumeProcess.command = [playerPath, "volume", String(pendingVolume)]
    volumeProcess.running = true
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  FileView {
    path: root.statusReady ? root.statusPath : ""
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.applyPlayerState(text())
    onFileChanged: reload()
  }

  RadioProcess {
    id: statusInitProcess
    command: []
    onExited: function(exitCode) {
      if (exitCode === 0) root.statusReady = true
    }
  }

  RadioProcess {
    id: actionProcess
    command: []
    onExited: function(exitCode) {
      if (exitCode === 0) root.statusReady = true
    }
  }

  RadioProcess {
    id: stopProcess
    command: []
    onExited: function(exitCode) {
      if (exitCode === 0) root.statusReady = true
    }
  }

  RadioProcess {
    id: volumeProcess
    property int submittedVolume: -1
    command: []
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        if (root.pendingVolume === submittedVolume) {
          root.pendingVolume = -1
          root.playerVolume = root.reportedVolume
        } else {
          Qt.callLater(root.flushVolume)
        }
        return
      }

      root.statusReady = true
      if (root.pendingVolume === submittedVolume) {
        root.pendingVolume = -1
        root.playerVolume = root.reportedVolume
        return
      }
      Qt.callLater(root.flushVolume)
    }
  }

  Component.onCompleted: {
    statusInitProcess.command = [playerPath, "status"]
    statusInitProcess.running = true
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf0ac"
    active: root.playerRunning && !root.playerStopped && !root.playerPaused
    tooltipText: root.playerStopped ? (root.playingTv ? "TV stopped" : "Radio stopped")
      : root.playerRunning
      ? (root.streamError ? root.streamError + ": " : root.playerPaused ? (root.playingTv ? "TV paused: " : "Radio paused: ") : "Playing: ")
        + root.safeTooltipText(root.playerTitle)
        + " · " + (root.playerMuted ? "muted" : root.playerVolume + "%")
      : "Open Radio Atlas"

    onPressed: function(mouseButton) {
      if (!root.bar) return
      if (mouseButton === Qt.RightButton) {
        if (!root.playerStateReady) return
        if (actionProcess.running && actionProcess.command[1] === "resume") {
          root.runPlayerAction("stop")
          return
        }
        if (root.playerStopped) {
          root.runPlayerAction("toggle")
          return
        }
        root.runPlayerAction(root.playerRunning ? "stop" : "resume")
        return
      }
      if (mouseButton === Qt.MiddleButton) {
        root.bar.run("omarchy-shell shell summon akshar.radio-atlas '{\"action\":\"random\"}'")
        return
      }
      root.bar.run("omarchy-shell shell toggle akshar.radio-atlas")
    }

    onWheelMoved: function(delta) {
      root.changeVolume(delta)
    }
  }
}
