import QtQuick
import QtQuick.Effects

// The still picture shown on the media card at Christmas when nothing plays.
// It sits along the bottom edge and is masked to the card's corners.
Item {
  id: scene
  objectName: "mediaWinterScene"
  property real radius: 18

  Item {
    id: picture
    anchors.fill: parent
    clip: true
    visible: false
    layer.enabled: true
    Image {
      // Sized by width alone, so the tree always stands clear of the text in
      // the middle. Taller cards simply get more sky.
      readonly property real fit: scene.width / 330
      width: 330 * fit
      height: 180 * fit
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      source: Qt.resolvedUrl("../assets/christmas/scene-media.png")
      asynchronous: true
      mipmap: true
    }
  }
  Rectangle {
    id: corners
    anchors.fill: parent
    radius: scene.radius
    visible: false
    layer.enabled: true
  }
  MultiEffect {
    anchors.fill: parent
    source: picture
    maskEnabled: true
    maskSource: corners
  }
}
