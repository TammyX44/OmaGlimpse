import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/WidgetModel.js" as Model
import "../lib/WidgetConfig.js" as Config
import "../lib/WidgetSizing.js" as Sizing
import "../lib/SizeTier.js" as Tier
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
  readonly property bool compactRingNumbers: effectiveGaugeDiameter < 80
  readonly property string interfaceFilter: String(root.widgetCfg.interface || "auto")
  readonly property real widgetGaugeDiameter: Number(root.widgetCfg.gaugeDiameter) || root.gaugeDiameter
  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property real requestedHeight: Sizing.requestedHeight(root.widgetCfg.cardHeight)
  // Set by Widgets.qml: how many times larger than this layout the card is drawn.
  property real contentScale: 1

  // --- Size response (see lib/SizeTier.js and README "How cards respond to size") ---
  // Auto height keeps the classic layout and footprint: the configured ring,
  // grown by any width beyond the Auto width.
  readonly property real autoCardWidth: Math.max(300, root.widgetGaugeDiameter * 2 + 48)
  readonly property real autoRing: root.widgetCardWidth <= 0 ? root.widgetGaugeDiameter
    : Sizing.ringDiameter(root.widgetGaugeDiameter, (root.widgetCardWidth - 48) / 2, (root.autoCardWidth - 48) / 2, 40)
  readonly property real naturalCardHeight: Math.max(root.grownNaturalHeight, root.autoRing + 40 + interfaceHeader.implicitHeight
    + (root.showHistory ? 36 : 0) + (root.showHistory ? 2 : 1) * 8
    + Math.ceil(networkFont.height) + 8 + 4 + Math.ceil(networkFont.height))
  readonly property real grownNaturalHeight: Math.ceil(Tier.naturalHeight(root.headerHeight + 4 + root.autoRing
    + Tier.ringK(root.autoRing, Math.max(120, root.widgetGaugeDiameter)) * 38 + (root.showHistory ? root.graphMin + root.gap : 0)))
  FontMetrics { id: networkFont; font.family: Style.font.family; font.pixelSize: T.type.label }
  readonly property real minimumCardHeight: Sizing.minCardHeight
  readonly property real minimumCardWidth: Sizing.minCardWidth
  readonly property real padX: Tier.padX(root.width)
  readonly property real padY: Tier.padY(root.height)
  readonly property real innerWidth: Math.max(0, root.width - 2 * root.padX)
  readonly property real innerHeight: Math.max(0, root.height - 2 * root.padY)
  readonly property real gap: 8
  readonly property real headerHeight: 16
  // The interface header shows once the speeds have room for a line each below it.
  readonly property bool headerShown: root.innerHeight >= 56
  readonly property real bodyHeight: root.innerHeight - (root.headerShown ? root.headerHeight + 4 : 0)
  function ringSpec(width, height) {
    return { n: 2, width: width, height: height, gap: root.gap, refDiameter: Math.max(120, root.widgetGaugeDiameter), minGrid: 56, minStrip: 48,
      below: { label: 38 }, right: { label: 76, lines: 34 }, trend: false,
      maxDiameter: root.requestedHeight <= 0 ? root.autoRing : Infinity }
  }
  // Graph under the rings, or beside them (strips): whichever leaves the bigger ring.
  readonly property real graphMin: root.showHistory ? 24 : 0
  readonly property var packBelow: root.ringSpec(root.innerWidth, root.bodyHeight - (root.showHistory ? root.graphMin + root.gap : 0))
  readonly property var packBeside: root.showHistory ? root.ringSpec(root.innerWidth * 0.6 - root.gap, root.bodyHeight)
    : root.packBelow
  readonly property var packedBelow: Tier.ringPack(root.packBelow)
  readonly property var packedBeside: Tier.ringPack(root.packBeside)
  // Beside only on strips, where the graph is clearly wider than tall.
  readonly property bool graphBeside: root.showHistory && root.packedBeside.d > root.packedBelow.d
    && root.innerWidth * 0.4 >= Math.max(120, 2.5 * root.bodyHeight)
  readonly property var pack: root.graphBeside ? root.packedBeside : root.packedBelow
  readonly property string tier: root.pack.mode
  readonly property real effectiveGaugeDiameter: root.pack.d
  readonly property real textScale: root.pack.k
  readonly property bool compactSizing: root.tier !== "grid"
  readonly property bool compactNumbers: root.tier === "text"
  readonly property real ringAreaWidth: root.graphBeside ? root.innerWidth * 0.6 - root.gap : root.innerWidth
  readonly property real ringAreaHeight: root.tier === "text" ? root.textBlockHeight
    : root.pack.rows * root.pack.blockHeight + (root.pack.rows - 1) * root.gap
  // Text tier: two "DOWN 1.2 MB/s" lines sized to the space.
  // In the text tier the graph only shows when the two lines keep their room.
  readonly property real textRoom: root.bodyHeight - (root.textGraph ? 20 + root.gap : 0)
  readonly property bool textGraph: root.showHistory && !root.graphBeside && root.bodyHeight >= 56
  readonly property var textLayout: Tier.textGrid(2, root.ringAreaWidth, root.textRoom, 13, 2)
  readonly property real textFont: Math.max(Tier.minFont, Math.min(18,
    Math.floor(root.textRoom / root.textLayout.rows * 0.6),
    Math.floor(root.ringAreaWidth / root.textLayout.cols / 8.8)))
  readonly property real textBlockHeight: root.textLayout.rows * root.textFont * 1.3 + (root.textLayout.rows - 1) * 2
  // The graph: under the rings it takes the remaining height (up to 3x its
  // own); beside them it takes the remaining width, as tall as the rings.
  readonly property bool graphShown: root.showHistory && (root.graphBeside || root.tier !== "text" || root.textGraph)
  readonly property real graphHeight: root.graphBeside ? Math.max(24, root.ringAreaHeight * 0.7)
    : Math.max(16, Math.min(108 * root.textScale, root.bodyHeight - root.ringAreaHeight - root.gap))
  // Under the rings the graph spans exactly the ring row (Auto width: the full width).
  readonly property real ringColumnSpacing: root.gap + (root.pack.cols > 1
    ? Math.min(40, Tier.spread(root.ringAreaWidth, root.pack.cols, root.pack.blockWidth, root.gap).gap - root.gap) : 0)
  readonly property real ringRowWidth: root.pack.cols * root.pack.blockWidth + (root.pack.cols - 1) * root.ringColumnSpacing
  readonly property real graphWidth: root.graphBeside ? root.innerWidth - root.ringAreaWidth - root.gap
    : root.tier === "text" || root.widgetCardWidth <= 0 ? root.innerWidth : Math.min(root.innerWidth, root.ringRowWidth)
  // Everything centred as one block in the card.
  readonly property real contentHeight: (root.headerShown ? root.headerHeight + 4 : 0)
    + (root.graphBeside ? Math.max(root.ringAreaHeight, root.graphHeight)
      : root.ringAreaHeight + (root.graphShown ? root.gap + root.graphHeight : 0))

  color: root.cardColor
  borderSpec: Tier.scaledBorder(Border.surfaceSpec("widget", "border", root.borderColor, 1), root.contentScale)
  radius: root.cardRadius / Math.max(1, root.contentScale)

  width: widgetCardWidth > 0 ? widgetCardWidth : root.autoCardWidth
  height: Sizing.cardHeight(root.widgetCfg.cardHeight, root.naturalCardHeight, root.minimumCardHeight)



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
      // A new interface starts a new graph; the same one after a pause keeps
      // its minute of history and only breaks the line.
      if (root.activeInterface !== iface) root.resetBaseline()
      else if (root.history.length > 0) root.history = History.append(root.history, now, 0, 0, true)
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

  // Pause or resume (hidden by a workspace rule, lock, display off): forget
  // the counters, so no rate spans the pause, but keep the graph and scale.
  function pauseBaseline() {
    root.prevDevs = null
    root.prevTime = 0
    root.rxSpeed = 0
    root.txSpeed = 0
    root.sampleReady = false
    root.sampleState = root.samplingActive ? "Measuring…" : "Paused"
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
    root.pauseBaseline()
    if (root.samplingActive) {
      root.refresh()
      firstRateTimer.restart()
    } else firstRateTimer.stop()
  }
  // A rate needs two readings. After a resume, take the second one soon
  // instead of a whole interval later, so a card coming back into view is not
  // left on "Measuring…".
  Timer {
    id: firstRateTimer
    interval: 300
    repeat: false
    onTriggered: if (root.samplingActive && !root.sampleReady) root.refresh()
  }
  onSamplingIntervalChanged: {
    root.pauseBaseline()
    if (root.samplingActive) root.refresh()
  }
  Component.onCompleted: root.refresh()

  Item {
    id: content
    objectName: "widgetSizingContent"
    x: root.padX
    y: root.padY + Math.max(0, (root.innerHeight - root.contentHeight) / 2)
    width: root.innerWidth
    height: Math.min(root.innerHeight, root.contentHeight)

    // Interface name as a header
    Text {
      id: interfaceHeader
      objectName: "networkInterfaceHeader"
      visible: root.headerShown
      width: parent.width
      height: root.headerHeight
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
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
    }

    Item {
      id: body
      y: root.headerShown ? root.headerHeight + 4 : 0
      width: parent.width
      height: parent.height - y

      Grid {
        id: gaugeRow
        visible: root.tier !== "text"
        x: (root.ringAreaWidth - width) / 2
        y: root.graphBeside ? (body.height - height) / 2 : 0
        columns: root.pack.cols
        columnSpacing: root.ringColumnSpacing
        rowSpacing: root.gap

        CircularGauge {
          objectName: "networkDownloadGauge"
          value: Math.min(100, root.rxSpeed / root.scaleBytes * 100)
          animateValue: false
          label: "DOWN"
          displayText: root.sampleReady ? (root.compactRingNumbers ? Model.formatSpeedCompact(root.rxSpeed) : Model.formatSpeed(root.rxSpeed)) : "—"
          subLabel: root.sampleReady ? root.scaleLabel : root.sampleState
          labelSpacing: 8 * root.textScale
          textScale: root.textScale
          labelPlacement: root.tier === "strip" ? "right" : "below"
          labelWidth: 76 * root.textScale
          accentColor: root.accentColor
          textColor: root.textColor
          diameter: root.effectiveGaugeDiameter
        }

        CircularGauge {
          value: Math.min(100, root.txSpeed / root.scaleBytes * 100)
          animateValue: false
          label: "UP"
          displayText: root.sampleReady ? (root.compactRingNumbers ? Model.formatSpeedCompact(root.txSpeed) : Model.formatSpeed(root.txSpeed)) : "—"
          subLabel: root.sampleReady ? root.scaleLabel : root.sampleState
          labelSpacing: 8 * root.textScale
          textScale: root.textScale
          labelPlacement: root.tier === "strip" ? "right" : "below"
          labelWidth: 76 * root.textScale
          accentColor: root.accentColor
          textColor: root.textColor
          diameter: root.effectiveGaugeDiameter
        }
      }

      // Text tier: the card is too small for a readable ring.
      Grid {
        objectName: "networkTextTier"
        visible: root.tier === "text"
        x: (root.ringAreaWidth - width) / 2
        y: root.graphBeside ? (body.height - height) / 2 : 0
        columns: root.textLayout.cols
        columnSpacing: root.textLayout.cols > 1 ? root.textFont : 0
        rowSpacing: 2
        Repeater {
          model: [{label:"DOWN",speed:root.rxSpeed},{label:"UP",speed:root.txSpeed}]
          Row {
            required property var modelData
            width: Math.min((root.ringAreaWidth - (root.textLayout.cols - 1) * root.textFont) / root.textLayout.cols, speedLabel.implicitWidth + spacing + speedValue.implicitWidth + 1)
            height: root.textFont * 1.3
            spacing: root.textFont * 0.5
            Text {
              id: speedLabel
              anchors.verticalCenter: parent.verticalCenter
              text: parent.modelData.label
              textFormat: Text.PlainText
              color: Theme.resolveMutedColor(root.textColor)
              font.family: Style.font.family
              font.pixelSize: root.textFont
              font.weight: T.weight.semibold
            }
            Text {
              id: speedValue
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, parent.width - speedLabel.width - parent.spacing)
              text: root.sampleReady ? Model.formatSpeed(parent.modelData.speed) : "—"
              textFormat: Text.PlainText
              color: root.accentColor
              font.family: Style.font.family
              font.pixelSize: root.textFont
              font.weight: T.weight.bold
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
        visible: root.graphShown
        readonly property real logicalWidth: Math.max(0, root.graphWidth)
        readonly property real logicalHeight: Math.max(0, root.graphHeight)
        readonly property real paintScale: Math.max(1, Math.min(4, root.contentScale))
        x: root.graphBeside ? root.ringAreaWidth + root.gap : (body.width - logicalWidth) / 2
        y: root.graphBeside ? (body.height - logicalHeight) / 2 : root.ringAreaHeight + root.gap
        width: logicalWidth * paintScale
        height: logicalHeight * paintScale
        scale: 1 / paintScale
        transformOrigin: Item.TopLeft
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
          ctx.reset()
          ctx.clearRect(0, 0, historyGraph.width, historyGraph.height)
          ctx.scale(historyGraph.paintScale, historyGraph.paintScale)
          var width = historyGraph.logicalWidth, height = historyGraph.logicalHeight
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
}
