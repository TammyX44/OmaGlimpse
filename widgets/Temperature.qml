import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/WidgetModel.js" as Model
import "../lib/WidgetConfig.js" as Config
import "../lib/WidgetTheme.js" as Theme
import "../lib/GpuModel.js" as Gpu
import "../lib/SamplingModel.js" as Sampling
import "../lib/MetricHistory.js" as History
import "../lib/WidgetSizing.js" as Sizing
import "../lib/SizeTier.js" as Tier
import "../lib/WidgetTokens.js" as T
import "../lib/ReadingAlert.js" as Alert
import "../components"

// Temperature sensors card: flat list layout.
// Large hottest temp + status on the left, vertical divider,
// sensor readings (CPU/GPU/FAN) stacked on the right with color dots.
BorderSurface {
  id: root

  property string widgetId: "temperature"
  property var config: ({})
  property color cardColor: Qt.rgba(0.09, 0.09, 0.10, 0.95)
  property color borderColor: Qt.rgba(1, 1, 1, 0.12)
  property color textColor: Commons.Color.foreground
  property color accentColor: Commons.Color.accent
  property real cardRadius: T.radius.card
  property real gaugeDiameter: 120
  property var gpuMonitor: null
  property bool samplingEnabled: true
  property real samplingMultiplier: 1
  readonly property bool samplingActive: root.samplingEnabled && root.visible
  // Sustained-reading highlight (lib/ReadingAlert.js): the hottest sensor, in °C.
  readonly property bool alertEnabled: Alert.enabledFor(root.config, root.widgetId)
  readonly property int alertLevel: tempAlert.level
  SustainedAlert {
    id: tempAlert
    objectName: "tempAlert"
    kind: "temperature"
    active: root.alertEnabled && root.samplingActive
  }
  // Sensors read since sampling (re)started; only these feed the alert, so a
  // temperature from before the card was hidden never counts.
  property var alertFresh: ({})
  function feedAlert() {
    if (!root.samplingActive) return
    var sensors = Array.isArray(root.sensorList) ? root.sensorList : []
    var max = NaN
    for (var i = 0; i < root.temps.length; i++) {
      var r = root.temps[i]
      var on = (r.name === "CPU" && sensors.indexOf("cpu") !== -1 && root.cpuAvailable)
        || (r.name === "GPU" && sensors.indexOf("gpu") !== -1 && root.gpuAvailable)
      var t = Number(r.temp)
      if (on && root.alertFresh[r.name] && isFinite(t) && !(t <= max)) max = t
    }
    tempAlert.feed(max)
  }
  readonly property var gpuDevices: root.gpuMonitor ? root.gpuMonitor.devices : []
  readonly property string selectedGpuId: (Config.widgetConfig(root.config, "systemMonitor") || {}).gpuDevice || ""

  readonly property var widgetCfg: Config.widgetConfig(root.config, root.widgetId) || {}
  readonly property int refreshInterval: Config.widgetRefreshInterval(root.config, root.widgetId)
  readonly property var sensorList: root.widgetCfg.sensors || ["cpu", "gpu"]
  readonly property bool showFan: root.widgetCfg.showFan !== false
  readonly property bool showHistory: root.widgetCfg.showHistory !== false
  readonly property string temperatureUnit: root.widgetCfg.unit === "fahrenheit" ? "fahrenheit" : "celsius"
  readonly property string unitSymbol: root.temperatureUnit === "fahrenheit" ? "°F" : "°C"
  readonly property real requestedHeight: Sizing.requestedHeight(root.widgetCfg.cardHeight)
  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property real widgetGaugeDiameter: Number(root.widgetCfg.gaugeDiameter) || root.gaugeDiameter
  // Set by Widgets.qml: how many times larger than this layout the card is drawn.
  property real contentScale: 1

  // --- Size response (see lib/SizeTier.js and README "How cards respond to size") ---
  readonly property bool cpuRowShown: root.sensorList.indexOf("cpu") !== -1 && root.cpuAvailable
  readonly property bool gpuRowShown: root.sensorList.indexOf("gpu") !== -1 && root.gpuAvailable
  readonly property bool fanRowShown: root.showFan && root.fanRpm >= 0
  readonly property int sensorRows: (root.cpuRowShown ? 1 : 0) + (root.gpuRowShown ? 1 : 0) + (root.fanRowShown ? 1 : 0)
  readonly property real padX: Tier.padX(root.width)
  readonly property real padY: Tier.padY(root.height)
  readonly property real innerWidth: Math.max(0, root.width - 2 * root.padX)
  readonly property real innerHeight: Math.max(0, root.height - 2 * root.padY)
  // Auto height keeps the classic size (u = 1); a manual box scales to fill.
  readonly property var pack: Tier.tempPack({ width: root.innerWidth, height: root.innerHeight,
    sensors: root.sensorRows, trend: root.showHistory, maxScale: root.requestedHeight <= 0 ? 1 : Infinity,
    // Auto height keeps the normal graph; a manual box gives it the spare room.
    trendMax: root.requestedHeight <= 0 ? T.sparkline.height + T.spacing.xxs + Math.ceil(captionFont.height) : Infinity })
  readonly property string tier: root.pack.mode
  readonly property real u: root.pack.u
  readonly property bool narrowLayout: root.tier === "column"
  readonly property bool shortLayout: root.tier === "line"
  readonly property bool compactLayout: root.tier !== "split"
  readonly property bool historyVisible: root.pack.trend
  readonly property int heroFontSize: Math.round((root.shortLayout ? 28 : T.type.hero) * root.u)
  readonly property real detailFontSize: Math.max(Tier.minFont, Math.round(T.type.title * root.u * 2) / 2)
  readonly property real statusFontSize: Math.max(Tier.minFont, Math.round(T.type.label * root.u * 2) / 2)
  readonly property real unitFontSize: Math.max(Tier.minFont, Math.round((root.shortLayout ? 14 : 16) * root.u))
  readonly property real captionFontSize: Math.max(Tier.minFont, Math.round(T.type.caption * Math.min(1.6, Math.max(1, root.u)) * 2) / 2)
  readonly property real captionHeight: Math.ceil(root.captionFontSize * 1.4)
  readonly property real minimumCardHeight: Sizing.minCardHeight
  readonly property real minimumCardWidth: Sizing.minCardWidth
  // Block geometry (see SizeTier.tempPack): base sizes times u.
  readonly property real blockWidth: root.pack.blockWidth
  readonly property real blockHeight: root.pack.blockHeight
  readonly property real trendHeight: root.pack.trendHeight
  readonly property real contentHeight: root.blockHeight + (root.historyVisible ? 8 + root.trendHeight : 0)

  color: root.cardColor
  borderSpec: Tier.scaledBorder(Border.surfaceSpec("widget", "border", root.borderColor, 1), root.contentScale)
  radius: root.cardRadius / Math.max(1, root.contentScale)

  width: widgetCardWidth > 0 ? widgetCardWidth : 240
  // Auto height: the classic 110 px block plus the trend, as always.
  readonly property real historyBlockHeight: T.spacing.sm + T.sparkline.height + T.spacing.xxs + Math.ceil(captionFont.height)
  readonly property real naturalCardHeight: 110 + (root.showHistory ? root.historyBlockHeight : 0)
  FontMetrics { id: captionFont; font.family: Style.font.family; font.pixelSize: T.type.caption }
  height: Sizing.cardHeight(root.widgetCfg.cardHeight, root.naturalCardHeight, root.minimumCardHeight)

  // --- State ---
  property var temps: []
  property real hottestTemp: 0
  property real animatedHottestTemp: 0
  property bool tempSampleReady: false
  property string hottestSensor: ""
  // Only a jump of a few degrees sweeps; each animated frame redraws the
  // whole layer-shell window, so ordinary sensor jitter snaps instead.
  readonly property real tempAnimateThreshold: 3
  NumberAnimation {
    id: tempSweep
    target: root
    property: "animatedHottestTemp"
    duration: 280
    easing.type: Easing.OutCubic
  }
  function setAnimatedTemp(value) {
    tempSweep.stop()
    if (root.tempSampleReady && Math.abs(value - root.animatedHottestTemp) >= root.tempAnimateThreshold) {
      tempSweep.to = value
      tempSweep.start()
    } else root.animatedHottestTemp = value
  }
  // Hottest-sensor readings in Celsius for the trend. Grows only when a
  // sensor reading lands, at most once per sampling interval.
  property var history: []
  property real historyTime: 0
  property real historyRecordedAt: 0
  property bool historyBreak: false
  // Widest sampling interval seen since the history was cleared (power saver slows it).
  property real historyWidestMs: 0
  readonly property real samplingInterval: Sampling.interval(root.refreshInterval, root.samplingMultiplier)
  readonly property var historyRange: History.autoRange(root.history, root.historyTime, 10, 0.15)
  readonly property var historySummary: History.summary(root.history, root.historyTime)
  // No range while the newest reading is a gap: nothing current to describe.
  readonly property bool historyLatestIsGap: root.history.length > 0 && root.history[root.history.length - 1].gap === true
  readonly property string historyRangeText: root.historySummary.count > 0 && !root.historyLatestIsGap
    ? root.formatTemp(root.historySummary.min) + "–" + root.formatTemp(root.historySummary.max) + " " + root.unitSymbol : ""

  function recordHistory(timestamp) {
    if (!root.samplingActive || !root.showHistory) return
    var now = timestamp === undefined ? Date.now() : timestamp
    root.historyWidestMs = Math.max(root.historyWidestMs, root.samplingInterval)
    if (!root.tempSampleReady) {
      root.history = History.append(root.history, now, null, true)
      root.historyTime = now
      return
    }
    // Several sources (CPU file, GPU monitor) report in; keep one point per interval.
    if (root.historyRecordedAt > 0 && now >= root.historyRecordedAt
        && now - root.historyRecordedAt < root.samplingInterval * 0.8) return
    root.history = root.historyBreak ? History.appendAfterBreak(root.history, now, root.hottestTemp)
      : History.append(root.history, now, root.hottestTemp, false)
    root.historyBreak = false
    root.historyTime = now
    root.historyRecordedAt = now
  }
  onShowHistoryChanged: {
    root.history = []
    root.historyTime = root.historyRecordedAt = 0
    root.historyBreak = false
    root.historyWidestMs = 0
  }
  property int fanRpm: -1
  property bool fanChecked: false

  property string cpuTempPath: ""
  property bool cpuAvailable: false
  property bool cpuChecked: false
  property bool gpuAvailable: false

  readonly property string tempStatus: Theme.resolveTempStatus(root.hottestTemp).toUpperCase()
  readonly property color tempColor: root.hottestSensor ? Theme.resolveTempGaugeColor(root.config, root.widgetId, root.hottestTemp, root.accentColor) : Theme.resolveMutedColor(root.textColor)

  function getTemp(name) {
    for (var i = 0; i < root.temps.length; i++) {
      if (root.temps[i].name === name) return root.temps[i].temp
    }
    return 0
  }
  function displayTemp(celsius) {
    var converted = Model.convertTemperature(celsius, root.temperatureUnit)
    return converted === null ? 0 : converted
  }

  function formatTemp(celsius) {
    return Math.round(root.displayTemp(celsius))
  }

  function refresh() {
    if (!root.samplingActive) return
    if (root.sensorList.indexOf("cpu") !== -1) {
      if (root.cpuTempPath) cpuTempFile.reload()
      else if (!root.cpuChecked && !cpuFindProc.running) cpuFindProc.running = true
    }
    if (root.showFan && (!root.fanChecked || root.fanRpm >= 0) && !fanProc.running) fanProc.running = true
  }

  function recomputeAggregates() {
    var sensors = Array.isArray(root.sensorList) ? root.sensorList : []
    var max = -Infinity
    var maxName = ""
    for (var i = 0; i < root.temps.length; i++) {
      var reading = root.temps[i]
      var enabled = (reading.name === "CPU" && sensors.indexOf("cpu") !== -1 && root.cpuAvailable)
        || (reading.name === "GPU" && sensors.indexOf("gpu") !== -1 && root.gpuAvailable)
      var temp = Number(reading.temp)
      if (enabled && isFinite(temp) && temp > max) {
        max = temp
        maxName = reading.name
      }
    }
    if (max === -Infinity) {
      root.tempSampleReady = false
      tempSweep.stop()
      root.animatedHottestTemp = 0
      root.hottestTemp = 0
      root.hottestSensor = ""
      return
    }
    root.setAnimatedTemp(max)
    root.tempSampleReady = true
    root.hottestTemp = max
    root.hottestSensor = maxName
  }

  onSensorListChanged: {
    root.historyBreak = true
    root.recomputeAggregates()
    root.refresh()
  }
  onGpuAvailableChanged: root.recomputeAggregates()
  onCpuAvailableChanged: root.recomputeAggregates()

  function updateCpuTemp(raw, timestamp) {
    if (!root.samplingActive) return
    var value = String(raw === null || raw === undefined ? "" : raw).trim()
    var n = Number(value)
    if (!value || !isFinite(n) || n < -273150) {
      root.cpuAvailable = false
      root.cpuTempPath = ""
      root.recomputeAggregates()
      root.recordHistory(timestamp)
      root.feedAlert()
      return
    }
    root.cpuAvailable = true
    setNamedTemp("CPU", n / 1000)
    root.recordHistory(timestamp)
    root.feedAlert()
  }

  function updateGpuTemp() {
    var index = Gpu.selectedIndex(root.gpuDevices, root.selectedGpuId)
    var device = index >= 0 ? root.gpuDevices[index] : null
    root.gpuAvailable = !!(device && device.temp !== null)
    if (root.gpuAvailable) root.setGpuTemp(device.temp)
    else root.recomputeAggregates()
    root.recordHistory()
    root.feedAlert()
  }
  onGpuDevicesChanged: root.updateGpuTemp()
  onSelectedGpuIdChanged: { root.historyBreak = true; root.updateGpuTemp() }

  function setGpuTemp(tempC) { setNamedTemp("GPU", tempC) }

  function setNamedTemp(name, tempC) {
    var next = [], found = false
    for (var i = 0; i < root.temps.length; i++) {
      if (root.temps[i].name === name) { next.push({ name: name, temp: tempC }); found = true }
      else next.push(root.temps[i])
    }
    if (!found) next.push({ name: name, temp: tempC })
    if (root.samplingActive) {
      var fresh = Object.assign({}, root.alertFresh)
      fresh[name] = true
      root.alertFresh = fresh
    }
    root.temps = next
    root.recomputeAggregates()
  }

  function updateFan(raw) {
    if (!root.samplingActive) return
    root.fanChecked = true
    var value = String(raw === null || raw === undefined ? "" : raw).trim()
    var n = Number(value)
    root.fanRpm = (value !== "" && isFinite(n) && n >= 0) ? Math.round(n) : -1
  }

  Process {
    id: cpuFindProc
    objectName: "temperatureDiscovery"
    command: ["timeout", "--kill-after=0.5s", "2s", "sh", "-c", "for z in /sys/class/thermal/thermal_zone*; do type=$(cat \"$z/type\" 2>/dev/null); if printf '%s\\n' \"$type\" | grep -Eqi '^(x86_pkg_temp|cpu[-_ ]?thermal|tcpu([_-].*)?|tctl|soc[_-]thermal|coretemp)$'; then if [ -r \"$z/temp\" ]; then echo \"$z/temp\"; exit 0; fi; fi; done; for n in /sys/class/hwmon/hwmon*/name; do name=$(cat \"$n\" 2>/dev/null); case \"$name\" in coretemp|k10temp|zenpower|cpu_thermal) if [ -r \"${n%/name}/temp1_input\" ]; then echo \"${n%/name}/temp1_input\"; exit 0; fi;; esac; done; for z in /sys/class/thermal/thermal_zone*; do type=$(cat \"$z/type\" 2>/dev/null); if printf '%s\\n' \"$type\" | grep -Eqi 'acpi|cpu|core'; then if [ -r \"$z/temp\" ]; then echo \"$z/temp\"; exit 0; fi; fi; done; echo ''"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: {
      if (!root.samplingActive) return
      root.cpuChecked = true
      root.cpuTempPath = String(text).trim()
      if (root.cpuTempPath) cpuTempFile.reload()
      else {
        root.cpuAvailable = false
        root.recomputeAggregates()
      }
    } }
  }

  FileView {
    id: cpuTempFile
    path: root.samplingActive ? root.cpuTempPath : ""
    watchChanges: false; printErrors: false
    onLoaded: root.updateCpuTemp(text())
    onLoadFailed: {
      if (!root.samplingActive) return
      root.cpuAvailable = false
      root.cpuTempPath = ""
      root.recomputeAggregates()
      root.feedAlert()
    }
  }

  Process {
    id: fanProc
    objectName: "fanSamplingProcess"
    command: ["timeout", "--kill-after=0.5s", "2s", "sh", "-c", "max=-1; for f in /sys/class/hwmon/*/fan*_input; do if [ -r \"$f\" ]; then val=$(cat \"$f\" 2>/dev/null); case \"$val\" in ''|*[!0-9]*) continue;; esac; if [ \"$val\" -gt \"$max\" ]; then max=$val; fi; fi; done; echo \"$max\""]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateFan(text) }
  }

  Timer {
    objectName: "temperatureSamplingTimer"
    interval: Sampling.interval(root.refreshInterval, root.samplingMultiplier)
    running: root.samplingActive; repeat: true
    onTriggered: root.refresh()
  }

  // Sleeping GPUs and sensors loaded after shell startup should recover, but
  // missing hardware should not cause a failed process every normal refresh.
  Timer {
    objectName: "temperatureRetryTimer"
    interval: Sampling.interval(30000, root.samplingMultiplier)
    running: root.samplingActive && ((root.sensorList.indexOf("cpu") !== -1 && !root.cpuAvailable)
      || (root.showFan && root.fanChecked && root.fanRpm < 0))
    repeat: true
    onTriggered: {
      if (root.sensorList.indexOf("cpu") !== -1 && !root.cpuAvailable && !cpuFindProc.running) cpuFindProc.running = true
      if (root.showFan && root.fanRpm < 0 && !fanProc.running) fanProc.running = true
    }
  }

  Component.onCompleted: root.refresh()
  onSamplingActiveChanged: {
    // A pause adds no points; the first reading after it starts a new line.
    root.historyBreak = true
    root.alertFresh = ({})
    if (root.samplingActive) {
      root.cpuChecked = false
      root.fanChecked = false
      root.refresh()
    } else {
      cpuFindProc.running = false
      fanProc.running = false
    }
  }

  // Layout (see SizeTier.tempPack): the reading block, then the trend under it,
  // centred together in the card.
  Item {
    id: content
    objectName: "widgetSizingContent"
    x: root.padX + (root.innerWidth - width) / 2
    y: root.padY + (root.innerHeight - height) / 2
    width: Math.min(root.innerWidth, Math.max(root.blockWidth, root.historyVisible ? root.innerWidth : 0))
    height: Math.min(root.innerHeight, root.contentHeight)

    Item {
      id: block
      x: (content.width - width) / 2
      width: root.blockWidth
      height: root.blockHeight

      // Reading column (split/column) or the whole line (line).
      readonly property real heroColumnWidth: root.tier === "split" ? width * Tier.tempBase.hero / Tier.tempSplitWidth
        : root.tier === "column" ? width : 110 * root.u
      readonly property real listStart: root.tier === "split"
        ? heroColumnWidth + (2 * Tier.tempBase.gap + 1) / Tier.tempSplitWidth * width
        : heroColumnWidth + 12 * root.u
      readonly property real listWidth: root.tier === "column" ? Math.min(width, 100 * root.u)
        : Math.max(0, width - listStart)
      readonly property real listX: root.tier === "column" ? (width - listWidth) / 2 : listStart
      readonly property real listHeight: root.tier === "line" ? 18 * root.u
        : root.sensorRows * 18 * root.u + Math.max(0, root.sensorRows - 1) * 8 * root.u
      readonly property real heroBlockHeight: root.tier === "line" ? height : 63 * root.u
      readonly property real heroY: root.tier === "column" ? 0 : (height - heroBlockHeight) / 2

      // --- Hero reading + status ---
      Item {
        id: heroColumn
        y: block.heroY
        width: block.heroColumnWidth
        height: block.heroBlockHeight

        TextMetrics {
          id: heroMetrics
          font.family: Style.font.family
          font.pixelSize: root.heroFontSize
          font.weight: T.weight.semibold
          text: heroValue.text
        }
        readonly property real unitWidth: unitLabel.visible ? unitLabel.implicitWidth + T.spacing.xxs * root.u : 0
        // Reading and unit together (centred), status under them; on a line
        // the status sits after them.
        readonly property real readingWidth: Math.min(root.shortLayout ? width * 0.62 : width,
          Math.ceil(heroMetrics.advanceWidth) + 2 + unitWidth)
        Text {
          id: heroValue
          x: root.shortLayout ? 0 : (heroColumn.width - heroColumn.readingWidth) / 2
          y: root.shortLayout ? (heroColumn.height - height) / 2 : 0
          width: heroColumn.readingWidth - heroColumn.unitWidth
          height: root.heroFontSize * 1.2
          textFormat: Text.PlainText
          text: root.hottestSensor ? root.formatTemp(root.animatedHottestTemp) : "—"
          Accessible.role: Accessible.StaticText
          Accessible.name: root.hottestSensor ? "Hottest temperature " + root.formatTemp(root.hottestTemp) + root.unitSymbol : "Temperature unavailable"
          color: root.textColor
          font.family: Style.font.family
          font.pixelSize: root.heroFontSize
          fontSizeMode: Text.HorizontalFit
          minimumPixelSize: Math.max(Tier.minFont, Math.round(root.heroFontSize * 0.6))
          horizontalAlignment: Text.AlignRight
          verticalAlignment: Text.AlignVCenter
          font.weight: T.weight.semibold
        }
        Text {
          id: unitLabel
          visible: root.hottestSensor !== ""
          x: heroValue.x + heroValue.width + T.spacing.xxs * root.u
          y: heroValue.y + (root.compactLayout ? 4 : 5) * root.u * (root.shortLayout ? 0.8 : 1)
          textFormat: Text.PlainText
          text: root.unitSymbol
          color: Theme.resolveMutedColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: root.unitFontSize
          font.weight: T.weight.medium
        }
        Text {
          id: statusWord
          x: root.shortLayout ? heroColumn.readingWidth + 6 * root.u : 0
          y: root.shortLayout ? (heroColumn.height - height) / 2 : heroValue.height + 4 * root.u
          width: root.shortLayout ? Math.max(0, heroColumn.width - x) : heroColumn.width
          horizontalAlignment: root.shortLayout ? Text.AlignLeft : Text.AlignHCenter
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: root.hottestSensor ? root.tempStatus : "NO DATA"
          color: root.tempColor
          font.family: Style.font.family
          font.pixelSize: root.statusFontSize
          font.weight: T.weight.semibold
          font.letterSpacing: (root.compactLayout ? T.tracking.tight : T.tracking.wide) * Math.max(1, root.u)
          Behavior on color { ColorAnimation { duration: 300 } }
        }
      }

      // --- Vertical divider (split) ---
      Rectangle {
        visible: root.tier === "split" && root.pack.sensorsShown
        x: block.heroColumnWidth + Tier.tempBase.gap / Tier.tempSplitWidth * block.width
        y: (block.height - height) / 2
        width: 1
        height: Math.min(block.height, 70 * root.u)
        color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.14)
      }

      // --- Sensor rows with colour dots: a column, or a row on a line ---
      Grid {
        id: sensorColumn
        visible: root.pack.sensorsShown && root.sensorRows > 0
        x: block.listX
        y: root.tier === "column" ? block.heroBlockHeight + 10 * root.u : (block.height - height) / 2
        width: block.listWidth
        columns: root.tier === "line" ? root.sensorRows : 1
        rowSpacing: 8 * root.u
        columnSpacing: 0

        Repeater {
          model: [
            { show: root.cpuRowShown, text: "CPU  " + root.formatTemp(root.getTemp("CPU")) + root.unitSymbol,
              dot: Theme.resolveTempColor(root.getTemp("CPU")) },
            { show: root.gpuRowShown, text: "GPU  " + root.formatTemp(root.getTemp("GPU")) + root.unitSymbol,
              dot: Theme.resolveTempColor(root.getTemp("GPU")) },
            { show: root.fanRowShown, text: root.fanRpm >= 1000 ? "FAN  " + (root.fanRpm / 1000).toFixed(1) + "k" : "FAN  " + root.fanRpm,
              dot: Theme.resolveMutedColor(root.textColor) }
          ].filter(function(m) { return m.show })
          Item {
            required property var modelData
            width: root.tier === "line" ? sensorColumn.width / Math.max(1, root.sensorRows) : sensorColumn.width
            height: 18 * root.u
            Rectangle {
              width: 6 * root.u; height: width; radius: width / 2
              anchors.verticalCenter: parent.verticalCenter
              color: parent.modelData.dot
              Behavior on color { ColorAnimation { duration: 300 } }
            }
            Text {
              x: 6 * root.u + (root.compactLayout ? T.spacing.xs : T.spacing.sm) * root.u
              width: Math.max(0, parent.width - x - (root.tier === "line" ? 6 * root.u : 0))
              anchors.verticalCenter: parent.verticalCenter
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: parent.modelData.text
              color: root.textColor
              font.family: Style.font.family
              font.pixelSize: root.detailFontSize
              font.weight: T.weight.semibold
            }
          }
        }
      }
    }

    // --- One-minute trend of the hottest sensor: takes the spare height ---
    Item {
      objectName: "temperatureHistory"
      visible: root.historyVisible
      y: root.blockHeight + 8
      width: content.width
      height: root.trendHeight

      Sparkline {
        objectName: "temperatureHistoryGraph"
        width: parent.width
        height: Math.max(T.sparkline.height, parent.height - root.captionHeight - T.spacing.xxs)
        renderScale: root.contentScale
        points: root.history
        now: root.historyTime
        minValue: root.historyRange.min
        maxValue: root.historyRange.max
        maxGapMs: Math.max(root.historyWidestMs, root.samplingInterval) * 2.5
        lineColor: root.tempColor
        textColor: root.textColor
        label: "Hottest sensor"
        valueText: root.hottestSensor ? root.formatTemp(root.hottestTemp) + " " + root.unitSymbol : ""
      }

      Item {
        y: parent.height - height
        width: parent.width
        height: root.captionHeight

        Text {
          objectName: "temperatureHistorySpan"
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "last " + Math.round(History.windowMs / 1000) + " s"
          color: Theme.resolveMutedColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: root.captionFontSize
          font.weight: T.weight.semibold
        }
        Text {
          objectName: "temperatureHistoryRange"
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.historyRangeText
          color: Theme.resolveMutedColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: root.captionFontSize
          font.weight: T.weight.semibold
        }
      }
    }
  }
}
