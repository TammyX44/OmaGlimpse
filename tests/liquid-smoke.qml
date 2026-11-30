import QtQuick
import Quickshell
import "components"

// Loads the liquid shader in a real Quickshell window and saves one card.
// Used to prove the .qsb links under the default RHI. Not part of run-all.
ShellRoot {
  id: root
  readonly property string wallpaper: Quickshell.env("GLASS_WALLPAPER") || ""
  readonly property string outPath: Quickshell.env("SMOKE_OUT") || "/tmp/liquid-smoke.png"

  FloatingWindow {
    id: win
    visible: true
    width: 640
    height: 360
    color: "#000000"

    Item {
      id: screen
      width: 1920
      height: 1080

    Image {
      anchors.fill: parent
      source: root.wallpaper ? "file://" + root.wallpaper : ""
      fillMode: Image.PreserveAspectCrop
      asynchronous: false
    }

    WallpaperPlate {
      id: plate
      anchors.fill: parent
    }

    GlassSurface {
      id: glass
      x: 620
      y: 430
      width: 520
      height: 300
      radius: 18
      styleName: "liquid"
      strength: 70
      baseColor: "#16202c"
      inkColor: "#e8eef2"
      backdropPlate: plate
      originX: x
      originY: y
      screenWidth: screen.width
      screenHeight: screen.height
    }
    }

    Text {
      x: glass.x + 28
      y: glass.y + 96
      color: "#f4f7fb"
      text: "34%"
      font.pixelSize: 42
      font.bold: true
    }

    Timer {
      interval: 700
      running: true
      repeat: true
      property int ticks: 0
      onTriggered: {
        ticks++
        if (!plate.ready && ticks < 8) return
        console.log("SMOKE_API glassApi=" + glass.GraphicsInfo.api
          + " sw=" + GraphicsInfo.Software + " gl=" + GraphicsInfo.OpenGL + " null=" + GraphicsInfo.Null
          + " ready=" + plate.ready
          + " screen=" + glass.screenWidth + "x" + glass.screenHeight
          + " liquid=" + glass.liquid
          + " lens=" + glass.lensActive)
        screen.grabToImage(function(res) {
          res.saveToFile(root.outPath)
          console.log("SMOKE_SAVED " + root.outPath)
          Qt.quit()
        })
        running = false
      }
    }
  }
}
