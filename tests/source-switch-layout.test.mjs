import assert from "node:assert/strict"
import { spawnSync } from "node:child_process"
import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import { fileURLToPath } from "node:url"
import { linkShellUi } from "./shell-fixture.mjs"

const source = fs.readFileSync(new URL("../RadioAtlas.qml", import.meta.url), "utf8")
const sourceSwitch = source.match(/          Rectangle \{\n            id: sourceSwitch\n[\s\S]*?\n          \}/)?.[0]
assert.ok(sourceSwitch, "Could not find the production Radio / TV switch")
const zoomControls = source.match(/          Rectangle \{\n            id: zoomControls\n[\s\S]*?\n          \}/)?.[0]
assert.ok(zoomControls, "Could not find the production zoom controls")
const shellDirectory = process.env.OMARCHY_SHELL_DIR || "/usr/share/omarchy/shell"
assert.ok(fs.existsSync(path.join(shellDirectory, "Ui/Button.qml")),
  "Set OMARCHY_SHELL_DIR to an Omarchy checkout’s shell directory")
const directory = fs.mkdtempSync(path.join(os.tmpdir(), "radio-atlas-source-switch-"))
const screenshot = process.env.RADIO_ATLAS_TEST_SCREENSHOT || ""

try {
  // Test the production switch with the real Omarchy button and theme.
  linkShellUi(directory, shellDirectory)
  fs.cpSync(fileURLToPath(new URL("./qml-imports/Quickshell", import.meta.url)),
    path.join(directory, "Quickshell"), { recursive: true })
  for (const name of ["Globe.qml", "RadioModel.js"])
    fs.copyFileSync(new URL("../" + name, import.meta.url), path.join(directory, name))
  fs.writeFileSync(path.join(directory, "tst_source_switch.qml"), `
import QtQuick
import QtTest
import qs.Ui
import qs.Commons
import "RadioModel.js" as RadioModel

TestCase {
  id: root
  name: "SourceSwitch"
  width: 800
  height: 600
  visible: true
  when: windowShown
  property color foreground: "white"
  property color background: "#111111"
  property color accent: "cyan"
  property color dim: "gray"
  property color faint: "#333333"
  property string mediaSource: "radio"
  readonly property bool tvSource: mediaSource === "tv"
  readonly property int edgeInset: Style.spacing.md
  readonly property int overlayInset: edgeInset * 2
  readonly property int overlaySideInset: overlayInset
  function setSource(next) {
    mediaSource = next
    keyCatcher.forceActiveFocus()
  }

  Item { id: keyCatcher; focus: true }
  Globe {
    id: globe
    anchors.fill: parent
    onInteractionStarted: keyCatcher.forceActiveFocus()
  }
  Text {
    id: signalCount
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    text: "0 signals"
  }

  ${sourceSwitch}

  ${zoomControls}

  SignalSpy { id: stationActivation; target: globe; signalName: "stationActivated" }

  function init() {
    mediaSource = "radio"
    globe.stations = []
    stationActivation.clear()
    keyCatcher.forceActiveFocus()
    waitForRendering(globe)
  }

  function test_fits_data() {
    return [
      { tag: "desktop", w: 800, h: 600, font: 12 },
      { tag: "small-window", w: 420, h: 480, font: 12 },
      { tag: "large-font", w: 420, h: 480, font: 17 },
      { tag: "larger-font-portrait", w: 280, h: 360, font: 24 }
    ]
  }

  function test_fits(data) {
    width = data.w
    height = data.h
    Style.fontBaseSize = data.font
    waitForRendering(globe)
    var buttons = [radioSourceButton, tvSourceButton]
    for (var i = 0; i < buttons.length; i++) {
      var corner = buttons[i].mapToItem(root, 0, 0)
      verify(buttons[i].width > 0 && buttons[i].height > 0)
      verify(corner.x >= 0 && corner.x + buttons[i].width <= root.width,
        "The switch must fit horizontally")
      verify(corner.y >= 0 && corner.y + buttons[i].height <= root.height,
        "The switch must fit vertically")
    }
    verify(radioSourceButton.x + radioSourceButton.width <= tvSourceButton.x,
      "The two choices must not overlap")
    verify(sourceSwitch.y + sourceSwitch.height <= zoomControls.y
      || sourceSwitch.x + sourceSwitch.width <= zoomControls.x,
      "The switch must not cover the zoom controls")
    ${screenshot ? `if (data.tag === "desktop") grabImage(root).save(${JSON.stringify(screenshot)})` : ""}
    Style.fontBaseSize = 12
  }

  function test_pointerAndKeyboardActivation() {
    verify(radioSourceButton.selected && !tvSourceButton.selected)
    mouseClick(tvSourceButton)
    compare(mediaSource, "tv")
    verify(tvSourceButton.selected && !radioSourceButton.selected)
    verify(keyCatcher.activeFocus, "Return focus to the normal keyboard controls")
    keyClick(Qt.Key_Tab)
    verify(radioSourceButton.activeFocus, "Tab must reach Radio first")
    keyClick(Qt.Key_Return)
    compare(mediaSource, "radio")
    keyClick(Qt.Key_Tab)
    keyClick(Qt.Key_Tab)
    verify(tvSourceButton.activeFocus, "Tab must reach TV")
    keyClick(Qt.Key_Space)
    compare(mediaSource, "tv")
  }

  function test_switchBlocksStationClicks() {
    var point = radioSourceButton.mapToItem(globe, radioSourceButton.width / 2,
      radioSourceButton.height / 2)
    globe.stations = [{ uuid: "under-switch", latitude: 0, longitude: 0 }]
    waitForRendering(globe)
    mouseClick(globe, point.x, point.y)
    compare(stationActivation.count, 0, "The switch must not play a station underneath it")
  }
}
`)
  const runner = process.env.QMLTESTRUNNER
    || (fs.existsSync("/usr/lib/qt6/bin/qmltestrunner")
      ? "/usr/lib/qt6/bin/qmltestrunner" : "qmltestrunner")
  const result = spawnSync(runner,
    ["-platform", "offscreen", "-import", directory, "-input", directory], {
      env: { ...process.env, QT_QUICK_BACKEND: "software",
        QT_NO_XDG_DESKTOP_PORTAL: "1", QT_QPA_PLATFORMTHEME: "" },
      stdio: "inherit",
    })
  if (result.error) throw result.error
  assert.equal(result.status, 0, "Radio / TV switch tests failed")
} finally {
  fs.rmSync(directory, { recursive: true, force: true })
}
