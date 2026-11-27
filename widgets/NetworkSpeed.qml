import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/WidgetModel.js" as Model
import "../lib/WidgetConfig.js" as Config
import "../lib/WidgetSizing.js" as Sizing
import "../lib/WidgetTheme.js" as Theme
import "../lib/WidgetTokens.js" as T
import "../lib/NetworkHistory.js" as History
import "../components"

// Network speed card: download and upload speed gauges.
// Reads /proc/net/dev and computes delta between polls.
BorderSurface {
  id: root

  property string widgetId: "networkSpeed"
  property var config: ({})
  property color cardColor: Qt.rgba(0.09, 0.09, 0.10, 0.95)
  property color borderColor: Qt.rgba(1, 1, 1, 0.12)
  property color textColor: Commons.Color.foreground
  property color accentColor: Commons.Color.accent
  property real cardRadius: T.radius.card
  property real gaugeDiameter: 120
  property bool samplingEnabled: true
  property real samplingMultiplier: 1
  readonly property bool samplingActive: root.samplingEnabled && root.visible

  readonly property var widgetCfg: Config.widgetConfig(root.config, root.widgetId) || {}
  readonly property int refreshInterval: Config.widgetRefreshInterval(root.config, root.widgetId)
  readonly property int samplingInterval: Math.min(2147483647, Math.max(1,
    refreshInterval * (isFinite(samplingMultiplier) ? Math.max(1, samplingMultiplier) : 1)))
  readonly property bool showHistory: widgetCfg.showHistory !== false
  readonly property bool fixedScale: widgetCfg.scaleMode === "fixed"
  readonly property real scaleBytes: fixedScale ? History.fixedScale(widgetCfg.scaleLimitMbps) : autoScale
  readonly property string scaleLabel: Model.formatSpeed(scaleBytes) + (fixedScale ? " ref" : " auto")
  readonly property string interfaceFilter: String(root.widgetCfg.interface || "auto")
  readonly property real widgetGaugeDiameter: Number(root.widgetCfg.gaugeDiameter) || root.gaugeDiameter
  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property real requestedHeight: Sizing.requestedHeight(root.widgetCfg.cardHeight)
  readonly property bool compactNumbers: root.requestedHeight > 0 && root.requestedHeight < 160
  // A narrow manual card puts DOWN above UP instead of squeezing two rings
  // side by side; the ring then uses the card's height.
  readonly property bool narrow: root.widgetCardWidth > 0 && (root.widgetCardWidth - 40 - 8) / 2 < 64
  readonly property bool stacked: root.narrow && root.requestedHeight > 0 && !root.compactNumbers
  readonly property real stackExtras: 2 * T.padding.compact + interfaceHeader.implicitHeight + 4 + (root.showHistory ? 28 : 0)
  readonly property var stackGrid: Sizing.ringGrid(2, root.widgetCardWidth - 2 * T.padding.compact,
    root.requestedHeight - root.stackExtras, 4, 38, 40, Sizing.ringCap(root.widgetGaugeDiameter))
  readonly property bool compactSizing: !root.stacked && root.requestedHeight > 0
    && (root.compactNumbers || root.requestedHeight < root.baseGaugeDiameter + root.fullLayoutOverhead)
  readonly property int contentPadding: root.compactSizing || root.stacked ? T.padding.compact : T.padding.card
  readonly property real minimumCardHeight: root.stacked ? root.stackGrid.minHeight + root.stackExtras
    : root.narrow && root.compactNumbers ? root.stackExtras + 70
    : root.showHistory ? 90 : 80
  readonly property real baseGaugeDiameter: {
    if (widgetCardWidth <= 0) return widgetGaugeDiameter
    var avail = widgetCardWidth - 40 - 8
    return Math.min(widgetGaugeDiameter, Math.max(40, avail / 2))
  }
  readonly property real autoCardWidth: Math.max(300, root.widgetGaugeDiameter * 2 + 48)
  // The ring a manual width allows: each pixel of ring room beyond what the
  // Auto width gives grows the ring, up to Sizing.ringCap.
  readonly property real grownGaugeDiameter: widgetCardWidth <= 0 ? widgetGaugeDiameter
    : Sizing.ringDiameter(widgetGaugeDiameter, (widgetCardWidth - 40 - 8) / 2,
      (root.autoCardWidth - 40 - 8) / 2, 40)
  // Reserve the ring-mode history footprint even while showing numbers, so
  // revealing the rings at 160px cannot reduce their available diameter.
  readonly property real fullLayoutOverhead: 40 + interfaceHeader.implicitHeight
    + (root.showHistory ? 36 : 0) + (root.showHistory ? 2 : 1) * 8
    + Math.ceil(networkFont.height) + 8 + 4 + Math.ceil(networkFont.height)
  readonly property real compactLayoutOverhead: 16 + interfaceHeader.implicitHeight
    + (root.showHistory ? 24 : 0) + (root.showHistory ? 2 : 1) * 4
    + Math.ceil(networkFont.height) + 3
  readonly property real effectiveGaugeDiameter: root.stacked ? root.stackGrid.diameter : root.requestedHeight > 0
    ? Math.min(root.compactSizing ? root.baseGaugeDiameter : root.grownGaugeDiameter, Math.max(40, root.requestedHeight
      - (root.compactSizing ? root.compactLayoutOverhead : root.fullLayoutOverhead))) : root.grownGaugeDiameter

  color: root.cardColor
  borderSpec: Border.surfaceSpec("widget", "border", root.borderColor, 1)
  radius: root.cardRadius
  padding: root.contentPadding

  width: widgetCardWidth > 0 ? widgetCardWidth : root.autoCardWidth
  readonly property real naturalCardHeight: root.grownGaugeDiameter + root.fullLayoutOverhead
  height: Sizing.cardHeight(root.widgetCfg.cardHeight, root.naturalCardHeight, root.minimumCardHeight)
  FontMetrics { id: networkFont; font.family: Style.font.family; font.pixelSize: T.type.label }


  property var prevDevs: null
  property real prevTime: 0
  property real rxSpeed: 0
  property real txSpeed: 0
  property string defaultInterface: ""
  property string activeInterface: ""
  property bool sampleReady: false
  property string sampleState: "Measuring…"
  property real autoScale: History.minimumScale
  property var history: []
  property real historyTime: 0

  function refresh() {
    if (!root.samplingActive) return
    routeFile.reload()
    netFile.reload()
  }

  function updateNet(raw, timestamp) {
    if (!root.samplingActive) return
    var now = timestamp === undefined ? Date.now() : timestamp
    root.historyTime = now
    var devs = Model.parseNetDev(raw)
    var iface = root.interfaceFilter === "auto"
      ? (root.defaultInterface && devs[root.defaultInterface]
        ? root.defaultInterface
        : Model.pickPrimaryInterface(devs, root.prevDevs))
      : root.interfaceFilter

    if (!iface || !devs[iface]) {
      root.resetBaseline()
      root.sampleState = "Unavailable"
      return
    }

    if (root.activeInterface !== iface || !root.prevDevs || !root.prevDevs[iface]) {
      root.resetBaseline()
      root.activeInterface = iface
      root.rxSpeed = 0
      root.txSpeed = 0
      root.sampleReady = false
      root.sampleState = "Measuring…"
      root.prevDevs = devs
      root.prevTime = now
      return
    }
    root.activeInterface = iface

    var elapsedMs = now - root.prevTime
    if (elapsedMs <= 0 || elapsedMs > root.samplingInterval * 2.5 ||
        devs[iface].rxBytes < root.prevDevs[iface].rxBytes ||
        devs[iface].txBytes < root.prevDevs[iface].txBytes) {
      root.rxSpeed = 0
      root.txSpeed = 0
      root.sampleReady = false
      root.sampleState = "Measuring…"
      root.history = History.append(root.history, now, 0, 0, true)
      root.prevDevs = devs
      root.prevTime = now
      return
    }
    if (root.prevTime > 0 && elapsedMs > 0) {
      var speed = Model.netSpeed(root.prevDevs[iface], devs[iface], elapsedMs)
      root.rxSpeed = speed.rx
      root.txSpeed = speed.tx
      root.sampleReady = true
      root.autoScale = History.nextScale(root.autoScale, speed.rx, speed.tx, elapsedMs)
      root.history = History.append(root.history, now, speed.rx, speed.tx, false)
    }
    root.prevDevs = devs
    root.prevTime = now
  }

  function resetBaseline() {
    root.history = []
    root.autoScale = History.minimumScale
    root.prevDevs = null
    root.prevTime = 0
    root.activeInterface = ""
    root.rxSpeed = 0
    root.txSpeed = 0
    root.sampleReady = false
    root.sampleState = root.samplingActive ? "Measuring…" : "Paused"
  }

  // Read /proc/net/dev via FileView — no process spawn, near-zero overhead.
  // /proc files don't support inotify for content changes, so we use
  // watchChanges: false and reload on a timer.
  FileView {
    id: netFile
    path: root.samplingActive ? "/proc/net/dev" : ""
    watchChanges: false
    printErrors: false
    onLoaded: root.updateNet(text())
    onLoadFailed: {
      if (!root.samplingActive) return
      root.resetBaseline()
      root.sampleState = "Unavailable"
    }
  }

  // The default route is a better primary-interface signal than cumulative
  // byte counts, which can be dominated by stale VPN/container devices.
  FileView {
    id: routeFile
    path: root.samplingActive ? "/proc/net/route" : ""
    watchChanges: false
    printErrors: false
    onLoaded: root.defaultInterface = Model.parseDefaultInterface(text())
    onLoadFailed: root.defaultInterface = ""
  }

  Timer {
    objectName: "networkSampleTimer"
    interval: root.samplingInterval
    running: root.samplingActive
    repeat: true
    onTriggered: root.refresh()
  }

  onInterfaceFilterChanged: Qt.callLater(function() {
    root.resetBaseline()
    root.refresh()
  })
  onSamplingActiveChanged: {
    root.resetBaseline()
    if (root.samplingActive) root.refresh()
  }
  onSamplingIntervalChanged: {
    root.resetBaseline()
    if (root.samplingActive) root.refresh()
  }
  Component.onCompleted: root.refresh()

  Column {
    id: content
    objectName: "widgetSizingContent"
    anchors.centerIn: parent
    spacing: root.compactSizing ? 4 : 8
    width: root.width - 2 * root.contentPadding

    // Interface name as a header
    Text {
      id: interfaceHeader
      objectName: "networkInterfaceHeader"
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: (root.activeInterface || (root.interfaceFilter !== "auto" ? root.interfaceFilter : "—"))
        + (root.compactSizing && !root.sampleReady ? " · " + root.sampleState : "")
      Accessible.name: text
      color: Theme.resolveMutedColor(root.textColor)
      font.family: Style.font.family
      font.pixelSize: T.type.body
      font.weight: T.weight.bold
      font.letterSpacing: T.tracking.tight
      anchors.horizontalCenter: parent.horizontalCenter
    }

    Grid {
      id: gaugeRow
      visible: !root.compactNumbers
      columns: root.stacked ? root.stackGrid.cols : 2
      spacing: root.stacked ? 4 : 8
      anchors.horizontalCenter: parent.horizontalCenter

      CircularGauge {
        objectName: "networkDownloadGauge"
        value: Math.min(100, root.rxSpeed / root.scaleBytes * 100)
        animateValue: false
        label: "DOWN"
        displayText: root.sampleReady ? Model.formatSpeed(root.rxSpeed) : "—"
        subLabel: root.compactSizing ? "" : root.sampleReady ? root.scaleLabel : root.sampleState
        labelSpacing: root.compactSizing ? 3 : 8
        accentColor: root.accentColor
        textColor: root.textColor
        diameter: root.effectiveGaugeDiameter
      }

      CircularGauge {
        value: Math.min(100, root.txSpeed / root.scaleBytes * 100)
        animateValue: false
        label: "UP"
        displayText: root.sampleReady ? Model.formatSpeed(root.txSpeed) : "—"
        subLabel: root.compactSizing ? "" : root.sampleReady ? root.scaleLabel : root.sampleState
        labelSpacing: root.compactSizing ? 3 : 8
        accentColor: root.accentColor
        textColor: root.textColor
        diameter: root.effectiveGaugeDiameter
      }
    }

    Grid {
      visible: root.compactNumbers
      width: parent.width
      columns: root.narrow ? 1 : 2
      spacing: 8
      Repeater {
        model: [{label:"DOWN",speed:root.rxSpeed},{label:"UP",speed:root.txSpeed}]
        Column {
          required property var modelData
          width: root.narrow ? content.width : (content.width - 8) / 2
          spacing: 2
          Text {
            width: parent.width
            text: parent.modelData.label
            textFormat: Text.PlainText
            color: root.textColor
            font.family: Style.font.family
            font.pixelSize: T.type.label
            font.weight: T.weight.medium
            font.letterSpacing: T.tracking.wide
            horizontalAlignment: Text.AlignHCenter
          }
          Text {
            width: parent.width
            text: root.sampleReady ? Model.formatSpeed(parent.modelData.speed) : "—"
            textFormat: Text.PlainText
            color: root.accentColor
            font.family: Style.font.family
            font.pixelSize: T.type.value
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            Accessible.name: parent.modelData.label + " " + text
            Accessible.description: root.sampleReady ? root.scaleLabel : root.sampleState
          }
        }
      }
    }

    Canvas {
      id: historyGraph
      objectName: "networkHistoryGraph"
      visible: root.showHistory
      // On a manual card the graph spans exactly the two rings; with Auto
      // width, or while only numbers show, it keeps the full content width.
      anchors.horizontalCenter: parent.horizontalCenter
      width: root.widgetCardWidth > 0 && !root.compactNumbers ? Math.min(parent.width, gaugeRow.width) : parent.width
      height: root.compactNumbers ? 16 : root.compactSizing ? 24 : 36
      readonly property var points: root.history
      readonly property real sampleTime: root.historyTime
      readonly property real referenceScale: root.scaleBytes
      readonly property color downColor: root.accentColor
      readonly property color upColor: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.65)
      onPointsChanged: requestPaint()
      onSampleTimeChanged: requestPaint()
      onReferenceScaleChanged: requestPaint()
      onDownColorChanged: requestPaint()
      onUpColorChanged: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onVisibleChanged: if (visible) requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.strokeStyle = Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.10)
        ctx.lineWidth = 1
        ctx.beginPath()
        ctx.moveTo(0, height - 1)
        ctx.lineTo(width, height - 1)
        ctx.stroke()
        var channels = ["rx", "tx"]
        for (var c = 0; c < channels.length; c++) {
          ctx.strokeStyle = c === 0 ? downColor : upColor
          ctx.lineWidth = 1.5
          var lines = History.segments(points, channels[c], sampleTime, width,
            height - 3, referenceScale, root.samplingInterval * 2.5)
          for (var i = 0; i < lines.length; i++) {
            ctx.beginPath()
            for (var j = 0; j < lines[i].length; j++) {
              var p = lines[i][j]
              if (j === 0) ctx.moveTo(p.x, p.y + 1)
              else ctx.lineTo(p.x, p.y + 1)
            }
            ctx.stroke()
          }
        }
      }
    }
  }
}
