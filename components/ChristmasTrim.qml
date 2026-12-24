import QtQuick
import qs.Commons
import "../lib/Christmas.js" as Christmas

// A snowy garland resting on the top edge of a card, with that card's own
// ornament in the corner. Fill the card with this: it takes no input and adds
// nothing to layout. The images load only while it is shown, and it draws a
// still picture, apart from one short reveal when it appears.
Item {
  id: trim
  objectName: "christmasTrim"

  property string widgetId: ""
  property bool active: false
  readonly property bool mirrored: Christmas.mirrored(trim.widgetId)
  readonly property var fit: Christmas.garlandLayout(trim.widgetId, trim.width, trim.height)
  readonly property string artwork: Christmas.garlandName(trim.widgetId)
  property real reveal: trim.active ? 1 : 0

  visible: trim.reveal > 0 && trim.width > 0 && trim.artwork !== ""
  Behavior on reveal { NumberAnimation { duration: Style.duration(900); easing.type: Easing.InOutCubic } }

  Loader {
    active: trim.visible
    sourceComponent: Item {
      width: trim.width
      height: trim.height
      transform: Scale { origin.x: trim.width / 2; xScale: trim.mirrored ? -1 : 1 }

      // The garland grows out of its ornament corner.
      Item {
        objectName: "christmasGarland"
        x: trim.fit.x + trim.fit.ornamentX
        y: trim.fit.y + trim.fit.ornamentY
        width: (trim.fit.width - trim.fit.ornamentX) * trim.reveal
        height: trim.fit.height - trim.fit.ornamentY
        clip: true

        Item {
          width: trim.fit.cut - trim.fit.ornamentX
          height: parent.height
          clip: true
          Image {
            width: Christmas.ART_WIDTH * trim.fit.scale
            height: trim.fit.height
            source: Qt.resolvedUrl("../assets/christmas/" + trim.artwork)
            asynchronous: true
            mipmap: true
          }
          Repeater {
            model: trim.fit.more
            Image {
              required property real modelData
              x: modelData
              width: Christmas.MORE_WIDTH * trim.fit.scale
              height: trim.fit.height
              source: Qt.resolvedUrl("../assets/christmas/" + Christmas.pieceName("more", trim.widgetId))
              asynchronous: true
              mipmap: true
            }
          }
        }

        Image {
          x: trim.fit.endX - trim.fit.ornamentX
          y: -trim.fit.ornamentY
          width: Christmas.END_WIDTH * trim.fit.scale
          height: trim.fit.height
          source: Qt.resolvedUrl("../assets/christmas/" + Christmas.pieceName("end", trim.widgetId))
          asynchronous: true
          mipmap: true
        }
      }
    }
  }
}
