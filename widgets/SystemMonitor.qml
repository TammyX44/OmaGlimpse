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
import "../lib/WidgetTokens.js" as T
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
  // Compact only when the preferred rings plus full labels cannot fit. A fixed
  // height breakpoint made a taller card suddenly halve its ring diameter.
  readonly property real fullLayoutHeight: root.baseGaugeDiameter + 40
    + (root.showGpu ? 78 : 40 + (root.historyEligible ? root.historyBlockHeight : 0))
  readonly property bool compactLayout: root.stacked ? root.stackCompact : root.rowCompact
  readonly property int contentPadding: root.compactLayout || root.stacked ? T.padding.compact : T.padding.card
  readonly property int gaugeSpacing: root.compactLayout || root.stacked ? T.spacing.sm : T.spacing.lg
  // Compact layouts hide the graphs, so the minimum is unchanged.
  readonly property real minimumCardHeight: root.stacked ? root.stackGrid.minHeight + 2 * T.padding.compact
    : root.showGpu ? 110 : 80
  // One-minute CPU and RAM trends sit under their rings. They are drawn only
  // when the rings are big enough to carry them and the card is not compact.
  readonly property bool historyEligible: root.showHistory && (root.showCpu || root.showRam)
    && root.baseGaugeDiameter >= T.sparkline.minRingDiameter
  readonly property bool historyVisible: root.historyEligible && !root.compactLayout && !root.stacked
  readonly property real historyBlockHeight: T.spacing.sm + T.sparkline.height
  readonly property real ringStackHeight: 8 + gaugeFont.height + T.spacing.xs + gaugeFont.height
  // Rendered label rows round up to whole pixels; the graph reserves for that.
  readonly property real ringStackReserve: 8 + Math.ceil(gaugeFont.height) + T.spacing.xs + Math.ceil(gaugeFont.height)
  readonly property int visibleGaugeCount: (root.showCpu ? 1 : 0) + (root.showRam ? 1 : 0) + (root.showGpu ? 1 : 0)
  // Width a ring may take on a manual card; Auto width has no such limit.
  readonly property real ringWidthRoom: (root.widgetCardWidth - 40 - (root.visibleGaugeCount - 1) * 16)
    / Math.max(1, root.visibleGaugeCount)
  // The preferred ring: the configured diameter, shrunk to a narrow card. It
  // decides the compact layout, so a wider card never tips a height into it.
  readonly property real baseGaugeDiameter: root.widgetCardWidth <= 0 ? root.widgetGaugeDiameter
    : Math.max(40, Math.min(root.widgetGaugeDiameter, root.ringWidthRoom))
  readonly property real autoCardWidth: Math.max(300,
    root.widgetGaugeDiameter * root.visibleGaugeCount + Math.max(0, root.visibleGaugeCount - 1) * 16 + 40)
  // The ring the width allows: each pixel of ring room beyond what the Auto
  // width gives grows the ring, up to Sizing.ringCap. Equals the base otherwise.
  readonly property real grownGaugeDiameter: root.widgetCardWidth <= 0 ? root.widgetGaugeDiameter
    : Sizing.ringDiameter(root.widgetGaugeDiameter, root.ringWidthRoom,
      (root.autoCardWidth - 40 - (root.visibleGaugeCount - 1) * 16) / Math.max(1, root.visibleGaugeCount), 40)
  // The side-by-side layout: what a manual card has always done.
  readonly property bool rowCompact: root.requestedHeight > 0 && root.requestedHeight < root.fullLayoutHeight
  readonly property int rowPadding: root.rowCompact ? T.padding.compact : T.padding.card
  readonly property bool rowHistory: root.historyEligible && !root.rowCompact
  readonly property real rowDiameter: root.requestedHeight > 0
    ? Math.max(40, Math.min(root.rowCompact ? root.baseGaugeDiameter : root.grownGaugeDiameter,
      root.requestedHeight - 2 * root.rowPadding - (root.showGpu ? (root.rowCompact ? 52 : 78)
        : 40 + (root.rowHistory ? root.historyBlockHeight : 0))))
    : root.grownGaugeDiameter
  // Rings at their smallest need this much width to sit in one row.
  readonly property bool rowFits: root.widgetCardWidth <= 0
    || root.visibleGaugeCount * 40 + (root.visibleGaugeCount - 1) * T.spacing.sm + 2 * T.padding.compact <= root.widgetCardWidth
  // Labels shrink (compact) only when the full ones would not fit at all.
  readonly property var stackFull: Sizing.ringGrid(root.visibleGaugeCount,
    root.widgetCardWidth - 2 * T.padding.compact, root.requestedHeight - 2 * T.padding.compact,
    T.spacing.sm, root.showGpu ? 78 : 38, 40, Sizing.ringCap(root.widgetGaugeDiameter))
  readonly property var stackShort: Sizing.ringGrid(root.visibleGaugeCount,
    root.widgetCardWidth - 2 * T.padding.compact, root.requestedHeight - 2 * T.padding.compact,
    T.spacing.sm, root.showGpu ? 52 : 22, 40, Sizing.ringCap(root.widgetGaugeDiameter))
  readonly property bool stackCompact: !root.stackFull.fits
  readonly property var stackGrid: root.stackCompact ? root.stackShort : root.stackFull
  // Rings stack in as few columns as give the largest ring when the row cannot
  // hold them at all, or when stacking clearly gives them more room.
  readonly property bool stacked: root.widgetCardWidth > 0 && root.requestedHeight > 0
    && root.visibleGaugeCount > 1 && (!root.rowFits
      || (root.ringWidthRoom < 64 && root.stackFull.fits && root.stackFull.diameter >= root.rowDiameter + 16))
  readonly property real effectiveGaugeDiameter: root.stacked ? root.stackGrid.diameter : root.rowDiameter

  color: root.cardColor
  borderSpec: Border.surfaceSpec("widget", "border", root.borderColor, 1)
  radius: root.cardRadius
  padding: root.contentPadding

  width: widgetCardWidth > 0 ? widgetCardWidth : root.autoCardWidth
  readonly property real ringStackWithHistory: root.historyEligible
    ? root.ringStackReserve + root.historyBlockHeight : root.ringStackHeight
  readonly property real naturalCardHeight: root.visibleGaugeCount === 0 ? 80 : Math.max(80, root.grownGaugeDiameter
    + (root.showGpu ? Math.max(78, root.ringStackWithHistory) : root.ringStackWithHistory) + 40)
  height: Sizing.cardHeight(root.widgetCfg.cardHeight, root.naturalCardHeight, root.minimumCardHeight)
  FontMetrics { id: gaugeFont; font.family: Style.font.family; font.pixelSize: T.type.label }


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
    }
  }

  // Read /proc/stat via FileView — no process spawn
  FileView {
    id: cpuStatFile
    path: root.samplingActive && root.showCpu ? "/proc/stat" : ""
    watchChanges: false
    printErrors: false
    onLoaded: root.updateCpuStat(text())
    onLoadFailed: {
      root.cpuReady = false
      root.prevCpuStat = null
      root.cpuUser = root.cpuSystem = 0
      root.recordHistory("cpu", Date.now(), null)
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
    if (root.samplingActive) Qt.callLater(root.refresh)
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
    width: Math.max(0, parent.width - 2 * T.padding.card)
  }


  // The graphs share one baseline under the taller of the two ring stacks,
  // reserved up front so the first labels appearing cannot nudge them.
  readonly property real historyY: Math.max(root.ringStackHeightActual, root.effectiveGaugeDiameter + root.ringStackReserve)
    + T.spacing.sm
  readonly property real ringStackHeightActual: Math.max(root.showCpu ? cpuGauge.height : 0, root.showRam ? ramGauge.height : 0)
  readonly property real ringBlockHeight: root.historyVisible ? root.historyY + T.sparkline.height : root.ringStackHeightActual

  // A wide card whose rings are limited by its height spreads them across the
  // width instead of bunching them in the middle.
  readonly property real ringSpread: root.widgetCardWidth > 0 && !root.stacked && root.visibleGaugeCount > 1
    ? Math.max(0, Math.min(120, (root.widgetCardWidth - 2 * root.contentPadding - root.visibleGaugeCount * root.effectiveGaugeDiameter
      - (root.visibleGaugeCount - 1) * root.gaugeSpacing) / (root.visibleGaugeCount + 1) - root.gaugeSpacing)) : 0

  Grid {
    id: gaugeRow
    objectName: "widgetSizingContent"
    anchors.centerIn: parent
    columns: root.stacked ? root.stackGrid.cols : Math.max(1, root.visibleGaugeCount)
    columnSpacing: root.gaugeSpacing + root.ringSpread
    rowSpacing: root.gaugeSpacing

    Item {
      id: cpuBlock
      visible: root.showCpu
      width: cpuGauge.width
      height: root.ringBlockHeight

      CircularGauge {
        id: cpuGauge
        value: root.cpuValue
        displayText: root.cpuReady ? "" : "—"
        label: "CPU"
        subLabel: !root.compactLayout && root.cpuUser > 0 ? Math.round(root.cpuUser)
          + (root.effectiveGaugeDiameter < 64 ? "% usr" : "% user") : ""
        accentColor: root.cpuColor
        textColor: root.textColor
        subTextColor: Theme.resolveMutedColor(root.textColor)
        diameter: root.effectiveGaugeDiameter
        labelSpacing: root.compactLayout ? 3 : 8
        Accessible.description: "CPU " + Math.round(root.cpuValue) + " percent, " + Math.round(root.cpuUser) + " percent user"
      }

      Sparkline {
        objectName: "cpuHistoryGraph"
        visible: root.historyVisible
        y: root.historyY
        width: parent.width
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
      width: ramGauge.width
      height: root.ringBlockHeight

      CircularGauge {
        id: ramGauge
        value: root.memValue
        displayText: root.memReady ? "" : "—"
        label: "RAM"
        subLabel: !root.compactLayout && root.ramUsedGb > 0
          ? (root.effectiveGaugeDiameter < 64 ? root.ramUsedGb.toFixed(1) + "/" + (root.ramUsedGb + root.ramFreeGb).toFixed(0) + "G"
            : root.ramUsedGb.toFixed(1) + " / " + (root.ramUsedGb + root.ramFreeGb).toFixed(1) + " GB") : ""
        accentColor: root.ramColor
        textColor: root.textColor
        subTextColor: Theme.resolveMutedColor(root.textColor)
        diameter: root.effectiveGaugeDiameter
        labelSpacing: root.compactLayout ? 3 : 8
        Accessible.description: "Memory " + root.ramUsedGb.toFixed(1) + " GB used"
      }

      Sparkline {
        objectName: "ramHistoryGraph"
        visible: root.historyVisible
        y: root.historyY
        width: parent.width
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
      compact: root.compactLayout
      visible: root.showGpu
      onSelected: function(deviceId) { root.gpuSelected(deviceId) }
    }
  }
}
