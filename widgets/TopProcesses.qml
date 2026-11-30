import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/ProcessModel.js" as Model
import "../lib/WidgetConfig.js" as Config
import "../lib/WidgetSizing.js" as Sizing
import "../lib/SizeTier.js" as Tier
import "../lib/WidgetTheme.js" as Theme
import "../lib/WidgetTokens.js" as T

// Top processes card: lists the top CPU-consuming processes.
// Config-driven colors, refresh interval, process count, and sort order.
BorderSurface {
  id: root

  // --- Properties set by Widgets.qml ---
  property string widgetId: "topProcesses"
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
  readonly property int samplingInterval: Model.samplingInterval(root.refreshInterval, root.samplingMultiplier)
  property var snapshotCommand: ["python3", decodeURIComponent(String(Qt.resolvedUrl("../scripts/process_snapshot.py")).replace(/^file:\/\//, ""))]

  // --- Config-driven settings ---
  readonly property var widgetCfg: Config.widgetConfig(root.config, root.widgetId) || {}
  readonly property int refreshInterval: Config.widgetRefreshInterval(root.config, root.widgetId)
  readonly property int processCount: Math.max(1, Math.min(15,
    Math.floor(Number(root.widgetCfg.processCount) || 5)))
  readonly property string sortBy: root.widgetCfg.sortBy === "mem" ? "mem" : "cpu"
  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property real requestedHeight: Sizing.requestedHeight(root.widgetCfg.cardHeight)
  // Set by Widgets.qml: how many times larger than this layout the card is drawn.
  property real contentScale: 1
  // Narrow cards drop the secondary column so the process names keep their room.
  readonly property bool showSecondary: root.width >= 220
  readonly property real nameFraction: root.showSecondary ? 0.5 : 0.62
  readonly property real valueFraction: root.showSecondary ? 0.25 : 0.38

  // --- Size response (see lib/SizeTier.js and README "How cards respond to size") ---
  readonly property real padX: Tier.padX(root.width)
  readonly property real padY: Tier.padY(root.height)
  readonly property real innerWidth: Math.max(0, root.width - 2 * root.padX)
  readonly property real innerHeight: Math.max(0, root.height - 2 * root.padY)
  readonly property real headerGap: root.innerHeight < 110 ? T.header.gapCompact : T.header.gap
  readonly property bool showMessage: root.processes.length === 0
  readonly property var list: Tier.listPack({ height: root.innerHeight, title: Math.ceil(heading.implicitHeight),
    note: Math.ceil(samplingNote.implicitHeight), labels: Math.ceil(columnLabels.implicitHeight), gap: root.headerGap,
    rowHeight: T.list.rowHeight, rowGap: T.list.rowGap, count: root.showMessage ? 1 : root.processes.length })
  // A tall manual card shows more processes (your count is the minimum, 15 the most).
  readonly property int displayCount: root.countFor(root.processCount, root.requestedHeight, root.innerHeight)
  function countFor(configured, requested, inner) {
    return requested > 0 ? Math.max(configured, Math.min(15, Tier.wholeRows(inner - 58, T.list.rowHeight, T.list.rowGap)))
      : configured
  }
  readonly property bool compactHeight: !root.list.showNote

  color: root.cardColor
  borderSpec: Tier.scaledBorder(Border.surfaceSpec("widget", "border", root.borderColor, 1), root.contentScale)
  radius: root.cardRadius / Math.max(1, root.contentScale)

  width: widgetCardWidth > 0 ? widgetCardWidth : 300
  // Auto height: the original full layout for the configured number of rows.
  readonly property real naturalCardHeight: heading.implicitHeight + samplingNote.implicitHeight
    + columnLabels.implicitHeight + 2 * T.header.gap + root.autoListHeight
    + (root.autoListHeight > 0 ? T.header.gap : 0) + 2 * T.padding.card
  readonly property int autoRows: root.showMessage ? 1 : Math.min(root.processes.length, root.processCount)
  readonly property real autoListHeight: root.autoRows * T.list.rowHeight + Math.max(0, root.autoRows - 1) * T.list.rowGap
  readonly property real minimumCardHeight: Sizing.minCardHeight
  readonly property real minimumCardWidth: Sizing.minCardWidth
  height: Sizing.cardHeight(root.widgetCfg.cardHeight, root.naturalCardHeight, root.minimumCardHeight)


  property var processes: []
  property bool hasLoaded: false
  property string errorMessage: ""
  property string pendingStdout: ""
  property string pendingStderr: ""
  property int pendingExitCode: -1
  property bool stdoutReady: false
  property bool stderrReady: false
  property bool exitReady: false
  property bool refreshQueued: false
  property bool componentReady: false
  property bool collectionActive: false
  property int sampleGeneration: 0
  property int requestGeneration: -1
  property var previousSnapshot: null
  property var sampledProcesses: []
  property bool sampleReady: false

  function resetBaseline() {
    root.sampleGeneration++
    root.previousSnapshot = null
    root.sampledProcesses = []
    root.processes = []
    root.sampleReady = false
    root.hasLoaded = false
    root.errorMessage = ""
    root.refreshQueued = false
    if (proc.running) proc.signal(15)
    if (root.componentReady && root.samplingActive) Qt.callLater(root.refresh)
  }

  function updateRanking() {
    // Read fresh (not the displayCount binding): change handlers can run before it updates.
    root.processes = Model.topProcesses(root.sampledProcesses, root.sortBy,
      root.countFor(root.processCount, root.requestedHeight, root.innerHeight))
  }

  function refresh() {
    if (!root.componentReady || !root.samplingActive) return
    // Wait for exit AND both streams, including after pause/resume cancellation.
    if (root.collectionActive) {
      root.refreshQueued = true
      return
    }
    root.pendingStdout = ""
    root.pendingStderr = ""
    root.pendingExitCode = -1
    root.stdoutReady = false
    root.stderrReady = false
    root.exitReady = false
    root.requestGeneration = root.sampleGeneration
    root.collectionActive = true
    proc.running = true
    collectorDeadline.restart()
  }

  function finishRefresh() {
    if (!root.stdoutReady || !root.stderrReady || !root.exitReady) return
    if (!root.collectionActive) return
    root.collectionActive = false
    collectorDeadline.stop()
    if (root.samplingActive && root.requestGeneration === root.sampleGeneration) {
      root.hasLoaded = true
      try {
        if (root.pendingExitCode !== 0)
          throw new Error(root.pendingStderr.trim().slice(0, 256) || "Unable to read process data")
        root.updateProcesses(root.pendingStdout)
        root.errorMessage = ""
      } catch (error) {
        root.previousSnapshot = null
        root.sampleReady = false
        root.sampledProcesses = []
        root.processes = []
        root.errorMessage = String(error.message || "Invalid process data")
      }
    }
    root.pendingStdout = ""
    root.pendingStderr = ""
    if (root.refreshQueued) {
      root.refreshQueued = false
      Qt.callLater(root.refresh)
    }
  }

  function updateProcesses(raw) {
    var snapshot = Model.parseSnapshot(raw)
    var result = Model.sample(snapshot, root.previousSnapshot)
    root.previousSnapshot = snapshot
    root.sampledProcesses = result.processes
    root.sampleReady = result.ready
    root.updateRanking()
  }

  Process {
    id: proc
    objectName: "processSamplingProcess"
    // The helper bounds records and output; timeout bounds its entire lifetime.
    command: ["timeout", "--signal=TERM", "--kill-after=0.2s", "3s"].concat(root.snapshotCommand)
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.pendingStdout = String(text || "")
        root.stdoutReady = true
        root.finishRefresh()
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.pendingStderr = String(text || "")
        root.stderrReady = true
        root.finishRefresh()
      }
    }
    onExited: function(exitCode, exitStatus) {
      root.pendingExitCode = exitStatus === 0 ? exitCode : -1
      root.exitReady = true
      root.finishRefresh()
    }
  }

  Timer {
    id: sampleTimer
    objectName: "processSamplingTimer"
    interval: root.samplingInterval
    running: root.componentReady && root.samplingActive
    repeat: true
    onTriggered: root.refresh()
  }

  // Also recover if timeout itself cannot launch and no stream-finished event
  // arrives. A running timeout already owns the helper's termination deadline.
  Timer {
    id: collectorDeadline
    interval: 3500
    onTriggered: {
      // Do not let a late stream/exit from a cancelled collector become part
      // of a new request. GNU timeout forwards TERM and enforces kill-after.
      if (proc.running) {
        proc.signal(15)
        collectorDeadline.restart()
        return
      }
      root.pendingExitCode = -1
      root.pendingStderr = "Process collection timed out"
      root.stdoutReady = true
      root.stderrReady = true
      root.exitReady = true
      root.finishRefresh()
    }
  }

  Component.onCompleted: {
    root.componentReady = true
    root.refresh()
  }
  onSamplingActiveChanged: root.resetBaseline()
  onSamplingIntervalChanged: {
    if (root.componentReady && root.samplingActive) {
      sampleTimer.restart()
      Qt.callLater(root.refresh)
    }
  }
  onProcessCountChanged: root.updateRanking()
  // Deferred: the new count changes the list, which must not feed back into the size in the same pass.
  onDisplayCountChanged: Qt.callLater(root.updateRanking)
  onSortByChanged: root.updateRanking()

  Item {
    id: content
    objectName: "widgetSizingContent"
    x: root.padX
    y: root.padY + (root.innerHeight - height) / 2
    width: root.innerWidth
    height: root.list.blockHeight

    Column {
      id: header
      width: parent.width
      spacing: root.headerGap

      Text {
        id: heading
        visible: root.list.showTitle
        width: parent.width
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: "TOP PROCESSES"
        color: root.textColor
        font.family: Style.font.family
        font.pixelSize: T.type.title
        font.weight: T.weight.bold
        font.letterSpacing: T.tracking.wide
      }

      Text {
        id: samplingNote
        visible: root.list.showNote
        width: parent.width
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: !root.samplingActive ? "Sampling paused"
          : "CPU: 100% = one core" + (root.sampleReady ? "" : " · Measuring…")
        color: Theme.resolveMutedColor(root.textColor)
        font.family: Style.font.family
        font.pixelSize: T.type.caption
        font.weight: T.weight.semibold
      }

      Row {
        id: columnLabels
        visible: root.list.showLabels
        width: parent.width
        spacing: 0

        Text {
          textFormat: Text.PlainText
          text: "PROCESS"
          color: Theme.resolveDimColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: T.type.label
          font.weight: T.weight.bold
          font.letterSpacing: T.tracking.tight
          elide: Text.ElideRight
          width: parent.width * root.nameFraction
        }
        Text {
          textFormat: Text.PlainText
          text: root.sortBy === "mem" ? "MEM" : "CPU"
          color: Theme.resolveDimColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: T.type.label
          font.weight: T.weight.bold
          font.letterSpacing: T.tracking.tight
          width: parent.width * root.valueFraction
          horizontalAlignment: Text.AlignRight
        }
        Text {
          textFormat: Text.PlainText
          visible: root.showSecondary
          text: root.sortBy === "mem" ? "CPU" : "MEM"
          color: Theme.resolveDimColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: T.type.label
          font.weight: T.weight.bold
          font.letterSpacing: T.tracking.tight
          width: parent.width * 0.25
          horizontalAlignment: Text.AlignRight
        }
      }
    }

    // Messages take the first row's place.
    Text {
      objectName: "listCardMessage"
      visible: root.showMessage && root.list.shownRows > 0
      y: root.list.listY
      width: parent.width
      height: root.list.viewportHeight
      verticalAlignment: Text.AlignVCenter
      elide: Text.ElideRight
      wrapMode: Text.Wrap
      maximumLineCount: Math.max(1, Math.floor(height / 15))
      textFormat: Text.PlainText
      text: root.errorMessage !== "" ? root.errorMessage
        : !root.samplingActive ? "Sampling paused"
        : !root.hasLoaded ? "Loading process data..." : "No processes found"
      color: root.errorMessage !== "" ? Theme.resolveStatusColor(Commons.Color.urgent) : Theme.resolveMutedColor(root.textColor)
      font.family: Style.font.family
      font.pixelSize: T.type.body
      font.weight: T.weight.semibold
    }

    // Whole rows only: the viewport is a whole number of rows and scrolling
    // settles on a row, so no row is ever half shown.
    Flickable {
      id: listViewport
      objectName: "listCardViewport"
      visible: !root.showMessage
      y: root.list.listY
      width: parent.width
      height: root.list.viewportHeight
      clip: true
      contentWidth: width
      contentHeight: listContent.height
      flickableDirection: Flickable.VerticalFlick
      boundsBehavior: Flickable.StopAtBounds
      activeFocusOnTab: true
      Accessible.role: Accessible.List
      Accessible.name: "Top processes"
      Accessible.description: "Scroll with the mouse wheel, arrow keys, Page Up or Page Down."

      readonly property real step: root.list.pitch
      function scrollTo(position) {
        cancelFlick()
        var max = Math.max(0, contentHeight - height)
        contentY = Math.max(0, Math.min(max, Math.round(position / step) * step))
      }
      onContentHeightChanged: scrollTo(contentY)
      onHeightChanged: scrollTo(contentY)
      onMovementEnded: scrollTo(contentY)
      Keys.onPressed: function(event) {
        switch (event.key) {
        case Qt.Key_Up: scrollTo(contentY - step); break
        case Qt.Key_Down: scrollTo(contentY + step); break
        case Qt.Key_PageUp: scrollTo(contentY - Math.max(1, root.list.shownRows) * step); break
        case Qt.Key_PageDown: scrollTo(contentY + Math.max(1, root.list.shownRows) * step); break
        case Qt.Key_Home: scrollTo(0); break
        case Qt.Key_End: scrollTo(contentHeight); break
        default: event.accepted = false; return
        }
        event.accepted = true
      }
      WheelHandler {
        // One notch moves one row, so the list always rests on a whole row.
        onWheel: function(event) {
          var notches = event.angleDelta.y / 120
          if (notches === 0) notches = event.pixelDelta.y / listViewport.step
          listViewport.scrollTo(listViewport.contentY - Math.round(notches || 0) * listViewport.step)
        }
      }
      TapHandler { onTapped: listViewport.forceActiveFocus() }
      Controls.ScrollBar.vertical: Controls.ScrollBar {
        parent: content
        x: listViewport.width + Math.min(6, root.padX - 7)
        y: listViewport.y
        height: listViewport.height
        width: 6
        // Only when there is a whole row to scroll to (rounding must not show it).
        policy: listViewport.contentHeight > listViewport.height + 0.5 ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff
        contentItem: Rectangle {
          implicitWidth: 6
          radius: T.radius.bar
          color: root.textColor
          opacity: listViewport.activeFocus ? 0.7 : 0.4
        }
      }

      Column {
        id: listContent
        width: listViewport.width
        spacing: root.list.pitch - T.list.rowHeight

        Repeater {
          model: root.processes

          Row {
            id: procRow
            required property var modelData
            required property int index

            width: content.width
            spacing: 0
            height: T.list.rowHeight

            Text {
              textFormat: Text.PlainText
              text: procRow.modelData.name
              color: root.textColor
              font.family: Style.font.family
              font.pixelSize: T.type.body
              font.weight: T.weight.semibold
              elide: Text.ElideRight
              width: parent.width * root.nameFraction
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              width: parent.width * root.valueFraction
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Model.formatPercent(root.sortBy === "mem"
                ? procRow.modelData.mem : procRow.modelData.cpu)
              color: Theme.resolveSecondaryColor(root.textColor)
              font.family: Style.font.family
              font.pixelSize: T.type.body
              font.weight: T.weight.semibold
              horizontalAlignment: Text.AlignRight
              elide: Text.ElideLeft
            }

            Text {
              visible: root.showSecondary
              textFormat: Text.PlainText
              text: Model.formatPercent(root.sortBy === "mem"
                ? procRow.modelData.cpu : procRow.modelData.mem)
              color: Theme.resolveMutedColor(root.textColor)
              font.family: Style.font.family
              font.pixelSize: T.type.body
              font.weight: T.weight.semibold
              width: parent.width * 0.25
              horizontalAlignment: Text.AlignRight
              elide: Text.ElideLeft
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }
      }
    }

    Rectangle {
      objectName: "listCardFocus"
      anchors.fill: listViewport
      visible: listViewport.activeFocus && listViewport.visible
      color: "transparent"
      border.width: 1
      border.color: root.accentColor
      radius: T.radius.bar
    }
  }
}
