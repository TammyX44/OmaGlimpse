import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../lib/GlassTokens.js" as Glass
import "../lib/WidgetTheme.js" as Theme

// Sustained-reading state drawn inside a card's bounds (see
// lib/ReadingAlert.js): a barely-there tint shift plus one small status dot.
// There is intentionally no border, outline or glow. Fill the card with this;
// it adds nothing to layout. Widgets.qml places it above the card surface and
// below the content, so the tint cannot dim readings. Fades follow
// Style.duration; with reduced motion the change is immediate and the static
// dot is the state indicator.
Item {
  id: rim
  objectName: "alertRim"

  property int level: 0
  // Last shown level, so red fades out red instead of turning amber first.
  property int shownLevel: 1
  onLevelChanged: if (rim.level > 0) rim.shownLevel = Math.min(2, rim.level)
  readonly property color warningTone: Commons.Color.warning || "#e0af68"
  readonly property color tone: Theme.resolveStatusColor(rim.shownLevel >= 2 ? Commons.Color.urgent : rim.warningTone)
  // True only while the indicator is on screen at full strength.
  property bool settled: false
  readonly property bool critical: rim.shownLevel >= 2
  property real radius: 18

  readonly property real tintAlpha: rim.critical ? Glass.alert.criticalTintAlpha : Glass.alert.warnTintAlpha
  readonly property real dotInset: height < Glass.alert.compactHeight
    ? Glass.alert.compactDotInset : Glass.alert.dotInset

  opacity: rim.level > 0 ? 1 : 0
  visible: rim.opacity > 0
  onOpacityChanged: rim.settled = rim.opacity > 0.99
  Behavior on opacity { NumberAnimation { duration: Style.duration(450); easing.type: Easing.InOutQuad } }

  Rectangle {
    id: tint
    objectName: "alertTint"
    anchors.fill: parent
    radius: rim.radius
    color: Qt.rgba(rim.tone.r, rim.tone.g, rim.tone.b, rim.tintAlpha)
  }

  Rectangle {
    id: dot
    objectName: "alertDot"
    width: Glass.alert.dotSize
    height: Glass.alert.dotSize
    radius: width / 2
    x: Math.max(0, rim.width - rim.dotInset - width)
    y: rim.dotInset
    color: rim.tone
  }
}
