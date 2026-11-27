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
import "../lib/WidgetTheme.js" as Theme
import "../lib/WidgetTokens.js" as T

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

  readonly property var widgetCfg: Config.widgetConfig(root.config, root.widgetId) || {}
  readonly property int refreshInterval: Config.widgetRefreshInterval(root.config, root.widgetId)
  readonly property var mountFilter: Array.isArray(root.widgetCfg.mounts)
    ? root.widgetCfg.mounts : []
  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property real sideMargin: root.width < 220 ? T.padding.compact + 4 : T.padding.card
  readonly property var diskCommand: {
    var args = ["timeout", "--kill-after=1s", "5s", "env", "LC_ALL=C", "df", "-h", "--output=target,size,used,avail,pcent,source"]
    if (root.mountFilter.length > 0) args.push("--")
    for (var i = 0; i < root.mountFilter.length; i++) {
      var mount = String(root.mountFilter[i] || "").trim()
      if (mount) args.push(mount)
    }
    return args
  }

  color: root.cardColor
  borderSpec: Border.surfaceSpec("widget", "border", root.borderColor, 1)
  radius: root.cardRadius
  padding: root.compactHeight ? T.padding.compact : T.padding.card

  width: widgetCardWidth > 0 ? widgetCardWidth : 300
  // Keep Auto's original measurement independent of the clipped list height.
  readonly property real naturalCardHeight: heading.implicitHeight + listContent.implicitHeight
    + (listContent.implicitHeight > 0 ? T.header.gap : 0) + 2 * T.padding.card
  readonly property real minimumCardHeight: Math.max(80, 2 * T.padding.compact + heading.implicitHeight + 4
    + diskNameMetrics.height + 8 + 6 + diskDetailMetrics.height)
  readonly property bool compactHeight: root.height < root.naturalCardHeight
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
    }
    if (root.refreshQueued) {
      root.refreshQueued = false
      Qt.callLater(root.refresh)
    }
  }

  function updateDisks(raw) {
    disks = Model.parseDiskUsage(raw, root.mountFilter)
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
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: root.sideMargin
    anchors.rightMargin: root.sideMargin
    height: Math.min(heading.implicitHeight + listViewport.anchors.topMargin + listContent.implicitHeight,
      Math.max(0, root.height - 2 * root.padding))

    Text {
      id: heading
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

    Flickable {
      id: listViewport
      objectName: "listCardViewport"
      anchors.top: heading.bottom
      anchors.topMargin: listContent.implicitHeight > 0
        ? (root.compactHeight ? T.header.gapCompact : T.header.gap) : 0
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      clip: true
      contentWidth: width
      contentHeight: listContent.implicitHeight
      flickableDirection: Flickable.VerticalFlick
      boundsBehavior: Flickable.StopAtBounds
      activeFocusOnTab: true
      Accessible.role: Accessible.List
      Accessible.name: "Disk usage"
      Accessible.description: "Scroll with the mouse wheel, arrow keys, Page Up or Page Down."

      function scrollTo(position) {
        cancelFlick()
        contentY = Math.max(0, Math.min(position, Math.max(0, contentHeight - height)))
      }
      onContentHeightChanged: scrollTo(contentY)
      onHeightChanged: scrollTo(contentY)
      Keys.onPressed: function(event) {
        switch (event.key) {
        case Qt.Key_Up: scrollTo(contentY - 32); break
        case Qt.Key_Down: scrollTo(contentY + 32); break
        case Qt.Key_PageUp: scrollTo(contentY - height); break
        case Qt.Key_PageDown: scrollTo(contentY + height); break
        case Qt.Key_Home: scrollTo(0); break
        case Qt.Key_End: scrollTo(contentHeight); break
        default: event.accepted = false; return
        }
        event.accepted = true
      }
      TapHandler { onTapped: listViewport.forceActiveFocus() }
      Controls.ScrollBar.vertical: Controls.ScrollBar {
        parent: content
        x: listViewport.width + 6
        y: listViewport.y
        height: listViewport.height
        width: 6
        policy: Controls.ScrollBar.AsNeeded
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
        spacing: T.list.rowGap

        Text {
          width: parent.width
          visible: !root.hasLoaded && root.disks.length === 0
          textFormat: Text.PlainText
          text: "Loading disk usage..."
          color: Theme.resolveMutedColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: T.type.body
        }

        Text {
          width: parent.width
          visible: root.errorMessage !== ""
          textFormat: Text.PlainText
          text: root.errorMessage
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: T.type.body
          wrapMode: Text.Wrap
        }

        Text {
          width: parent.width
          visible: root.hasLoaded && root.errorMessage === "" && root.disks.length === 0
          textFormat: Text.PlainText
          text: root.mountFilter.length > 0 ? "No matching filesystems" : "No filesystems found"
          color: Theme.resolveMutedColor(root.textColor)
          font.family: Style.font.family
          font.pixelSize: T.type.body
        }

        Repeater {
          model: root.disks

          Column {
            id: diskRow
            required property var modelData
            required property int index

            width: content.width
            spacing: T.spacing.xs

            Row {
              width: parent.width
              spacing: 0

              Text {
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
                textFormat: Text.PlainText
                text: diskRow.modelData.used + " / " + diskRow.modelData.size
                color: Theme.resolveMutedColor(root.textColor)
                font.family: Style.font.family
                font.pixelSize: T.type.caption
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
                width: parent.width - x
              }
            }

            // Usage bar
            Item {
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
                color: diskRow.modelData.percent > 90 ? Commons.Color.urgent : root.accentColor

                Behavior on width {
                  NumberAnimation { duration: 400; easing.type: Easing.OutCubic }
                }
              }
            }

            Text {
              width: parent.width
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: diskRow.modelData.percent + "% used · " + diskRow.modelData.avail + " free"
              color: Theme.resolveDimColor(root.textColor)
              font.family: Style.font.family
              font.pixelSize: T.type.caption
            }
          }
        }
      }
    }

    Rectangle {
      objectName: "listCardFocus"
      anchors.fill: listViewport
      visible: listViewport.activeFocus
      color: "transparent"
      border.width: 1
      border.color: root.accentColor
      radius: T.radius.bar
    }
  }
}
