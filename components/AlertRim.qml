import QtQuick
import qs.Commons
import qs.Commons as Commons

// The sustained-reading highlight drawn over a card (see lib/ReadingAlert.js):
// a thin edge line and a soft glow that fades inwards, in the theme's warning
// colour (level 1) or urgent colour (level 2). Red is also wider and
// stronger, so the two levels stay apart in muted themes and without relying
// on colour alone. There is no flat wash over the card, so the readings keep
// their own contrast. Fill the card with it; it adds nothing to the card's
// layout. Fades follow Style.duration, so reduced motion turns them off.
Rectangle {
  id: rim
  objectName: "alertRim"
  property int level: 0
  // Last shown level, so a red rim fades out red instead of turning amber.
  property int shownLevel: 1
  onLevelChanged: if (rim.level > 0) rim.shownLevel = Math.min(2, rim.level)
  readonly property color tone: rim.shownLevel >= 2 ? Commons.Color.urgent : Commons.Color.warning
  // True only while the rim is on screen at full strength: amber to red
  // blends, but a rim fading in starts in its own colour.
  property bool settled: false

  readonly property bool critical: rim.shownLevel >= 2
  // Glow depth in px and the strength of its outermost step.
  readonly property int glowSteps: rim.critical ? 14 : 8
  readonly property real glowPeak: rim.critical ? 0.6 : 0.36
  readonly property real edge: rim.critical ? 2 : 1.5

  color: "transparent"
  border.color: rim.tone
  border.width: rim.edge
  opacity: rim.level > 0 ? 1 : 0
  visible: rim.opacity > 0
  onOpacityChanged: rim.settled = rim.opacity > 0.99
  Behavior on opacity { NumberAnimation { duration: Style.duration(450); easing.type: Easing.InOutQuad } }
  Behavior on border.color { enabled: rim.settled; ColorAnimation { duration: Style.duration(450) } }

  // One 1 px ring per step, each fainter than the one outside it.
  Repeater {
    model: rim.glowSteps
    delegate: Rectangle {
      required property int index
      readonly property real inset: rim.edge + index
      readonly property real fall: 1 - index / rim.glowSteps
      x: inset
      y: inset
      width: Math.max(0, rim.width - 2 * inset)
      height: Math.max(0, rim.height - 2 * inset)
      radius: Math.max(0, rim.radius - inset)
      color: "transparent"
      border.width: 1
      border.color: Qt.rgba(rim.tone.r, rim.tone.g, rim.tone.b, rim.glowPeak * fall * fall)
      visible: width > 2 && height > 2
      Behavior on border.color { enabled: rim.settled; ColorAnimation { duration: Style.duration(450) } }
    }
  }
}
