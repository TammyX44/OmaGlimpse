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
Item {
  id: plate

  property string overridePath: Quickshell.env("GLASS_WALLPAPER") || ""
  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string linkPath: homeDir + "/.local/state/omarchy/current/background"
  property string resolvedPath: ""
  property bool usable: false
  readonly property bool ready: usable && wall.status === Image.Ready && width > 1 && height > 1

  function consider(path) {
    if (plate.overridePath) return
    var next = String(path || "").replace(/^\s+|\s+$/g, "")
    plate.resolvedPath = next
    plate.usable = Liquid.isStillImagePath(next)
  }

  function refreshCapture() {
    if (plate.ready) capture.scheduleUpdate()
  }

  Component.onCompleted: {
    if (plate.overridePath) {
      plate.resolvedPath = plate.overridePath
      plate.usable = Liquid.isStillImagePath(plate.overridePath)
    } else if (!resolver.running) resolver.running = true
  }

  FileView {
    path: plate.linkPath
    watchChanges: plate.overridePath === ""
    printErrors: false
    onFileChanged: {
      if (plate.overridePath) return
      if (!resolver.running) resolver.running = true
    }
  }

  Process {
    id: resolver
    command: ["readlink", "-f", plate.linkPath]
    stdout: StdioCollector {
      onStreamFinished: plate.consider(text)
    }
  }

  Image {
    id: wall
    anchors.fill: parent
    fillMode: Image.PreserveAspectCrop
    asynchronous: false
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
