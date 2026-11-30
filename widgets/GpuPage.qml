import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../lib/WidgetTokens.js" as T
import "../lib/GpuModel.js" as Gpu
import "../components"

// One complete carousel page. The outgoing page keeps its last device sample
// while the incoming page moves into place, so names and readings travel together.
Item {
  id: root
  property var device: null
  property int deviceIndex: -1
  property int deviceCount: 0
  property var aliases: ({})
  property bool current: false
  property bool discoveryReady: false
  property bool animateReadings: true
  property real diameter: 110
  property bool compact: false
  property bool showDeviceName: true
  // Text grows with a large ring; "right" puts one label column beside it.
  property real textScale: 1
  property string labelPlacement: "below"
  property real labelWidth: 80
  readonly property bool beside: root.labelPlacement === "right"
  readonly property real ts: root.textScale
  readonly property string statusText: !root.device ? "" : root.device.status === "Ready"
    ? (root.device.temp === null ? "Active" : Math.round(root.device.temp) + "°C") : root.device.status
  readonly property string nameText: root.device ? Gpu.displayName(root.device, root.aliases)
    : root.compact || root.beside ? (root.discoveryReady ? "None" : "…") : root.discoveryReady ? "No GPU detected" : "Detecting…"
  property color accentColor: Commons.Color.accent
  property color textColor: Commons.Color.foreground
  property color subTextColor: Qt.rgba(textColor.r, textColor.g, textColor.b, 0.6)

  width: root.beside ? ring.width : root.diameter
  height: root.beside ? root.diameter : root.diameter + (root.compact ? 52 : 78) * root.ts

  CircularGauge {
    id: ring
    objectName: "gpuRing"
    textScale: root.ts
    labelPlacement: root.beside ? "right" : "below"
    labelWidth: root.labelWidth
    subLabel: root.beside && root.showDeviceName ? root.nameText + (root.statusText ? " · " + root.statusText : "") : ""
    value: root.device && root.device.utilization !== null ? root.device.utilization : 0
    displayText: root.device && root.device.utilization !== null ? "" : "—"
    label: root.deviceCount > 1 ? "GPU " + (root.deviceIndex + 1) + "/" + root.deviceCount : "GPU"
    labelSpacing: (root.compact ? 3 : 8) * root.ts
    animateValue: root.animateReadings
    diameter: root.diameter
    accentColor: root.accentColor
    textColor: root.textColor
    subTextColor: root.subTextColor
  }
  Text {
    objectName: root.current ? "gpuDeviceName" : ""
    visible: root.showDeviceName && !root.beside
    y: root.diameter + (root.compact ? 17 : 27) * root.ts
    width: parent.width
    height: (root.compact ? 12 : 16) * root.ts
    textFormat: Text.PlainText
    text: root.nameText
    color: root.textColor
    font.family: Style.font.family
    font.pixelSize: (root.compact || root.diameter < 64 ? T.type.caption : T.type.body) * root.ts
    font.weight: T.weight.semibold
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
  }
  Text {
    objectName: root.current ? "gpuDeviceDetail" : ""
    visible: !root.compact && !root.beside
    y: root.diameter + 45 * root.ts
    width: parent.width
    height: 16 * root.ts
    textFormat: Text.PlainText
    text: root.device ? root.device.name : ""
    color: root.subTextColor
    font.family: Style.font.family
    font.pixelSize: T.type.caption * root.ts
    font.weight: T.weight.semibold
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
  }
  Text {
    objectName: root.current ? "gpuDeviceStatus" : ""
    visible: !root.beside
    y: root.diameter + (root.compact ? 38 : 61) * root.ts
    width: parent.width
    height: (root.compact ? 13 : 16) * root.ts
    textFormat: Text.PlainText
    text: root.statusText
    color: root.subTextColor
    font.family: Style.font.family
    font.pixelSize: T.type.caption * root.ts
    font.weight: T.weight.semibold
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
  }
}
