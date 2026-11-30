import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../lib/WidgetTokens.js" as T
import "../lib/SizeTier.js" as Tier

// Edge and corner resize grips for one card, shown only in edit mode.
//
// This item is pure interaction and feedback: it reports pointer movement as a
// delta from where the press began and never changes the card itself. The host
// turns deltas into geometry, applies them, and feeds the result back through
// badgeText, hintText, limitText and the limit flags.
//
// Every hit area lies inside the card, so the overlay's input mask (one
// rectangle per card) already covers it. Nothing here animates continuously:
// the only transitions are short fades when the pointer enters or leaves a
// grip, or when a limit is reached.
Item {
  id: root
  objectName: "resizeHandles"

  property color accentColor: Commons.Color.accent
  property color limitColor: Commons.Color.urgent
  property color textColor: Commons.Color.foreground
  property color badgeColor: Commons.Color.background
  property real cardRadius: T.radius.card
  property bool interactive: true

  // Feedback from the host while a resize is in progress.
  property string badgeText: ""
  property string hintText: ""
  property string limitText: ""
  property bool limitWidth: false
  property bool limitHeight: false

  // Grab areas never take more than a third of a side (a quarter for edge
  // strips), so even a 120 x 56 card keeps a free middle to move it by.
  readonly property var hitSizes: Tier.handleSizes(root.width, root.height, T.handle.edgeHit, T.handle.cornerHit)
  readonly property string activeHandle: pointerState.handle
  readonly property bool active: pointerState.handle !== ""
  readonly property bool activeIsLimited: (activeEdges.east || activeEdges.west ? root.limitWidth : false)
    || (activeEdges.north || activeEdges.south ? root.limitHeight : false)
  readonly property var activeEdges: ({
    north: pointerState.handle.indexOf("n") !== -1, south: pointerState.handle.indexOf("s") !== -1,
    east: pointerState.handle.indexOf("e") !== -1, west: pointerState.handle.indexOf("w") !== -1 })

  // dx and dy are the pointer's travel since the press, in window coordinates.
  signal resizeStarted(string handle)
  signal resizeMoved(string handle, real dx, real dy, bool snapOff)
  signal resizeFinished(string handle, bool canceled)
  signal resetRequested(string handle)

  QtObject {
    id: pointerState
    property string handle: ""
    property real sceneX: 0
    property real sceneY: 0
  }

  function placeBadge() {
    if (!root.active) return
    var margin = T.spacing.sm
    var origin = root.mapToItem(null, 0, 0)
    var bx = pointerState.sceneX + T.spacing.lg
    var by = pointerState.sceneY + T.spacing.lg + T.spacing.xs
    var maxX = (root.Window.width || bx + badge.width + margin) - badge.width - margin
    var maxY = (root.Window.height || by + badge.height + margin) - badge.height - margin
    if (by > maxY) by = pointerState.sceneY - badge.height - T.spacing.md
    badge.x = Math.max(margin, Math.min(bx, maxX)) - origin.x
    badge.y = Math.max(margin, Math.min(by, maxY)) - origin.y
  }

  // Active edges, drawn along the straight part of each side.
  Repeater {
    model: ["north", "south", "east", "west"]
    Rectangle {
      required property string modelData
      readonly property bool horizontal: modelData === "north" || modelData === "south"
      readonly property real span: Math.max(0, (horizontal ? root.width : root.height) - 2 * root.cardRadius)
      readonly property bool limited: horizontal ? root.limitHeight : root.limitWidth
      visible: root.active && root.activeEdges[modelData] === true
      x: horizontal ? root.cardRadius : (modelData === "west" ? 0 : root.width - width)
      y: horizontal ? (modelData === "north" ? 0 : root.height - height) : root.cardRadius
      width: horizontal ? span : T.handle.edgeLine
      height: horizontal ? T.handle.edgeLine : span
      radius: T.handle.edgeLine / 2
      color: limited ? root.limitColor : root.accentColor
      Behavior on color { ColorAnimation { duration: 120 } }
    }
  }

  Repeater {
    model: ["nw", "n", "ne", "e", "se", "s", "sw", "w"]

    Item {
      id: grip
      required property string modelData
      objectName: "resizeHandle-" + modelData
      readonly property string name: modelData
      readonly property bool corner: name.length === 2
      readonly property bool vertical: name === "n" || name === "s"
      readonly property bool atWest: name.indexOf("w") !== -1
      readonly property bool atEast: name.indexOf("e") !== -1
      readonly property bool atNorth: name.indexOf("n") !== -1
      readonly property bool atSouth: name.indexOf("s") !== -1
      readonly property bool engaged: area.containsMouse || root.activeHandle === name
      readonly property bool limited: root.activeHandle === name && root.activeIsLimited
      readonly property real hit: vertical ? root.hitSizes.edgeY : root.hitSizes.edgeX
      readonly property real corners: root.hitSizes.corner

      // Corner squares sit in each corner; edge strips fill what is between.
      x: corner ? (atWest ? 0 : root.width - width) : (vertical ? corners : (atWest ? 0 : root.width - width))
      y: corner ? (atNorth ? 0 : root.height - height) : (vertical ? (atNorth ? 0 : root.height - height) : corners)
      width: corner ? corners : (vertical ? Math.max(0, root.width - 2 * corners) : hit)
      height: corner ? corners : (vertical ? hit : Math.max(0, root.height - 2 * corners))
      opacity: !root.interactive ? 0.25 : (root.active && root.activeHandle !== name ? 0.25 : 1)
      Behavior on opacity { NumberAnimation { duration: 120 } }

      // Edge: a thin bar centred in its strip.
      Rectangle {
        visible: !grip.corner
        anchors.centerIn: parent
        width: grip.vertical ? Math.min(T.handle.barLength, Math.max(0, grip.width - T.spacing.md)) : T.handle.bar
        height: grip.vertical ? T.handle.bar : Math.min(T.handle.barLength, Math.max(0, grip.height - T.spacing.md))
        radius: T.radius.bar
        color: grip.limited ? root.limitColor : root.accentColor
        opacity: grip.engaged ? 0.95 : 0.4
        Behavior on opacity { NumberAnimation { duration: 120 } }
        Behavior on color { ColorAnimation { duration: 120 } }
      }

      // Corner: a small round grip tucked inside the card's rounded corner.
      Rectangle {
        visible: grip.corner
        readonly property real inset: Math.min(T.handle.inset, Math.max(0, (grip.width - width) / 2))
        x: grip.atWest ? inset : grip.width - width - inset
        y: grip.atNorth ? inset : grip.height - height - inset
        width: Math.min(T.handle.grip, grip.width)
        height: width
        radius: width / 2
        color: grip.limited ? root.limitColor : root.accentColor
        border.width: 1
        border.color: Qt.rgba(root.badgeColor.r, root.badgeColor.g, root.badgeColor.b, 0.6)
        opacity: grip.engaged ? 1 : 0.75
        scale: grip.engaged ? 1.25 : 1
        Behavior on opacity { NumberAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 120 } }
      }

      MouseArea {
        id: area
        property real pressX: 0
        property real pressY: 0
        property bool moved: false
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        cursorShape: grip.name === "n" || grip.name === "s" ? Qt.SizeVerCursor
          : grip.name === "e" || grip.name === "w" ? Qt.SizeHorCursor
          : grip.name === "nw" || grip.name === "se" ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor

        function finish(canceled) {
          if (!area.moved) return
          area.moved = false
          var handle = pointerState.handle
          pointerState.handle = ""
          root.resizeFinished(handle, canceled)
        }

        onPressed: function(mouse) {
          var p = area.mapToItem(null, mouse.x, mouse.y)
          area.pressX = p.x
          area.pressY = p.y
          area.moved = false
        }
        onPositionChanged: function(mouse) {
          if (!area.pressed) return
          // Window coordinates stay put while the card moves under the pointer.
          var p = area.mapToItem(null, mouse.x, mouse.y)
          var dx = p.x - area.pressX, dy = p.y - area.pressY
          if (!area.moved) {
            if (Math.abs(dx) + Math.abs(dy) < 3) return
            area.moved = true
            pointerState.handle = grip.name
            root.resizeStarted(grip.name)
          }
          pointerState.sceneX = p.x
          pointerState.sceneY = p.y
          root.resizeMoved(grip.name, dx, dy, (mouse.modifiers & Qt.AltModifier) !== 0)
          root.placeBadge()
        }
        onReleased: area.finish(false)
        onCanceled: area.finish(true)
        onDoubleClicked: root.resetRequested(grip.name)
      }
    }
  }

  // Size badge, following the pointer. Visual only.
  Rectangle {
    id: badge
    visible: root.active && root.badgeText !== ""
    z: 10
    width: badgeColumn.implicitWidth + 2 * T.spacing.md
    height: badgeColumn.implicitHeight + 2 * T.spacing.sm
    radius: T.radius.control + 2
    color: Qt.rgba(root.badgeColor.r, root.badgeColor.g, root.badgeColor.b, 0.94)
    border.width: 1
    border.color: root.activeIsLimited ? root.limitColor : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.6)

    Column {
      id: badgeColumn
      anchors.centerIn: parent
      spacing: T.spacing.xxs
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.badgeText
        textFormat: Text.PlainText
        color: root.textColor
        font.family: Style.font.family
        font.pixelSize: T.type.value
        font.weight: T.weight.semibold
      }
      Text {
        visible: text !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.limitText !== "" ? root.limitText : root.hintText
        textFormat: Text.PlainText
        color: root.limitText !== "" ? root.limitColor : root.accentColor
        font.family: Style.font.family
        font.pixelSize: T.type.caption
        font.weight: T.weight.semibold
      }
    }
  }
}
