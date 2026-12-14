import QtQuick
import Quickshell
import Quickshell.Io
import "../lib/LiquidGlass.js" as Liquid

// One still-wallpaper texture shared by every liquid card. The shell paints
// the desktop with Image.PreserveAspectCrop (see plugins/background/Background.qml);
// this plate does the same at the monitor size and is captured once. It is
// not redrawn per frame: the capture updates when the path or the plate size
// changes. Video, missing and unreadable files leave `ready` false so the
// card falls back to the flat liquid material.
//
// The wallpaper is never read or decoded unchecked: scripts/wallpaper_probe.py
// resolves the path and reads only the image header, and prints the path only
// when the file is within its byte, side and pixel caps. The FileView only
// watches the link (preload: false), and the decode runs off the GUI thread.
Item {
  id: plate

  property string overridePath: Quickshell.env("GLASS_WALLPAPER") || ""
  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string linkPath: homeDir + "/.local/state/omarchy/current/background"
  readonly property string probeScript: decodeURIComponent(String(Qt.resolvedUrl("../scripts/wallpaper_probe.py")).replace(/^file:\/\//, ""))
  property string resolvedPath: ""
  property bool usable: false
  property bool probePending: false
  readonly property bool ready: usable && wall.status === Image.Ready && width > 1 && height > 1

  // `path` is the probe's stdout: the resolved path, or empty when rejected.
  function consider(path) {
    var next = String(path || "").replace(/^\s+|\s+$/g, "")
    plate.resolvedPath = next
    plate.usable = next !== "" && Liquid.isStillImagePath(next)
  }

  function probe() {
    if (resolver.running) plate.probePending = true
    else resolver.running = true
  }

  function refreshCapture() {
    if (plate.ready) capture.scheduleUpdate()
  }

  Component.onCompleted: plate.probe()

  // Watch only: preload: false keeps the wallpaper bytes out of memory.
  FileView {
    path: plate.linkPath
    watchChanges: plate.overridePath === ""
    preload: false
    printErrors: false
    onFileChanged: {
      if (plate.overridePath) return
      plate.probe()
    }
  }

  Process {
    id: resolver
    command: ["python3", plate.probeScript, plate.overridePath || plate.linkPath]
    stdout: StdioCollector {
      onStreamFinished: plate.consider(text)
    }
    onRunningChanged: {
      if (running || !plate.probePending) return
      plate.probePending = false
      running = true
    }
  }

  Image {
    id: wall
    anchors.fill: parent
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    cache: true
    smooth: true
    mipmap: false
    visible: true
    source: plate.usable && plate.width > 1 ? Liquid.fileUrl(plate.resolvedPath) : ""
    sourceSize.width: plate.width > 1 ? Math.ceil(plate.width) : 0
    sourceSize.height: plate.height > 1 ? Math.ceil(plate.height) : 0
    onStatusChanged: {
      if (status === Image.Error) plate.usable = false
      plate.refreshCapture()
    }
  }

  ShaderEffectSource {
    id: capture
    anchors.fill: parent
    sourceItem: wall
    live: false
    hideSource: true
    visible: false
    smooth: true
    textureSize: Qt.size(Math.max(1, Math.ceil(plate.width)), Math.max(1, Math.ceil(plate.height)))
  }

  onWidthChanged: plate.refreshCapture()
  onHeightChanged: plate.refreshCapture()
  onReadyChanged: plate.refreshCapture()

  property alias texture: capture
}
