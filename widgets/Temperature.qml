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
import "../lib/WidgetTokens.js" as T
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
  // Under this width the hero reading and the sensor list cannot share a row:
  // the list drops beneath the reading instead of being cut off.
  readonly property bool narrowLayout: root.width < 190
  readonly property real minimumCardHeight: root.narrowLayout
    ? 2 * T.padding.compact + heroColumn.implicitHeight + sensorColumn.implicitHeight + T.spacing.sm : 80
  // The one-minute trend sits under the readings. Auto height grows to fit it;
  // a manual height shows it only when the whole block fits, so shorter cards
  // keep today's layout instead of squeezing the graph.
  readonly property real historyBlockHeight: T.spacing.sm + T.sparkline.height + T.spacing.xxs + Math.ceil(captionFont.height)
  readonly property bool historyVisible: root.showHistory
    && (root.requestedHeight === 0 || root.requestedHeight >= root.naturalCardHeight)
  readonly property bool shortLayout: !root.narrowLayout && root.requestedHeight > 0 && root.requestedHeight < 100
  readonly property bool compactLayout: root.width <= 240 || root.shortLayout
  readonly property int contentSpacing: root.compactLayout ? T.spacing.sm : T.spacing.lg
  readonly property int contentPadding: root.shortLayout || root.narrowLayout ? T.padding.compact : T.padding.cardSmall
  readonly property int heroFontSize: root.shortLayout ? T.type.heroShort : root.compactLayout ? T.type.heroCompact : T.type.hero
  readonly property int detailFontSize: root.compactLayout ? T.type.body : T.type.title

  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property real widgetGaugeDiameter: Number(root.widgetCfg.gaugeDiameter) || root.gaugeDiameter

  color: root.cardColor
  borderSpec: Border.surfaceSpec("widget", "border", root.borderColor, 1)
  radius: root.cardRadius
  padding: root.contentPadding

  width: widgetCardWidth > 0 ? widgetCardWidth : 240
  readonly property real naturalCardHeight: (root.narrowLayout ? root.minimumCardHeight : 110) + (root.showHistory ? root.historyBlockHeight : 0)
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
      return
    }
    root.cpuAvailable = true
    setNamedTemp("CPU", n / 1000)
    root.recordHistory(timestamp)
  }

  function updateGpuTemp() {
    var index = Gpu.selectedIndex(root.gpuDevices, root.selectedGpuId)
    var device = index >= 0 ? root.gpuDevices[index] : null
    root.gpuAvailable = !!(device && device.temp !== null)
    if (root.gpuAvailable) root.setGpuTemp(device.temp)
    else root.recomputeAggregates()
    root.recordHistory()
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
    command: ["sh", "-c", "for z in /sys/class/thermal/thermal_zone*; do type=$(cat \"$z/type\" 2>/dev/null); if printf '%s\\n' \"$type\" | grep -Eqi '^(x86_pkg_temp|cpu[-_ ]?thermal|tcpu([_-].*)?|tctl|soc[_-]thermal|coretemp)$'; then if [ -r \"$z/temp\" ]; then echo \"$z/temp\"; exit 0; fi; fi; done; for n in /sys/class/hwmon/hwmon*/name; do name=$(cat \"$n\" 2>/dev/null); case \"$name\" in coretemp|k10temp|zenpower|cpu_thermal) if [ -r \"${n%/name}/temp1_input\" ]; then echo \"${n%/name}/temp1_input\"; exit 0; fi;; esac; done; for z in /sys/class/thermal/thermal_zone*; do type=$(cat \"$z/type\" 2>/dev/null); if printf '%s\\n' \"$type\" | grep -Eqi 'acpi|cpu|core'; then if [ -r \"$z/temp\" ]; then echo \"$z/temp\"; exit 0; fi; fi; done; echo ''"]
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
    }
  }

  Process {
    id: fanProc
    objectName: "fanSamplingProcess"
    command: ["sh", "-c", "max=-1; for f in /sys/class/hwmon/*/fan*_input; do if [ -r \"$f\" ]; then val=$(cat \"$f\" 2>/dev/null); case \"$val\" in ''|*[!0-9]*) continue;; esac; if [ \"$val\" -gt \"$max\" ]; then max=$val; fi; fi; done; echo \"$max\""]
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
    if (root.samplingActive) {
      root.cpuChecked = false
      root.fanChecked = false
      root.refresh()
    } else {
      cpuFindProc.running = false
      fanProc.running = false
    }
  }

  // Layout: large temp + status on left | divider | sensor rows on right
  Column {
    id: content
    objectName: "widgetSizingContent"
    anchors.centerIn: parent
    width: root.width - 2 * root.contentPadding
    spacing: T.spacing.sm

    Grid {
      id: sensorRow
      width: parent.width
      columns: root.narrowLayout ? 1 : 3
      horizontalItemAlignment: Grid.AlignHCenter
      verticalItemAlignment: Grid.AlignVCenter
      spacing: root.narrowLayout ? T.spacing.sm : root.contentSpacing

      // --- Left: hero temp + status ---
      Column {
        id: heroColumn
        width: root.narrowLayout ? Math.min(sensorRow.width, 120) : (sensorRow.width - 1 - 2 * sensorRow.spacing) * 0.44
        spacing: T.spacing.xs

        // The reading and its unit sit together under the status word, however
        // wide the card is, instead of hugging the divider.
        TextMetrics {
          id: heroMetrics
          font.family: Style.font.family
          font.pixelSize: root.heroFontSize
          font.weight: T.weight.semibold
          text: heroValue.text
        }
        Row {
          width: Math.min(parent.width, Math.ceil(heroMetrics.advanceWidth) + 2
            + (unitLabel.visible ? unitLabel.implicitWidth + T.spacing.xxs : 0))
          spacing: T.spacing.xxs
          anchors.horizontalCenter: parent.horizontalCenter

          Text {
            id: heroValue
            width: parent.width - (unitLabel.visible ? unitLabel.implicitWidth + parent.spacing : 0)
            height: root.heroFontSize * 1.3
            textFormat: Text.PlainText
            text: root.hottestSensor ? root.formatTemp(root.animatedHottestTemp) : "—"
            Accessible.role: Accessible.StaticText
            Accessible.name: root.hottestSensor ? "Hottest temperature " + root.formatTemp(root.hottestTemp) + root.unitSymbol : "Temperature unavailable"
            color: root.textColor
            font.family: Style.font.family
            font.pixelSize: root.heroFontSize
            fontSizeMode: Text.Fit
            minimumPixelSize: 20
            horizontalAlignment: Text.AlignRight
            font.weight: T.weight.semibold
          }

          Text {
            id: unitLabel
            visible: root.hottestSensor !== ""
            textFormat: Text.PlainText
            text: root.unitSymbol
            color: Theme.resolveMutedColor(root.textColor)
            font.family: Style.font.family
            font.pixelSize: root.compactLayout ? T.type.unitCompact : T.type.unit
            font.weight: T.weight.medium
            anchors.top: heroValue.top
            anchors.topMargin: root.compactLayout ? T.spacing.xs : 5
          }
        }

        Text {
          textFormat: Text.PlainText
          text: root.hottestSensor ? root.tempStatus : "NO DATA"
          color: root.tempColor
          font.family: Style.font.family
          font.pixelSize: T.type.label
          font.weight: T.weight.medium
          font.letterSpacing: root.compactLayout ? T.tracking.tight : T.tracking.wide
          anchors.horizontalCenter: parent.horizontalCenter
          Behavior on color { ColorAnimation { duration: 300 } }
        }
      }

      // --- Vertical divider ---
      Rectangle {
        visible: !root.narrowLayout
        width: 1
        height: root.shortLayout ? 54 : root.compactLayout ? 62 : 70
        color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.14)
      }

      // --- Right: sensor rows with color dots ---
      Column {
        id: sensorColumn
        width: root.narrowLayout ? Math.min(sensorRow.width, 140) : sensorRow.width - heroColumn.width - 1 - 2 * sensorRow.spacing
        spacing: root.shortLayout ? T.spacing.xs : T.spacing.sm

        // CPU row
        Row {
          width: parent.width
          spacing: root.compactLayout ? T.spacing.xs : T.spacing.sm
          visible: root.sensorList.indexOf("cpu") !== -1 && root.cpuAvailable
          Rectangle {
            width: 6; height: 6; radius: 3
            color: Theme.resolveTempColor(root.getTemp("CPU"))
            anchors.verticalCenter: parent.verticalCenter
            Behavior on color { ColorAnimation { duration: 300 } }
          }
          Text {
            width: parent.width - 6 - parent.spacing
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: "CPU  " + root.formatTemp(root.getTemp("CPU")) + root.unitSymbol
            color: root.textColor
            font.family: Style.font.family
            font.pixelSize: root.detailFontSize
            font.weight: T.weight.medium
          }
        }

        // GPU row
        Row {
          width: parent.width
          spacing: root.compactLayout ? T.spacing.xs : T.spacing.sm
          visible: root.sensorList.indexOf("gpu") !== -1 && root.gpuAvailable
          Rectangle {
            width: 6; height: 6; radius: 3
            color: Theme.resolveTempColor(root.getTemp("GPU"))
            anchors.verticalCenter: parent.verticalCenter
            Behavior on color { ColorAnimation { duration: 300 } }
          }
          Text {
            width: parent.width - 6 - parent.spacing
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: "GPU  " + root.formatTemp(root.getTemp("GPU")) + root.unitSymbol
            color: root.textColor
            font.family: Style.font.family
            font.pixelSize: root.detailFontSize
            font.weight: T.weight.medium
          }
        }

        // Fan row
        Row {
          width: parent.width
          spacing: root.compactLayout ? T.spacing.xs : T.spacing.sm
          visible: root.showFan && root.fanRpm >= 0
          Rectangle {
            width: 6; height: 6; radius: 3
            color: Theme.resolveMutedColor(root.textColor)
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            width: parent.width - 6 - parent.spacing
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.fanRpm >= 1000 ? "FAN  " + (root.fanRpm / 1000).toFixed(1) + "k" : "FAN  " + root.fanRpm
            color: root.textColor
            font.family: Style.font.family
            font.pixelSize: root.detailFontSize
            font.weight: T.weight.medium
          }
        }
      }
    }

    // --- One-minute trend of the hottest sensor ---
    Column {
      objectName: "temperatureHistory"
      visible: root.historyVisible
      width: parent.width
      spacing: T.spacing.xxs

      Sparkline {
        objectName: "temperatureHistoryGraph"
        width: parent.width
        // A manual height taller than the natural one gives its surplus to the
        // graph (up to three times its normal height) instead of empty margins.
        height: T.sparkline.height + (root.requestedHeight > 0
          ? Math.min(2 * T.sparkline.height, Math.max(0, root.requestedHeight - root.naturalCardHeight)) : 0)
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
        width: parent.width
        height: Math.ceil(captionFont.height)

        Text {
          objectName: "temperatureHistorySpan"
          anchors.left: parent.left
          textFormat: Text.PlainText
          text: "last " + Math.round(History.windowMs / 1000) + " s"
          color: Theme.resolveMutedColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: T.type.caption
        }
        Text {
          objectName: "temperatureHistoryRange"
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: root.historyRangeText
          color: Theme.resolveMutedColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: T.type.caption
        }
      }
    }
  }
}
