import QtQuick
import qs.Commons
import qs.Commons as Commons

// The sustained-reading highlight drawn over a card (see lib/ReadingAlert.js):
// a rim and a faint wash in the theme's warning colour (level 1) or urgent
// colour (level 2). Red is also thicker and stronger, so the two levels stay
// apart in muted themes and without relying on colour alone. Fill the card
// with it; it adds nothing to the card's layout. Fades follow Style.duration,
// so reduced motion turns them off.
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
  color: Qt.rgba(rim.tone.r, rim.tone.g, rim.tone.b, rim.critical ? 0.14 : 0.07)
  border.color: rim.tone
  border.width: rim.critical ? 3 : 2
  opacity: rim.level > 0 ? 1 : 0
  visible: rim.opacity > 0
  onOpacityChanged: rim.settled = rim.opacity > 0.99
  Behavior on opacity { NumberAnimation { duration: Style.duration(450); easing.type: Easing.InOutQuad } }
  Behavior on color { enabled: rim.settled; ColorAnimation { duration: Style.duration(450) } }
  Behavior on border.color { enabled: rim.settled; ColorAnimation { duration: Style.duration(450) } }
}
