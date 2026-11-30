import QtQuick
import Quickshell
import qs.Commons as Commons
import "widgets"
import "components"
import "lib/WidgetConfig.js" as Config
import "lib/SizeTier.js" as Tier
import "lib/WidgetTheme.js" as Theme

// Renders frosted and liquid cards over a still wallpaper with the real
// shader (default RHI, offscreen). PREVIEW_MODE is card200, card420 or wall.
ShellRoot {
  id: root
  readonly property string wallpaper: Quickshell.env("GLASS_WALLPAPER") || ""
  readonly property string styleName: Quickshell.env("GLASS_STYLE") || "liquid"
  readonly property real strength: Number(Quickshell.env("GLASS_STRENGTH") || 55)
  readonly property string mode: Quickshell.env("PREVIEW_MODE") || "card420"
  readonly property string outPath: Quickshell.env("PREVIEW_OUT") || "/tmp/liquid-preview.png"
  readonly property bool wantLight: Quickshell.env("PREVIEW_LIGHT") === "1"
  readonly property color surface: Theme.resolveCardColor(Config.defaultConfig())
  readonly property color ink: Theme.resolveTextColor(Config.defaultConfig())
  readonly property bool lightSurface: (0.2126 * surface.r + 0.7152 * surface.g + 0.0722 * surface.b) >= 0.5

  FloatingWindow {
    id: win
    visible: true
    implicitWidth: 1920
    implicitHeight: 1080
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
        cache: true
        smooth: true
      }

      WallpaperPlate { id: plate; anchors.fill: parent }

      component PreviewCard: Item {
        id: card
        property string wid
        property string src
        visible: false
        readonly property Item widgetItem: widgetLoader.item
        readonly property bool lensOn: glass.lensActive
        readonly property string lensDbg: glass.liquid + " sw=" + glass.screenWidth + "x" + glass.screenHeight
          + " plate=" + (glass.backdropPlate ? glass.backdropPlate.ready : "none")
          + " api=" + GraphicsInfo.api
        GlassSurface {
          id: glass
          anchors.fill: parent
          radius: 18
          styleName: root.styleName
          strength: root.strength
          baseColor: root.surface
          inkColor: root.ink
          backdropPlate: root.styleName === "liquid" ? plate : null
          originX: card.x
          originY: card.y
          screenWidth: screen.width
          screenHeight: screen.height
        }
        Loader { id: widgetLoader; source: card.src }
      }

      PreviewCard { id: cSys; wid: "systemMonitor"; src: "widgets/SystemMonitor.qml" }
      PreviewCard { id: cBat; wid: "battery"; src: "widgets/BatteryWidget.qml" }
      PreviewCard { id: cNet; wid: "networkSpeed"; src: "widgets/NetworkSpeed.qml" }
      PreviewCard { id: cDisk; wid: "diskUsage"; src: "widgets/DiskUsage.qml" }
      PreviewCard { id: cTemp; wid: "temperature"; src: "widgets/Temperature.qml" }

      function fill(item, id) {
        var now = Date.now()
        var cpuH = [], ramH = [], tempH = [], netH = []
        for (var i = 0; i < 60; i++) {
          var t = now - (59 - i) * 1000
          cpuH.push({ time: t, value: 20 + 15 * Math.sin(i / 5) + (i % 7), gap: false })
          ramH.push({ time: t, value: 46 + 3 * Math.sin(i / 11), gap: false })
          tempH.push({ time: t, value: 52 + 6 * Math.sin(i / 8), gap: false })
          netH.push({ time: t, rx: 600000 + 500000 * Math.sin(i / 4), tx: 120000 + 80000 * Math.cos(i / 6), gap: false })
        }
        if (id === "systemMonitor") {
          item.cpuReady = true; item.cpuValue = 34; item.cpuUser = 22
          item.memReady = true; item.memValue = 46; item.ramUsedGb = 7.2; item.ramFreeGb = 8.4
          item.cpuHistory = cpuH; item.ramHistory = ramH; item.cpuHistoryTime = now; item.ramHistoryTime = now
          item.gpuMonitor = { discoveryReady: true, devices: [
            { id: "fixture-integrated", kind: "iGPU", name: "Radeon 780M", utilization: 24, temp: 43, status: "Ready" }] }
        } else if (id === "battery") {
          item.profiles = ["power-saver", "balanced", "performance"]; item.activeProfile = "balanced"
        } else if (id === "diskUsage") {
          item.errorMessage = ""; item.hasLoaded = true
          item.disks = [{ mount: "/", used: "182G", size: "476G", avail: "294G", percent: 38 },
            { mount: "/home", used: "611G", size: "916G", avail: "305G", percent: 67 }]
        } else if (id === "temperature") {
          item.cpuAvailable = true; item.gpuAvailable = true
          item.temps = [{ name: "CPU", temp: 58 }, { name: "GPU", temp: 47 }]
          item.hottestTemp = 58; item.animatedHottestTemp = 58; item.hottestSensor = "CPU"; item.fanRpm = 2800
          item.history = tempH; item.historyTime = now
        } else if (id === "networkSpeed") {
          item.sampleReady = true; item.activeInterface = "wlan0"
          item.rxSpeed = 1250000; item.txSpeed = 180000; item.autoScale = 2000000
          item.history = netH; item.historyTime = now
        }
      }

      function place(card, w, h) {
        var item = card.widgetItem
        if (!item) return
        var cfg = Config.defaultConfig()
        cfg.widgets[card.wid].cardWidth = w
        cfg.widgets[card.wid].cardHeight = h
        var v = Tier.contentScale(card.wid, w, h)
        if (v.scale !== 1) {
          cfg.widgets[card.wid].cardWidth = v.width
          cfg.widgets[card.wid].cardHeight = v.height
        }
        if ("contentScale" in item) item.contentScale = v.scale
        if ("cardColor" in item) item.cardColor = "transparent"
        if ("borderColor" in item) item.borderColor = "transparent"
        if ("textColor" in item) item.textColor = root.ink
        if ("accentColor" in item) item.accentColor = Theme.resolveAccent(cfg)
        if ("cardRadius" in item) item.cardRadius = 18
        if ("samplingEnabled" in item) item.samplingEnabled = false
        item.config = cfg
        item.scale = v.scale
        item.transformOrigin = Item.TopLeft
        screen.fill(item, card.wid)
        card.width = Math.round(item.width * v.scale)
        card.height = Math.round(item.height * v.scale)
        card.visible = true
      }

      function layout() {
        var cards = [cSys, cBat, cNet, cDisk, cTemp]
        for (var i = 0; i < cards.length; i++) cards[i].visible = false
        if (root.mode === "wall") {
          var specs = [
            [cSys, 40, 470, 250, 180],
            [cBat, 310, 470, 220, 180],
            [cNet, 550, 470, 250, 180],
            [cDisk, 820, 470, 250, 180],
            [cTemp, 1090, 470, 250, 180]
          ]
          for (var s = 0; s < specs.length; s++) {
            specs[s][0].x = specs[s][1]
            specs[s][0].y = specs[s][2]
            screen.place(specs[s][0], specs[s][3], specs[s][4])
          }
        } else         if (root.mode === "card200") {
          cSys.x = 780; cSys.y = 520
          screen.place(cSys, 200, 110)
        } else {
          cSys.x = 640; cSys.y = 420
          screen.place(cSys, 420, 260)
        }
      }
    }

    Timer {
      interval: 250
      running: true
      repeat: true
      property int ticks: 0
      property bool laid: false
      onTriggered: {
        ticks++
        var themeOk = root.wantLight ? root.lightSurface : true
        var plateOk = root.styleName !== "liquid" || plate.ready
        if ((!themeOk || !plateOk || !cSys.widgetItem) && ticks < 24) return
        if (!laid) {
          screen.layout()
          laid = true
          return
        }
        screen.layout()
        var cards = [cSys, cBat, cNet, cDisk, cTemp]
        var rects = []
        for (var i = 0; i < cards.length; i++) if (cards[i].visible)
          rects.push({ id: cards[i].wid, x: cards[i].x, y: cards[i].y, w: cards[i].width, h: cards[i].height })
        console.log("PREVIEW_META " + JSON.stringify({
          style: root.styleName, mode: root.mode, light: root.lightSurface,
          lens: cSys.lensOn, dbg: cSys.lensDbg,
          plate: plate.ready, rects: rects,
          surface: "" + root.surface
        }))
        screen.grabToImage(function(res) {
          res.saveToFile(root.outPath)
          console.log("PREVIEW_SAVED " + root.outPath + " " + res.width + "x" + res.height)
          Qt.quit()
        }, Qt.size(screen.width, screen.height))
        running = false
      }
    }
  }
}
