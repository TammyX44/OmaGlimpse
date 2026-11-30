import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/WidgetModel.js" as Model
import "../lib/WidgetConfig.js" as Config
import "../lib/WidgetTheme.js" as Theme
import "../lib/SamplingModel.js" as Sampling
import "../lib/MetricHistory.js" as History
import "../lib/WidgetSizing.js" as Sizing
import "../lib/SizeTier.js" as Tier
import "../lib/WidgetTokens.js" as T
import "../lib/ReadingAlert.js" as Alert
import "../components"

// System monitor card: CPU, RAM, and GPU circular gauges.
// Colors, refresh interval, and sub-widget visibility are config-driven.
BorderSurface {
  id: root

  // --- Properties set by Widgets.qml ---
  property string widgetId: "systemMonitor"
  property var config: ({})
  property color cardColor: Qt.rgba(0.09, 0.09, 0.10, 0.95)
  property color borderColor: Qt.rgba(1, 1, 1, 0.12)
  property color textColor: Commons.Color.foreground
  property color accentColor: Commons.Color.accent
  property real cardRadius: T.radius.card
  property real gaugeDiameter: 120
  property var gpuMonitor: null
  property bool editMode: false
  property bool samplingEnabled: true
  property real samplingMultiplier: 1
  readonly property bool samplingActive: root.samplingEnabled && root.visible
  // Sustained-reading highlight (lib/ReadingAlert.js): the worst of CPU and RAM.
  readonly property bool alertEnabled: Alert.enabledFor(root.config, root.widgetId)
  readonly property int alertLevel: Alert.worst([cpuAlert.level, ramAlert.level])
  SustainedAlert {
    id: cpuAlert
    objectName: "cpuAlert"
    kind: "cpu"
    active: root.alertEnabled && root.samplingActive && root.showCpu
  }
  SustainedAlert {
    id: ramAlert
    objectName: "ramAlert"
    kind: "ram"
    active: root.alertEnabled && root.samplingActive && root.showRam
  }
  signal gpuSelected(string deviceId)

  // --- Config-driven settings ---
  readonly property var widgetCfg: Config.widgetConfig(root.config, root.widgetId) || {}
  readonly property int refreshInterval: Config.widgetRefreshInterval(root.config, root.widgetId)
  readonly property bool showCpu: root.widgetCfg.showCpu !== false
  readonly property bool showRam: root.widgetCfg.showRam !== false
  readonly property bool showGpu: root.widgetCfg.showGpu !== false
  readonly property bool showHistory: root.widgetCfg.showHistory !== false
  readonly property real widgetGaugeDiameter: Number(root.widgetCfg.gaugeDiameter) || root.gaugeDiameter
  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property real requestedHeight: Sizing.requestedHeight(root.widgetCfg.cardHeight)
  // Set by Widgets.qml: how many times larger than this layout the card is drawn.
  property real contentScale: 1
  readonly property int visibleGaugeCount: (root.showCpu ? 1 : 0) + (root.showRam ? 1 : 0) + (root.showGpu ? 1 : 0)
  readonly property bool historyWanted: root.showHistory && (root.showCpu || root.showRam)

  // --- Size response (see lib/SizeTier.js and README "How cards respond to size") ---
  // Auto height keeps the classic row: the ring (the configured one, grown by
  // any width beyond the Auto width), labels and trends under it, with exactly
  // the footprint it always had.
  readonly property real autoCardWidth: Math.max(300,
    root.widgetGaugeDiameter * root.visibleGaugeCount + Math.max(0, root.visibleGaugeCount - 1) * 16 + 40)
  // Labels grow only once a ring is larger than the configured one.
  readonly property real labelRef: Math.max(110, root.widgetGaugeDiameter)
  function ringRoom(width) { return (width - 40 - (root.visibleGaugeCount - 1) * 16) / Math.max(1, root.visibleGaugeCount) }
  readonly property real autoRing: root.widgetCardWidth <= 0 ? root.widgetGaugeDiameter
    : Sizing.ringDiameter(root.widgetGaugeDiameter, root.ringRoom(root.widgetCardWidth), root.ringRoom(root.autoCardWidth), 40)
  readonly property real ringStackReserve: 8 + Math.ceil(gaugeFont.height) + T.spacing.xs + Math.ceil(gaugeFont.height)
  readonly property real ringStackWithHistory: root.historyWanted ? root.ringStackReserve + T.spacing.sm + T.sparkline.height
    : root.ringStackReserve
  // A grown ring has proportionally larger labels; the height makes room for them.
  readonly property real naturalCardHeight: root.visibleGaugeCount === 0 ? 80 : Math.max(80, root.autoRing
    + (root.showGpu ? Math.max(78, root.ringStackWithHistory) : root.ringStackWithHistory) + 40,
    Math.ceil(Tier.naturalHeight(root.autoRing + Tier.ringK(root.autoRing, root.labelRef) * root.labelBlock(root.historyWanted))))
  FontMetrics { id: gaugeFont; font.family: Style.font.family; font.pixelSize: T.type.label }
  // A manual card is exactly the size asked for, down to the 120 x 56 floor.
  readonly property real minimumCardHeight: Sizing.minCardHeight
  readonly property real minimumCardWidth: Sizing.minCardWidth
  // Height of the labels (and trend) under a ring at text scale 1.
  function labelBlock(withTrend) {
    return Math.max(root.showGpu ? 78 : 0, (root.showCpu || root.showRam ? 38 : 0) + (withTrend ? 32 : 0))
  }
  readonly property real padX: Tier.padX(root.width)
  readonly property real padY: Tier.padY(root.height)
  readonly property real innerWidth: Math.max(0, root.width - 2 * root.padX)
  readonly property real innerHeight: Math.max(0, root.height - 2 * root.padY)
  readonly property real blockGap: 8
  readonly property var pack: Tier.ringPack({ n: Math.max(1, root.visibleGaugeCount),
    width: root.innerWidth, height: root.innerHeight, gap: root.blockGap,
    below: { label: root.showCpu || root.showRam ? 38 : 0, trend: 32, min: root.showGpu ? 78 : 0,
      compactLabel: root.showCpu || root.showRam ? 22 : 0, compactMin: root.showGpu ? 52 : 0 },
    right: { label: 80, lines: 34, trend: 1.6 }, trend: root.historyWanted, minGrid: 40, minStrip: 34, refDiameter: root.labelRef,
    maxDiameter: root.requestedHeight <= 0 ? root.autoRing : Infinity })
  readonly property string tier: root.pack.mode
  readonly property real effectiveGaugeDiameter: root.pack.d
  readonly property real textScale: root.pack.k
  // Compact labels: CPU/RAM drop their detail line, the GPU its hardware name.
  readonly property bool compactLayout: root.tier !== "grid" || root.pack.compact
  readonly property bool historyVisible: root.pack.trend && root.tier !== "text"
  // Blocks share the spare room evenly (space-evenly) in both directions.
  readonly property var spreadX: Tier.spread(root.innerWidth, root.pack.cols, root.pack.blockWidth, root.blockGap)
  readonly property real blockHeight: root.historyVisible && root.tier === "grid"
    ? Math.max(root.pack.blockHeight, root.trendY + root.trendHeight) : root.pack.blockHeight
  readonly property var spreadY: Tier.spread(root.innerHeight, root.pack.rows, root.blockHeight, root.blockGap)
  // Position of the i-th visible block; a short last row is centred.
  function blockX(i) {
    var cols = root.pack.cols, row = Math.floor(i / cols), inRow = Math.min(cols, root.visibleGaugeCount - row * cols)
    var stepX = root.pack.blockWidth + root.spreadX.gap
    return root.padX + root.spreadX.lead + (cols - inRow) * stepX / 2 + (i % cols) * stepX
  }
  function blockY(i) {
    return root.padY + root.spreadY.lead + Math.floor(i / root.pack.cols) * (root.blockHeight + root.spreadY.gap)
  }
  readonly property int cpuIndex: 0
  readonly property int ramIndex: root.showCpu ? 1 : 0
  readonly property int gpuIndex: (root.showCpu ? 1 : 0) + (root.showRam ? 1 : 0)
  // Text tier: one "LABEL value" line per metric, sized to the space.
  readonly property var textLayout: Tier.textGrid(root.visibleGaugeCount, root.innerWidth, root.innerHeight, 13, 2)
  readonly property real textFont: Math.max(Tier.minFont, Math.min(18,
    Math.floor((root.innerHeight / root.textLayout.rows) * 0.62),
    Math.floor(root.innerWidth / root.textLayout.cols / 5.6)))

  color: root.cardColor
  borderSpec: Tier.scaledBorder(Border.surfaceSpec("widget", "border", root.borderColor, 1), root.contentScale)
  radius: root.cardRadius / Math.max(1, root.contentScale)

  width: widgetCardWidth > 0 ? widgetCardWidth : root.autoCardWidth
  height: Sizing.cardHeight(root.widgetCfg.cardHeight, root.naturalCardHeight, root.minimumCardHeight)



  // --- CPU data ---
  property var prevCpuStat: null
  property real cpuValue: 0
  property real memValue: 0
  property bool cpuReady: false
  property bool memReady: false
  property real cpuUser: 0
  property real cpuSystem: 0
  property real ramUsedGb: 0
  property real ramFreeGb: 0
  // Recent readings for the trend graphs. They grow only when a sample lands.
  property var cpuHistory: []
  property var ramHistory: []
  property real cpuHistoryTime: 0
  property real ramHistoryTime: 0
  // Set by a pause or a lost baseline: the next reading starts a new line.
  property bool cpuHistoryBreak: false
  property bool ramHistoryBreak: false
  // Points recorded while power saver slowed sampling are further apart than the
  // current interval, so the tolerance follows the widest interval seen since
  // the history was last cleared, not just the one in effect now.
  property real historyWidestMs: 0
  readonly property real historyMaxGapMs: Math.max(root.historyWidestMs,
    Sampling.interval(root.refreshInterval, root.samplingMultiplier)) * 2.5
  readonly property color cpuColor: Theme.resolveGaugeColor(root.config, root.widgetId, root.cpuValue, root.accentColor)
  readonly property color ramColor: Theme.resolveGaugeColor(root.config, root.widgetId, root.memValue, root.accentColor)

  // value === null records a gap (the reading was unavailable).
  function recordHistory(kind, timestamp, value) {
    if (!root.samplingActive || !root.showHistory) return
    root.historyWidestMs = Math.max(root.historyWidestMs, Sampling.interval(root.refreshInterval, root.samplingMultiplier))
    var key = kind + "History"
    var history = root[key]
    if (value === null) history = History.append(history, timestamp, null, true)
    else if (root[kind + "HistoryBreak"]) history = History.appendAfterBreak(history, timestamp, value)
    else history = History.append(history, timestamp, value, false)
    root[kind + "HistoryBreak"] = false
    root[key] = history
    root[kind + "HistoryTime"] = timestamp
  }
  function breakHistory(kind) { root[kind + "HistoryBreak"] = true }

  function refresh() {
    if (!root.samplingActive) return
    if (root.showRam) memInfoFile.reload()
    if (root.showCpu) cpuStatFile.reload()
  }

  function updateMemInfo(raw, timestamp) {
    if (!root.samplingActive) return
    var now = timestamp === undefined ? Date.now() : timestamp
    var info = Model.parseMemInfo(raw)
    root.memReady = info.valid
    if (info.valid) root.memValue = info.percent
    root.recordHistory("ram", now, info.valid ? info.percent : null)
    ramAlert.feed(info.valid ? info.percent : NaN)
    ramUsedGb = info.usedGb
    ramFreeGb = info.freeGb
  }

  function updateCpuStat(raw, timestamp) {
    if (!root.samplingActive) return
    var now = timestamp === undefined ? Date.now() : timestamp
    var next = Model.parseCpuStat(raw)
    if (next) {
      var percent = Model.cpuSnapshotPercent(prevCpuStat, next)
      root.cpuReady = percent !== null
      if (root.cpuReady) {
        root.cpuValue = percent
        root.recordHistory("cpu", now, percent)
        cpuAlert.feed(percent)
      }
      var bd = Model.cpuBreakdown(prevCpuStat, next)
      cpuUser = bd.user
      cpuSystem = bd.system
      prevCpuStat = next
    } else {
      root.cpuReady = false
      root.prevCpuStat = null
      root.cpuUser = root.cpuSystem = 0
      root.recordHistory("cpu", now, null)
      cpuAlert.feed(NaN)
    }
  }

  // Read /proc/meminfo via FileView — no process spawn
  FileView {
    id: memInfoFile
    path: root.samplingActive && root.showRam ? "/proc/meminfo" : ""
    watchChanges: false
    printErrors: false
    onLoaded: root.updateMemInfo(text())
    onLoadFailed: {
      root.memReady = false
      root.ramUsedGb = root.ramFreeGb = 0
      root.recordHistory("ram", Date.now(), null)
      ramAlert.feed(NaN)
    }
  }

  // Read /proc/stat via FileView — no process spawn
  FileView {
    id: cpuStatFile
    objectName: "cpuStatFile"
    path: root.samplingActive && root.showCpu ? "/proc/stat" : ""
    watchChanges: false
    printErrors: false
    onLoaded: root.updateCpuStat(text())
    onLoadFailed: {
      root.cpuReady = false
      root.prevCpuStat = null
      root.cpuUser = root.cpuSystem = 0
      root.recordHistory("cpu", Date.now(), null)
      cpuAlert.feed(NaN)
    }
  }

  Timer {
    objectName: "systemSamplingTimer"
    interval: Sampling.interval(root.refreshInterval, root.samplingMultiplier)
    running: root.samplingActive && (root.showCpu || root.showRam)
    repeat: true
    onTriggered: root.refresh()
  }

  onShowHistoryChanged: {
    root.cpuHistory = []
    root.ramHistory = []
    root.cpuHistoryBreak = root.ramHistoryBreak = false
    root.historyWidestMs = 0
  }
  onShowCpuChanged: {
    root.prevCpuStat = null
    root.cpuReady = false
    root.breakHistory("cpu")
    if (root.showCpu) Qt.callLater(root.refresh)
  }
  onShowRamChanged: {
    root.breakHistory("ram")
    if (root.showRam) Qt.callLater(root.refresh)
  }
  onSamplingActiveChanged: {
    // A pause adds no points; the first reading after it starts a new line.
    root.breakHistory("cpu")
    root.breakHistory("ram")
    root.prevCpuStat = null
    root.cpuReady = false
    root.cpuUser = root.cpuSystem = 0
    if (root.samplingActive) {
      Qt.callLater(root.refresh)
      firstCpuTimer.restart()
    } else firstCpuTimer.stop()
  }
  // CPU use needs two /proc/stat readings. After a resume (a workspace rule
  // shows the card again) take the second one soon, so the ring is not left
  // on a dash for a whole interval.
  Timer {
    id: firstCpuTimer
    objectName: "systemFirstCpuTimer"
    interval: 300
    repeat: false
    onTriggered: if (root.samplingActive && root.showCpu && !root.cpuReady) cpuStatFile.reload()
  }

  Component.onCompleted: root.refresh()
  Text {
    anchors.centerIn: parent
    visible: root.visibleGaugeCount === 0
    textFormat: Text.PlainText
    text: "No system metrics enabled"
    color: Theme.resolveMutedColor(root.textColor)
    font.family: Style.font.family
    font.pixelSize: T.type.title
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.WordWrap
    width: Math.max(0, parent.width - 2 * root.padX)
  }

  readonly property string cpuDetail: root.pack.compact ? "" : root.cpuUser > 0 ? Math.round(root.cpuUser)
    + (root.effectiveGaugeDiameter < 64 && root.tier === "grid" ? "% usr" : "% user") : ""
  readonly property string ramDetail: !root.pack.compact && root.ramUsedGb > 0
    ? (root.effectiveGaugeDiameter < 64 && root.tier === "grid"
      ? root.ramUsedGb.toFixed(1) + "/" + (root.ramUsedGb + root.ramFreeGb).toFixed(0) + "G"
      : root.ramUsedGb.toFixed(1) + " / " + (root.ramUsedGb + root.ramFreeGb).toFixed(1) + " GB") : ""
  readonly property real labelWidth: 80 * root.textScale
  // Trend placement inside a block: under the labels (grid) or beside them (strip).
  // Strip: beside the labels (wide strips) or under them in the label column.
  readonly property bool trendBeside: root.tier === "strip" && root.pack.trendPlace === "beside"
  readonly property bool trendUnderLabels: root.tier === "strip" && root.pack.trendPlace === "under"
  readonly property real stripLabelHeight: 34 * root.textScale
  readonly property real underTrendHeight: Math.min(root.effectiveGaugeDiameter - root.stripLabelHeight - 8 * root.textScale,
    Math.max(24 * root.textScale, root.effectiveGaugeDiameter * 0.4))
  readonly property real stripLabelTop: root.trendUnderLabels
    ? (root.effectiveGaugeDiameter - (root.stripLabelHeight + 8 * root.textScale + root.underTrendHeight)) / 2 : -1
  readonly property real trendX: root.trendBeside ? root.effectiveGaugeDiameter + root.textScale * (8 + 80 + 8)
    : root.trendUnderLabels ? root.effectiveGaugeDiameter + 8 * root.textScale : 0
  readonly property real trendY: root.trendBeside ? root.effectiveGaugeDiameter * 0.2
    : root.trendUnderLabels ? root.stripLabelTop + root.stripLabelHeight + 8 * root.textScale
    : root.effectiveGaugeDiameter + root.textScale * ((root.pack.compact ? 22 : 38) + 8)
  readonly property real trendWidth: root.trendBeside ? root.effectiveGaugeDiameter * 1.6
    : root.trendUnderLabels ? root.labelWidth : root.effectiveGaugeDiameter
  // Under the rings the trend takes the row's spare height, up to three times its own.
  readonly property real rowSpare: root.innerHeight / Math.max(1, root.pack.rows) - root.blockGap
    - (root.effectiveGaugeDiameter + root.textScale * ((root.pack.compact ? 22 : 38) + 8))
  readonly property real trendHeight: root.trendBeside ? root.effectiveGaugeDiameter * 0.6
    : root.trendUnderLabels ? root.underTrendHeight
    : Math.max(24 * root.textScale, Math.min(72 * root.textScale, root.rowSpare))

  Item {
    id: gaugeRow
    objectName: "widgetSizingContent"
    visible: root.visibleGaugeCount > 0 && root.tier !== "text"
    anchors.fill: parent

    Item {
      id: cpuBlock
      visible: root.showCpu
      x: root.blockX(root.cpuIndex); y: root.blockY(root.cpuIndex)
      width: root.pack.blockWidth; height: root.blockHeight

      CircularGauge {
        id: cpuGauge
        besideLabelTop: root.stripLabelTop
        value: root.cpuValue
        displayText: root.cpuReady ? "" : "—"
        label: "CPU"
        subLabel: root.cpuDetail
        accentColor: root.cpuColor
        textColor: root.textColor
        subTextColor: Theme.resolveMutedColor(root.textColor)
        diameter: root.effectiveGaugeDiameter
        textScale: root.textScale
        labelPlacement: root.tier === "strip" ? "right" : "below"
        labelWidth: root.labelWidth
        labelSpacing: (root.pack.compact ? 3 : 8) * root.textScale
        Accessible.description: "CPU " + Math.round(root.cpuValue) + " percent, " + Math.round(root.cpuUser) + " percent user"
      }

      Sparkline {
        objectName: "cpuHistoryGraph"
        visible: root.historyVisible
        x: root.trendX; y: root.trendY
        width: root.trendWidth; height: root.trendHeight
        renderScale: root.contentScale
        points: root.cpuHistory
        now: root.cpuHistoryTime
        maxGapMs: root.historyMaxGapMs
        lineColor: root.cpuColor
        textColor: root.textColor
        label: "CPU"
        valueText: Math.round(root.cpuValue) + "%"
      }
    }

    Item {
      id: ramBlock
      visible: root.showRam
      x: root.blockX(root.ramIndex); y: root.blockY(root.ramIndex)
      width: root.pack.blockWidth; height: root.blockHeight

      CircularGauge {
        id: ramGauge
        besideLabelTop: root.stripLabelTop
        value: root.memValue
        displayText: root.memReady ? "" : "—"
        label: "RAM"
        subLabel: root.ramDetail
        accentColor: root.ramColor
        textColor: root.textColor
        subTextColor: Theme.resolveMutedColor(root.textColor)
        diameter: root.effectiveGaugeDiameter
        textScale: root.textScale
        labelPlacement: root.tier === "strip" ? "right" : "below"
        labelWidth: root.labelWidth
        labelSpacing: (root.pack.compact ? 3 : 8) * root.textScale
        Accessible.description: "Memory " + root.ramUsedGb.toFixed(1) + " GB used"
      }

      Sparkline {
        objectName: "ramHistoryGraph"
        visible: root.historyVisible
        x: root.trendX; y: root.trendY
        width: root.trendWidth; height: root.trendHeight
        renderScale: root.contentScale
        points: root.ramHistory
        now: root.ramHistoryTime
        maxGapMs: root.historyMaxGapMs
        lineColor: root.ramColor
        textColor: root.textColor
        label: "RAM"
        valueText: Math.round(root.memValue) + "%"
      }
    }

    GpuGauge {
      x: root.blockX(root.gpuIndex) + (root.tier === "strip" ? 0 : (root.pack.blockWidth - width) / 2)
      y: root.blockY(root.gpuIndex)
      devices: root.gpuMonitor ? root.gpuMonitor.devices : []
      selectedId: root.widgetCfg.gpuDevice || ""
      aliases: root.widgetCfg.gpuAliases || ({})
      discoveryReady: root.gpuMonitor ? root.gpuMonitor.discoveryReady : false
      interactive: !root.editMode && !Config.widgetClickThrough(root.config, root.widgetId)
      accentColor: Theme.resolveGaugeColor(root.config, root.widgetId,
        device && device.utilization !== null ? device.utilization : 0, root.accentColor)
      textColor: root.textColor
      subTextColor: Theme.resolveMutedColor(root.textColor)
      diameter: root.effectiveGaugeDiameter
      textScale: root.textScale
      labelPlacement: root.tier === "strip" ? "right" : "below"
      labelWidth: root.labelWidth
      compact: root.pack.compact
      visible: root.showGpu
      onSelected: function(deviceId) { root.gpuSelected(deviceId) }
    }
  }

  // Text tier: the card is too small for any ring to be readable.
  Grid {
    objectName: "systemTextTier"
    visible: root.visibleGaugeCount > 0 && root.tier === "text"
    x: root.padX + (root.innerWidth - width) / 2; y: root.padY + (root.innerHeight - height) / 2
    columns: root.textLayout.cols
    columnSpacing: root.textLayout.cols > 1 ? root.textFont : 0
    rowSpacing: Math.max(2, (root.innerHeight - root.textLayout.rows * root.textFont * 1.3) / Math.max(1, root.textLayout.rows))
    Repeater {
      model: [
        { show: root.showCpu, label: "CPU", value: root.cpuReady ? Math.round(root.cpuValue) + "%" : "—", color: root.cpuColor },
        { show: root.showRam, label: "RAM", value: root.memReady ? Math.round(root.memValue) + "%" : "—", color: root.ramColor },
        { show: root.showGpu, label: "GPU", value: root.gpuText, color: root.accentColor }
      ].filter(function(m) { return m.show })
      Row {
        required property var modelData
        width: Math.min((root.innerWidth - (root.textLayout.cols - 1) * root.textFont) / root.textLayout.cols, metricLabel.implicitWidth + spacing + metricValue.implicitWidth + 1)
        height: root.textFont * 1.3
        spacing: root.textFont * 0.5
        Text {
          id: metricLabel
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: parent.modelData.label
          color: Theme.resolveMutedColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: root.textFont
          font.weight: T.weight.semibold
        }
        Text {
          id: metricValue
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(implicitWidth, parent.width - metricLabel.width - parent.spacing)
          textFormat: Text.PlainText
          text: parent.modelData.value
          color: root.textColor
          elide: Text.ElideRight
          font.family: Style.font.family
          font.pixelSize: root.textFont
          font.weight: T.weight.bold
        }
      }
    }
  }
  readonly property var gpuDevice: {
    var devices = root.gpuMonitor ? root.gpuMonitor.devices : []
    if (!devices || !devices.length) return null
    var id = root.widgetCfg.gpuDevice || ""
    for (var i = 0; i < devices.length; i++) if (devices[i].id === id) return devices[i]
    return devices[0]
  }
  readonly property string gpuText: root.gpuDevice && root.gpuDevice.utilization !== null
    ? Math.round(root.gpuDevice.utilization) + "%" : "—"
}
