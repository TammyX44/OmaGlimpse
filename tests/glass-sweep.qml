import QtQuick
import QtQuick.Effects
import QtTest
import Quickshell
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "widgets"
import "components"
import "lib/WidgetConfig.js" as Config
import "lib/SizeTier.js" as Tier
import "lib/WidgetTheme.js" as Theme

// Lays every card out at a grid of sizes, exactly as Widgets.qml shows it
// (same content scale and virtual config), and checks what a user would see:
//  - every visible item stays inside the card
//  - no two visible texts overlap
//  - no text is cut: it fits, or it elides on purpose ("…" is fine)
//  - no text under the readable floor (Tier.minFont, after the content scale)
//  - the card is the size that was asked for (or its reported minimum)
//  - content fills the card (no large dead areas)
// SWEEP_WIDTHS / SWEEP_HEIGHTS / SWEEP_CARDS choose the grid, SWEEP_OUT saves a
// PNG per case. Prints SWEEP_CASE lines (JSON) and SWEEP_TOTAL at the end.
ShellRoot {
  id: suite
  property bool ready: false
  // SWEEP_ALERT=1|2 draws the sustained-reading rim (as Widgets.qml does) on
  // every case, checks it covers exactly the card, and shows it in the PNGs.
  readonly property int alertLevel: Number(Quickshell.env("SWEEP_ALERT") || 0)
  readonly property string wallpaperPath: Quickshell.env("GLASS_WALLPAPER") || ""
  readonly property string wallpaperUrl: wallpaperPath ? "file://" + wallpaperPath : ""
  readonly property string glassStyle: Quickshell.env("GLASS_STYLE") || "frosted"
  readonly property real glassStrength: Number(Quickshell.env("GLASS_STRENGTH") || 55)
  readonly property var themeConfig: Config.defaultConfig()
  readonly property color surfaceColor: Theme.resolveCardColor(themeConfig)
  readonly property color surfaceBorder: Theme.resolveBorderColor(themeConfig)

  // Simulates the continuous desktop wallpaper behind a rounded card. The
  // mask matters: without it this offscreen harness would falsely show square
  // wallpaper patches outside the card corners.
  component RoundedWallpaper: Item {
    property url source
    property real radius: 18

    Image {
      id: wallpaperImage
      anchors.fill: parent
      visible: false
      source: parent.source
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      smooth: true
    }

    Item {
      id: wallpaperMask
      anchors.fill: parent
      visible: false
      layer.enabled: true
      Rectangle { anchors.fill: parent; radius: wallpaperMask.parent.radius; color: "black" }
    }

    MultiEffect {
      anchors.fill: parent
      visible: parent.visible
      source: wallpaperImage
      maskEnabled: true
      maskSource: wallpaperMask
      maskThresholdMin: 0.5
      maskSpreadAtMin: 1.0
    }
  }
  Timer { interval: 300; running: true; onTriggered: suite.ready = true }

  component FixturePlayer: QtObject {
    property string dbusName: "org.mpris.MediaPlayer2.fixture"
    property string desktopEntry: "fixture"
    property string identity: "Fixture player"
    property string trackTitle: "Midnight City (Extended Version)"
    property string trackArtist: "M83"
    property string trackAlbum: "Hurry Up, We're Dreaming"
    property string trackArtUrl: ""
    property bool isPlaying: true
    property int playbackState: isPlaying ? MprisPlaybackState.Playing : MprisPlaybackState.Paused
    property bool canGoPrevious: true
    property bool canGoNext: true
    property bool canPlay: true
    property bool canPause: true
    property bool canTogglePlaying: true
    property bool canControl: true
    property bool loopSupported: true
    property int loopState: MprisLoopState.None
    property bool canSeek: true
    property bool positionSupported: true
    property real position: 95
    property real length: 243
    property bool lengthSupported: length > 0
    function previous() {}
    function next() {}
    function play() {}
    function pause() {}
    function togglePlaying() {}
  }
  FixturePlayer { id: player }

  FloatingWindow {
    visible: true
    implicitWidth: 1400; implicitHeight: 900
    color: "#151821"

    Item {
      id: stage
      width: 4000; height: 2400
      Rectangle { anchors.fill: parent; color: "#1b1f2a" }
      // One holder per card: the holder is the card as Widgets.qml places it,
      // the widget inside is laid out at the virtual size and scaled up.
      Item { id: h_systemMonitor; property alias w: w_systemMonitor; RoundedWallpaper { anchors.fill: parent; radius: w_systemMonitor.cardRadius; source: suite.wallpaperUrl; visible: suite.wallpaperUrl !== "" } BorderSurface { anchors.fill: parent; visible: suite.glassStyle === "flat"; color: suite.surfaceColor; borderSpec: Border.surfaceSpec("widget", "border", suite.surfaceBorder, 1); radius: w_systemMonitor.cardRadius } GlassSurface { anchors.fill: parent; radius: w_systemMonitor.cardRadius; styleName: suite.glassStyle; strength: suite.glassStrength; baseColor: suite.surfaceColor } SystemMonitor { id: w_systemMonitor; samplingEnabled: false; transformOrigin: Item.TopLeft } AlertRim { objectName: "rim"; anchors.fill: parent; radius: w_systemMonitor.cardRadius; level: suite.alertLevel } }
      Item { id: h_battery; visible: false; property alias w: w_battery; RoundedWallpaper { anchors.fill: parent; radius: w_battery.cardRadius; source: suite.wallpaperUrl; visible: suite.wallpaperUrl !== "" } BorderSurface { anchors.fill: parent; visible: suite.glassStyle === "flat"; color: suite.surfaceColor; borderSpec: Border.surfaceSpec("widget", "border", suite.surfaceBorder, 1); radius: w_battery.cardRadius } GlassSurface { anchors.fill: parent; radius: w_battery.cardRadius; styleName: suite.glassStyle; strength: suite.glassStrength; baseColor: suite.surfaceColor } BatteryWidget { id: w_battery; samplingEnabled: false; transformOrigin: Item.TopLeft } AlertRim { objectName: "rim"; anchors.fill: parent; radius: w_battery.cardRadius; level: suite.alertLevel } }
      Item { id: h_media; visible: false; property alias w: w_media; RoundedWallpaper { anchors.fill: parent; radius: w_media.cardRadius; source: suite.wallpaperUrl; visible: suite.wallpaperUrl !== "" } BorderSurface { anchors.fill: parent; visible: suite.glassStyle === "flat"; color: suite.surfaceColor; borderSpec: Border.surfaceSpec("widget", "border", suite.surfaceBorder, 1); radius: w_media.cardRadius } GlassSurface { anchors.fill: parent; radius: w_media.cardRadius; styleName: suite.glassStyle; strength: suite.glassStrength; baseColor: suite.surfaceColor } MediaWidget { id: w_media; samplingEnabled: false; players: [player]; transformOrigin: Item.TopLeft } AlertRim { objectName: "rim"; anchors.fill: parent; radius: w_media.cardRadius; level: suite.alertLevel } }
      Item { id: h_topProcesses; visible: false; property alias w: w_topProcesses; RoundedWallpaper { anchors.fill: parent; radius: w_topProcesses.cardRadius; source: suite.wallpaperUrl; visible: suite.wallpaperUrl !== "" } BorderSurface { anchors.fill: parent; visible: suite.glassStyle === "flat"; color: suite.surfaceColor; borderSpec: Border.surfaceSpec("widget", "border", suite.surfaceBorder, 1); radius: w_topProcesses.cardRadius } GlassSurface { anchors.fill: parent; radius: w_topProcesses.cardRadius; styleName: suite.glassStyle; strength: suite.glassStrength; baseColor: suite.surfaceColor } TopProcesses { id: w_topProcesses; samplingEnabled: false; transformOrigin: Item.TopLeft } AlertRim { objectName: "rim"; anchors.fill: parent; radius: w_topProcesses.cardRadius; level: suite.alertLevel } }
      Item { id: h_networkSpeed; visible: false; property alias w: w_networkSpeed; RoundedWallpaper { anchors.fill: parent; radius: w_networkSpeed.cardRadius; source: suite.wallpaperUrl; visible: suite.wallpaperUrl !== "" } BorderSurface { anchors.fill: parent; visible: suite.glassStyle === "flat"; color: suite.surfaceColor; borderSpec: Border.surfaceSpec("widget", "border", suite.surfaceBorder, 1); radius: w_networkSpeed.cardRadius } GlassSurface { anchors.fill: parent; radius: w_networkSpeed.cardRadius; styleName: suite.glassStyle; strength: suite.glassStrength; baseColor: suite.surfaceColor } NetworkSpeed { id: w_networkSpeed; samplingEnabled: false; transformOrigin: Item.TopLeft } AlertRim { objectName: "rim"; anchors.fill: parent; radius: w_networkSpeed.cardRadius; level: suite.alertLevel } }
      Item { id: h_diskUsage; visible: false; property alias w: w_diskUsage; RoundedWallpaper { anchors.fill: parent; radius: w_diskUsage.cardRadius; source: suite.wallpaperUrl; visible: suite.wallpaperUrl !== "" } BorderSurface { anchors.fill: parent; visible: suite.glassStyle === "flat"; color: suite.surfaceColor; borderSpec: Border.surfaceSpec("widget", "border", suite.surfaceBorder, 1); radius: w_diskUsage.cardRadius } GlassSurface { anchors.fill: parent; radius: w_diskUsage.cardRadius; styleName: suite.glassStyle; strength: suite.glassStrength; baseColor: suite.surfaceColor } DiskUsage { id: w_diskUsage; samplingEnabled: false; transformOrigin: Item.TopLeft } AlertRim { objectName: "rim"; anchors.fill: parent; radius: w_diskUsage.cardRadius; level: suite.alertLevel } }
      Item { id: h_temperature; visible: false; property alias w: w_temperature; RoundedWallpaper { anchors.fill: parent; radius: w_temperature.cardRadius; source: suite.wallpaperUrl; visible: suite.wallpaperUrl !== "" } BorderSurface { anchors.fill: parent; visible: suite.glassStyle === "flat"; color: suite.surfaceColor; borderSpec: Border.surfaceSpec("widget", "border", suite.surfaceBorder, 1); radius: w_temperature.cardRadius } GlassSurface { anchors.fill: parent; radius: w_temperature.cardRadius; styleName: suite.glassStyle; strength: suite.glassStrength; baseColor: suite.surfaceColor } Temperature { id: w_temperature; samplingEnabled: false; transformOrigin: Item.TopLeft } AlertRim { objectName: "rim"; anchors.fill: parent; radius: w_temperature.cardRadius; level: suite.alertLevel } }
    }

    TestCase {
      name: "ResizeSweep"
      when: suite.ready
      property var holders: ({ systemMonitor: h_systemMonitor, battery: h_battery, media: h_media,
        topProcesses: h_topProcesses, networkSpeed: h_networkSpeed, diskUsage: h_diskUsage, temperature: h_temperature })

      function envList(name, fallback) {
        var v = Quickshell.env(name)
        return v ? String(v).split(",").filter(function(s) { return s.length }) : fallback
      }

      function fillFixtures() {
        var now = Date.now()
        var cpuH = [], ramH = [], tempH = [], netH = []
        for (var i = 0; i < 60; i++) {
          var t = now - (59 - i) * 1000
          cpuH.push({ time: t, value: 20 + 15 * Math.sin(i / 5) + (i % 7), gap: false })
          ramH.push({ time: t, value: 46 + 3 * Math.sin(i / 11), gap: false })
          tempH.push({ time: t, value: 52 + 6 * Math.sin(i / 8), gap: false })
          netH.push({ time: t, rx: 600000 + 500000 * Math.sin(i / 4), tx: 120000 + 80000 * Math.cos(i / 6), gap: false })
        }
        var s = w_systemMonitor
        s.cpuReady = true; s.cpuValue = 34; s.cpuUser = 22
        s.memReady = true; s.memValue = 46; s.ramUsedGb = 7.2; s.ramFreeGb = 8.4
        s.cpuHistory = cpuH; s.ramHistory = ramH; s.cpuHistoryTime = now; s.ramHistoryTime = now
        s.gpuMonitor = { discoveryReady: true, devices: [
          { id: "fixture-integrated", kind: "iGPU", name: "Radeon 780M", utilization: 24, temp: 43, status: "Ready" }] }
        var b = w_battery
        b.profiles = ["power-saver", "balanced", "performance"]; b.activeProfile = "balanced"
        var p = w_topProcesses
        p.processes = [{ name: "firefox", cpu: 12.8, mem: 8.2 }, { name: "quickshell", cpu: 4.2, mem: 2.1 },
          { name: "Hyprland", cpu: 3.1, mem: 1.4 }, { name: "pipewire-pulse", cpu: 1.2, mem: 0.4 },
          { name: "code-oss --type=renderer", cpu: 0.9, mem: 6.3 }, { name: "alacritty", cpu: 0.4, mem: 0.6 },
          { name: "waybar", cpu: 0.2, mem: 0.3 }, { name: "systemd-journald", cpu: 0.1, mem: 0.2 }]
        p.hasLoaded = true
        var d = w_diskUsage
        d.errorMessage = ""; d.hasLoaded = true
        d.disks = [{ mount: "/", used: "182G", size: "476G", avail: "294G", percent: 38 },
          { mount: "/home", used: "611G", size: "916G", avail: "305G", percent: 67 },
          { mount: "/mnt/backup", used: "1.7T", size: "1.8T", avail: "100G", percent: 94 }]
        var tp = w_temperature
        tp.cpuAvailable = true; tp.gpuAvailable = true
        tp.temps = [{ name: "CPU", temp: 58 }, { name: "GPU", temp: 47 }]
        tp.hottestTemp = 58; tp.animatedHottestTemp = 58; tp.hottestSensor = "CPU"; tp.fanRpm = 2800
        tp.history = tempH; tp.historyTime = now
        tp.gpuMonitor = s.gpuMonitor
        var n = w_networkSpeed
        n.sampleReady = true; n.activeInterface = "wlan0"
        n.rxSpeed = 1250000; n.txSpeed = 180000; n.autoScale = 2000000
        n.history = netH; n.historyTime = now
      }

      // Same arithmetic as Widgets.qml: the widget sees the virtual config and
      // is scaled by the content scale.
      function place(id, w, h) {
        var holder = holders[id]
        var item = holder.w
        var cfg = Config.defaultConfig()
        cfg.widgets[id].cardWidth = w
        cfg.widgets[id].cardHeight = h
        var v = Tier.contentScale(id, w, h)
        if (v.scale !== 1) {
          cfg.widgets[id].cardWidth = v.width
          cfg.widgets[id].cardHeight = v.height
        }
        if ("contentScale" in item) item.contentScale = v.scale
        if ("cardColor" in item) item.cardColor = "transparent"
        if ("borderColor" in item) item.borderColor = "transparent"
        item.config = cfg
        item.scale = v.scale
        holder.width = item.width * v.scale
        holder.height = item.height * v.scale
        return v.scale
      }

      // Rectangle of the ink a Text puts on screen, in card coordinates.
      function textRect(t, card) {
        var cw = Math.min(t.contentWidth, t.elide !== Text.ElideNone || t.wrapMode !== Text.NoWrap ? t.width : t.contentWidth)
        var ch = t.contentHeight
        var x = 0, y = 0
        if (t.horizontalAlignment === Text.AlignRight) x = t.width - cw
        else if (t.horizontalAlignment === Text.AlignHCenter) x = (t.width - cw) / 2
        if (t.verticalAlignment === Text.AlignBottom) y = t.height - ch
        else if (t.verticalAlignment === Text.AlignVCenter) y = (t.height - ch) / 2
        var p = card.mapFromItem(t, x, y)
        var p2 = card.mapFromItem(t, x + cw, y + ch)
        return { x: Math.min(p.x, p2.x), y: Math.min(p.y, p2.y), w: Math.abs(p2.x - p.x), h: Math.abs(p2.y - p.y) }
      }
      function itemRect(it, card) {
        var p = card.mapFromItem(it, 0, 0), p2 = card.mapFromItem(it, it.width, it.height)
        return { x: Math.min(p.x, p2.x), y: Math.min(p.y, p2.y), w: Math.abs(p2.x - p.x), h: Math.abs(p2.y - p.y) }
      }
      function inter(a, b) {
        var w = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x)
        var h = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y)
        return w > 0 && h > 0 ? { x: Math.max(a.x, b.x), y: Math.max(a.y, b.y), w: w, h: h } : null
      }
      function isText(it) { return it && it.hasOwnProperty("textFormat") && it.hasOwnProperty("elide") }
      function shown(it, card) {
        for (var p = it; p && p !== card; p = p.parent) if (!p.visible || p.opacity <= 0.01) return false
        return true
      }
      // Clipping ancestors' rectangle (or null when nothing clips).
      function clipRect(it, card) {
        var r = null
        for (var p = it.parent; p && p !== card; p = p.parent) {
          if (p.clip) { var pr = itemRect(p, card); r = r ? inter(r, pr) || { x: pr.x, y: pr.y, w: 0, h: 0 } : pr }
        }
        return r
      }
      function walk(it, fn) {
        fn(it)
        var kids = it.children
        for (var i = 0; i < kids.length; i++) walk(kids[i], fn)
      }

      function inspect(id, w, h, scale) {
        var holder = holders[id], card = holder.w
        var problems = []
        var cw = holder.width, chh = holder.height
        if (Math.abs(cw - w) > 1) problems.push("width " + cw.toFixed(1) + " != " + w)
        if (chh + 1 < h) problems.push("height " + chh.toFixed(1) + " < " + h)
        if (chh > h + 1) problems.push("taller than asked: " + chh.toFixed(1) + " (min " + (card.minimumCardHeight * scale).toFixed(0) + ")")
        var texts = []
        var ink = null
        var minFont = 99, elided = []
        walk(card, function(it) {
          if (it === card || !shown(it, card)) return
          if (it.width < -0.5 || it.height < -0.5) problems.push("negative size " + (it.objectName || it))
          var clip = clipRect(it, card)
          if (isText(it)) {
            if (!it.text || String(it.text).trim() === "") return
            var r = textRect(it, card)
            var clipped = clip ? inter(r, clip) : r
            if (!clipped || clipped.w < 1 || clipped.h < 1) return   // scrolled out of view
            var label = JSON.stringify(String(it.text).slice(0, 24))
            if (it.width <= 0.5 || it.height <= 0.5) { problems.push("squashed text " + label); return }
            if (clip && (clipped.w + 0.5 < r.w || clipped.h + 0.5 < r.h)) problems.push("half-cut text " + label)
            if (it.truncated) {
              if (it.elide === Text.ElideNone) problems.push("cut text " + label)
              else elided.push(label)
            } else if (it.wrapMode === Text.NoWrap && it.elide === Text.ElideNone && it.contentWidth > it.width + 1.5
                       && it.fontSizeMode === Text.FixedSize)
              problems.push("overflowing text " + label + " " + it.contentWidth.toFixed(0) + ">" + it.width.toFixed(0))
            if (it.wrapMode !== Text.NoWrap && it.contentHeight > it.height + 1.5 && it.height > 0 && !it.truncated
                && it.elide === Text.ElideNone && it.maximumLineCount > 1000)
              problems.push("wrapped text taller than its box " + label)
            var px = (it.fontSizeMode !== Text.FixedSize ? Math.min(it.font.pixelSize, it.minimumPixelSize > 0 ? Math.max(it.minimumPixelSize, it.font.pixelSize * Math.min(1, it.width / Math.max(1, it.implicitWidth))) : it.font.pixelSize) : it.font.pixelSize) * scale
            if (it.font.pixelSize > 0) {
              minFont = Math.min(minFont, px)
              if (px < Tier.minFont - 0.01) problems.push("tiny text " + label + " " + px.toFixed(1) + "px")
            }
            if (r.x < -1 || r.y < -1 || r.x + r.w > cw + 1 || r.y + r.h > chh + 1)
              problems.push("text outside card " + label + " [" + [r.x, r.y, r.w, r.h].map(function(v) { return v.toFixed(0) }).join(",") + "]")
            texts.push({ r: clipped, label: label })
            ink = ink ? union(ink, clipped) : clipped
          } else {
            var leaf = it.children.length === 0 && it.width > 0 && it.height > 0
            if (!leaf) return
            var isShape = String(it).indexOf("Shape") === 0 || String(it).indexOf("Canvas") === 0 || String(it).indexOf("Image") === 0
              || (it.hasOwnProperty("color") && it.hasOwnProperty("radius") && it.width < cw - 2 && it.height < chh - 2)
            if (!isShape) return
            var ir = itemRect(it, card)
            if (clip) { ir = inter(ir, clip); if (!ir) return }
            if (ir.x < -1.5 || ir.y < -1.5 || ir.x + ir.w > cw + 1.5 || ir.y + ir.h > chh + 1.5)
              problems.push("item outside card " + (it.objectName || String(it).split("(")[0]) + " [" + [ir.x, ir.y, ir.w, ir.h].map(function(v) { return v.toFixed(0) }).join(",") + "]")
            ink = ink ? union(ink, ir) : ir
          }
        })
        for (var i = 0; i < texts.length; i++)
          for (var j = i + 1; j < texts.length; j++) {
            var o = inter(texts[i].r, texts[j].r)
            if (o && o.w > 1.5 && o.h > 1.5) problems.push("overlap " + texts[i].label + " / " + texts[j].label)
          }
        if (suite.alertLevel > 0) {
          var rimItem = null
          for (var ri = 0; ri < holder.children.length; ri++) if (holder.children[ri].objectName === "rim") rimItem = holder.children[ri]
          if (!rimItem || !rimItem.visible) problems.push("alert rim missing")
          else if (Math.abs(rimItem.x) > 0.5 || Math.abs(rimItem.y) > 0.5 || Math.abs(rimItem.width - cw) > 0.5 || Math.abs(rimItem.height - chh) > 0.5)
            problems.push("alert rim does not match the card [" + [rimItem.x, rimItem.y, rimItem.width, rimItem.height].join(",") + "]")
        }
        var fill = ink ? (ink.w * ink.h) / (cw * chh) : 0
        var fillW = ink ? ink.w / cw : 0, fillH = ink ? ink.h / chh : 0
        return { problems: problems, fill: fill, fillW: fillW, fillH: fillH, minFont: minFont === 99 ? 0 : minFont,
          elided: elided.length, ink: ink }
      }
      function union(a, b) {
        var x = Math.min(a.x, b.x), y = Math.min(a.y, b.y)
        return { x: x, y: y, w: Math.max(a.x + a.w, b.x + b.w) - x, h: Math.max(a.y + a.h, b.y + b.h) - y }
      }

      // SWEEP_PERF=1: cost of one live-resize step (config -> layout of every
      // child), as a drag produces them: 300 steps of 2 px per card.
      function layoutAll(item) {
        var n = 1
        var kids = item.children
        for (var i = 0; i < kids.length; i++) n += layoutAll(kids[i]) + (kids[i].x + kids[i].width > -1e9 ? 0 : 0)
        return n
      }
      function test_perf() {
        if (!Quickshell.env("SWEEP_PERF")) return
        fillFixtures()
        for (var c of ["systemMonitor", "battery", "media", "topProcesses", "networkSpeed", "diskUsage", "temperature"]) {
          for (var k in holders) holders[k].visible = (k === c)
          place(c, 300, 200)
          wait(30)
          var t0 = Date.now(), items = 0
          for (var i = 0; i < 300; i++) {
            place(c, 300 + 2 * i, 200 + i)
            items = layoutAll(holders[c].w)
          }
          var ms = (Date.now() - t0) / 300
          wait(30)
          console.log("SWEEP_PERF " + c + " " + ms.toFixed(2) + " ms/step, " + items + " items")
        }
      }

      function test_sweep() {
        if (Quickshell.env("SWEEP_PERF")) return
        fillFixtures()
        var cards = envList("SWEEP_CARDS", ["systemMonitor", "battery", "media", "topProcesses", "networkSpeed", "diskUsage", "temperature"])
        var widths = envList("SWEEP_WIDTHS", ["120", "200", "340", "640", "1300"]).map(Number)
        var heights = envList("SWEEP_HEIGHTS", ["56", "110", "200", "400", "860"]).map(Number)
        var out = Quickshell.env("SWEEP_OUT") || ""
        var total = 0, bad = 0
        for (var c of cards) {
          for (var k in holders) holders[k].visible = (k === c)
          for (var w of widths) {
            for (var h of heights) {
              var scale = place(c, w, h)
              fillFixtures()
              wait(20)
              // Some cards reset their data a moment after a config change.
              fillFixtures()
              wait(20)
              var r = inspect(c, w, h, scale)
              total++
              if (r.problems.length) bad++
              console.log("SWEEP_CASE " + JSON.stringify({ card: c, w: w, h: h, scale: +scale.toFixed(3),
                cardW: +holders[c].width.toFixed(1), cardH: +holders[c].height.toFixed(1),
                fill: +r.fill.toFixed(2), fillW: +r.fillW.toFixed(2), fillH: +r.fillH.toFixed(2),
                minFont: +r.minFont.toFixed(1), elided: r.elided, problems: r.problems }))
              if (out) {
                var done = false
                var target = holders[c]
                var big = Math.max(target.width, target.height)
                var k2 = big > 1600 ? 1600 / big : 1
                target.grabToImage(function(res) { res.saveToFile(out + "/" + c + "_" + w + "x" + h + ".png"); done = true },
                  Qt.size(Math.round(target.width * k2), Math.round(target.height * k2)))
                tryVerify(function() { return done }, 5000)
              }
            }
          }
        }
        console.log("SWEEP_TOTAL " + total + " cases, " + bad + " with problems")
      }
    }
  }
}
