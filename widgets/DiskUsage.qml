import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/WidgetModel.js" as Model
import "../lib/WidgetConfig.js" as Config
import "../lib/SamplingModel.js" as Sampling
import "../lib/WidgetSizing.js" as Sizing
import "../lib/SizeTier.js" as Tier
import "../lib/WidgetTheme.js" as Theme
import "../lib/WidgetTokens.js" as T
import "../components"
import "../lib/ReadingAlert.js" as Alert

// Disk usage card: per-mount usage bars with size/used/avail.
BorderSurface {
  id: root

  property string widgetId: "diskUsage"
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
  // Sustained-reading highlight (lib/ReadingAlert.js): the fullest filesystem.
  readonly property bool alertEnabled: Alert.enabledFor(root.config, root.widgetId)
  readonly property int alertLevel: diskAlert.level
  function fullestPercent(list) {
    var max = NaN
    for (var i = 0; list && i < list.length; i++) {
      var p = Number(list[i].percent)
      if (isFinite(p) && !(p <= max)) max = p
    }
    return max
  }
  SustainedAlert {
    id: diskAlert
    objectName: "diskAlert"
    kind: "disk"
    active: root.alertEnabled && root.samplingActive
  }

  readonly property var widgetCfg: Config.widgetConfig(root.config, root.widgetId) || {}
  readonly property int refreshInterval: Config.widgetRefreshInterval(root.config, root.widgetId)
  readonly property var mountFilter: Array.isArray(root.widgetCfg.mounts)
    ? root.widgetCfg.mounts : []
  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property var diskCommand: {
    var args = ["timeout", "--kill-after=1s", "5s", "env", "LC_ALL=C", "df", "-h", "--output=target,size,used,avail,pcent,source"]
    if (root.mountFilter.length > 0) args.push("--")
    for (var i = 0; i < root.mountFilter.length; i++) {
      var mount = String(root.mountFilter[i] || "").trim()
      if (mount) args.push(mount)
    }
    return args
  }

  // Set by Widgets.qml: how many times larger than this layout the card is drawn.
  property real contentScale: 1
  color: root.cardColor
  borderSpec: Tier.scaledBorder(Border.surfaceSpec("widget", "border", root.borderColor, 1), root.contentScale)
  radius: root.cardRadius / Math.max(1, root.contentScale)

  width: widgetCardWidth > 0 ? widgetCardWidth : 300

  // --- Size response (see lib/SizeTier.js and README "How cards respond to size") ---
  readonly property real padX: Tier.padX(root.width)
  readonly property real padY: Tier.padY(root.height)
  readonly property real innerWidth: Math.max(0, root.width - 2 * root.padX)
  readonly property real innerHeight: Math.max(0, root.height - 2 * root.padY)
  readonly property real headerGap: root.innerHeight < 110 ? T.header.gapCompact : T.header.gap
  readonly property bool showMessage: root.disks.length === 0 || root.errorMessage !== ""
  readonly property int rowCount: root.showMessage ? 1 : root.disks.length
  // Full rows (name and size, bar, detail) when two fit and the card is wide
  // enough for the sizes, else compact rows
  // (name and percentage over the bar).
  readonly property real fullRowHeight: Math.ceil(diskNameMetrics.height) + T.spacing.xs + T.list.barHeight
    + T.spacing.xs + Math.ceil(diskDetailMetrics.height)
  readonly property real compactRowHeight: Math.ceil(diskNameMetrics.height) + T.spacing.xs + T.list.barHeight
  readonly property bool compactRows: root.innerWidth < 150 || Tier.listPack({ height: root.innerHeight, title: Math.ceil(heading.implicitHeight),
    gap: root.headerGap, rowHeight: root.fullRowHeight, rowGap: T.list.rowGap, count: root.rowCount }).fitRows
    < Math.min(2, root.rowCount)
  readonly property real rowHeight: root.showMessage ? Math.ceil(diskNameMetrics.height)
    : root.compactRows ? root.compactRowHeight : root.fullRowHeight
  readonly property var list: Tier.listPack({ height: root.innerHeight, title: Math.ceil(heading.implicitHeight),
    gap: root.headerGap, rowHeight: root.rowHeight, rowGap: T.list.rowGap, count: root.rowCount })
  readonly property bool compactHeight: root.compactRows

  // Auto height: the original full layout for every filesystem.
  readonly property real naturalCardHeight: heading.implicitHeight + root.autoListHeight
    + (root.autoListHeight > 0 ? T.header.gap : 0) + 2 * T.padding.card
  readonly property real autoListHeight: root.showMessage ? Math.ceil(diskNameMetrics.height)
    : root.disks.length * root.fullRowHeight + Math.max(0, root.disks.length - 1) * T.list.rowGap
  readonly property real minimumCardHeight: Sizing.minCardHeight
  readonly property real minimumCardWidth: Sizing.minCardWidth
  height: Sizing.cardHeight(root.widgetCfg.cardHeight, root.naturalCardHeight, root.minimumCardHeight)

  FontMetrics { id: diskNameMetrics; font.family: Style.font.family; font.pixelSize: T.type.body; font.weight: T.weight.semibold }
  FontMetrics { id: diskDetailMetrics; font.family: Style.font.family; font.pixelSize: T.type.caption }


  property var disks: []
  property bool hasLoaded: false
  property string errorMessage: ""
  property string pendingStdout: ""
  property string pendingStderr: ""
  property int pendingExitCode: -1
  property bool stdoutReady: false
  property bool stderrReady: false
  property bool exitReady: false
  property bool refreshQueued: false
  property bool collectionActive: false
  property int sampleEpoch: 0
  property int pendingSampleEpoch: 0

  function refresh() {
    if (!root.samplingActive) return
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
    root.pendingSampleEpoch = root.sampleEpoch
    root.collectionActive = true
    diskProc.running = true
  }

  function finishRefresh() {
    if (!root.stdoutReady || !root.stderrReady || !root.exitReady) return
    if (!root.collectionActive) return
    root.collectionActive = false
    root.exitReady = false
    if (!root.samplingActive || root.pendingSampleEpoch !== root.sampleEpoch) {
      if (root.samplingActive) Qt.callLater(root.refresh)
      return
    }
    root.hasLoaded = true
    if (root.pendingExitCode === 0) {
      root.updateDisks(root.pendingStdout)
      root.errorMessage = ""
    } else {
      root.errorMessage = root.pendingStderr.trim() || "Unable to read disk usage"
      diskAlert.feed(NaN)
    }
    if (root.refreshQueued) {
      root.refreshQueued = false
      Qt.callLater(root.refresh)
    }
  }

  function updateDisks(raw) {
    disks = Model.parseDiskUsage(raw, root.mountFilter)
    diskAlert.feed(root.fullestPercent(disks))
  }

  Process {
    id: diskProc
    objectName: "diskSamplingProcess"
    command: root.diskCommand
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
    onExited: function(exitCode) {
      root.pendingExitCode = exitCode
      root.exitReady = true
      root.finishRefresh()
    }
  }

  Timer {
    objectName: "diskSamplingTimer"
    interval: Sampling.interval(root.refreshInterval, root.samplingMultiplier)
    running: root.samplingActive
    repeat: true
    onTriggered: root.refresh()
  }

  Component.onCompleted: root.refresh()
  onMountFilterChanged: {
    root.sampleEpoch += 1
    root.disks = []
    root.hasLoaded = false
    root.errorMessage = ""
    Qt.callLater(root.refresh)
  }
  onSamplingActiveChanged: {
    root.sampleEpoch += 1
    if (root.samplingActive) Qt.callLater(root.refresh)
    else {
      root.refreshQueued = false
      if (diskProc.running) diskProc.signal(15)
    }
  }

  Item {
    id: content
    objectName: "widgetSizingContent"
    x: root.padX
    y: root.padY + (root.innerHeight - height) / 2
    width: root.innerWidth
    height: root.list.blockHeight

    Text {
      id: heading
      visible: root.list.showTitle
      width: parent.width
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: "DISK USAGE"
      color: root.textColor
      font.family: Style.font.family
      font.pixelSize: T.type.title
      font.weight: T.weight.bold
      font.letterSpacing: T.tracking.wide
    }

    // Loading / error / empty take the first row's place.
    Text {
      objectName: "listCardMessage"
      visible: root.showMessage && root.list.shownRows > 0
      y: root.list.listY
      width: parent.width
      height: Math.max(root.list.viewportHeight, root.errorMessage !== "" ? root.innerHeight - y : 0)
      verticalAlignment: Text.AlignTop
      elide: Text.ElideRight
      wrapMode: Text.Wrap
      maximumLineCount: Math.max(1, Math.floor(height / 15))
      textFormat: Text.PlainText
      text: root.errorMessage !== "" ? root.errorMessage
        : !root.hasLoaded ? "Loading disk usage..."
        : root.mountFilter.length > 0 ? "No matching filesystems" : "No filesystems found"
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
      Accessible.name: "Disk usage"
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
        spacing: root.list.pitch - root.rowHeight

        Repeater {
          model: root.disks

          Item {
            id: diskRow
            required property var modelData
            required property int index

            width: content.width
            height: root.rowHeight

            Text {
              id: mountText
              // Takes what the usage figure leaves, never less than a third.
              textFormat: Text.PlainText
              text: diskRow.modelData.mount
              color: root.textColor
              font.family: Style.font.family
              font.pixelSize: T.type.body
              font.weight: T.weight.semibold
              elide: Text.ElideRight
              width: Math.max(parent.width / 3, parent.width - usedText.implicitWidth - T.spacing.sm)
            }

            Text {
              id: usedText
              anchors.right: parent.right
              anchors.verticalCenter: mountText.verticalCenter
              textFormat: Text.PlainText
              // Compact rows show the percentage here (the detail line is gone).
              text: root.compactRows ? diskRow.modelData.percent + "%"
                : diskRow.modelData.used + " / " + diskRow.modelData.size
              color: Theme.resolveMutedColor(root.textColor)
              font.family: Style.font.family
              font.pixelSize: T.type.caption
              font.weight: T.weight.semibold
              horizontalAlignment: Text.AlignRight
              elide: Text.ElideLeft
              width: Math.max(0, parent.width - mountText.width - T.spacing.sm)
            }

            // Usage bar
            Item {
              y: Math.ceil(diskNameMetrics.height) + T.spacing.xs
              width: parent.width
              height: T.list.barHeight

              Rectangle {
                anchors.fill: parent
                radius: T.radius.bar
                color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.08)
              }

              Rectangle {
                width: parent.width * (diskRow.modelData.percent / 100)
                height: parent.height
                radius: T.radius.bar
                color: diskRow.modelData.percent > 90 ? Theme.resolveStatusColor(Commons.Color.urgent) : root.accentColor

                Behavior on width {
                  NumberAnimation { duration: 400; easing.type: Easing.OutCubic }
                }
              }
            }

            Text {
              visible: !root.compactRows
              y: Math.ceil(diskNameMetrics.height) + 2 * T.spacing.xs + T.list.barHeight
              width: parent.width
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: diskRow.modelData.percent + "% used · " + diskRow.modelData.avail + " free"
              color: Theme.resolveDimColor(root.textColor)
              font.family: Style.font.family
              font.pixelSize: T.type.caption
              font.weight: T.weight.semibold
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
