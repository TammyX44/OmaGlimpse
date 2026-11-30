import QtQuick
import qs.Commons as Commons
import "../lib/GlassTokens.js" as Glass

// Shared frosted/liquid card material. The compositor supplies the real
// backdrop blur through BackgroundEffect; this item supplies the tint, light
// falloff and inner edge. It deliberately has no animated glare and no noise
// canvas: nothing here repaints per frame, and the material stays readable as
// a static tinted surface when compositor blur is unavailable.
Item {
  id: glass

  property string styleName: Glass.STYLE_FROSTED
  property real strength: Glass.DEFAULT_STRENGTH
  property real radius: 18
  // RGB source for the tint. Widgets.qml passes the resolved theme/custom card
  // colour; this component chooses the material alpha from GlassTokens.
  property color baseColor: Commons.Color.background
  property color inkColor: Commons.Color.foreground

  readonly property string effectiveStyle: Glass.normalizeStyle(styleName)
  readonly property bool liquid: effectiveStyle === Glass.STYLE_LIQUID
  readonly property bool active: effectiveStyle !== Glass.STYLE_FLAT
  readonly property real baseLuma: 0.2126 * baseColor.r + 0.7152 * baseColor.g + 0.0722 * baseColor.b
  readonly property bool lightTheme: baseLuma >= 0.5
  readonly property real tintOpacity: Glass.tintOpacity(effectiveStyle, lightTheme, strength)
  readonly property real edgeAlpha: liquid
    ? (lightTheme ? Glass.edge.liquidLight : Glass.edge.liquidDark)
    : (lightTheme ? Glass.edge.frostedLight : Glass.edge.frostedDark)
  readonly property real topAlpha: liquid ? Glass.light.liquidTop : Glass.light.frostedTop
  readonly property real midAlpha: liquid ? Glass.light.liquidMid : Glass.light.frostedMid
  readonly property real bottomAlpha: (liquid ? Glass.light.liquidBottom : Glass.light.frostedBottom) + (lightTheme ? 0.04 : 0)
  readonly property real outerEdgeAlpha: liquid ? Glass.lightEdge.outerLiquid : Glass.lightEdge.outerFrosted
  // Set by Widgets.qml when the shared wallpaper plate is a still image.
  // Software rendering cannot run ShaderEffect, so the restrained liquid
  // material stays in place there.
  property Item backdropPlate: null
  property real originX: 0
  property real originY: 0
  property real screenWidth: 0
  property real screenHeight: 0
  readonly property bool lensActive: liquid && backdropPlate && backdropPlate.ready
    && screenWidth > 1 && screenHeight > 1
    && GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null

  visible: active

  Loader {
    anchors.fill: parent
    active: glass.lensActive
    visible: active
    sourceComponent: lensComponent
  }

  Component {
    id: lensComponent
    LiquidGlassSurface {
      anchors.fill: parent
      backdropPlate: glass.backdropPlate
      strength: glass.strength
      radius: glass.radius
      baseColor: glass.baseColor
      ink: glass.inkColor
      originX: glass.originX
      originY: glass.originY
      screenWidth: glass.screenWidth
      screenHeight: glass.screenHeight
      lightSurface: glass.lightTheme
    }
  }

  Rectangle {
    visible: !glass.lensActive
    anchors.fill: parent
    radius: glass.radius
    color: Qt.rgba(glass.baseColor.r, glass.baseColor.g, glass.baseColor.b, glass.tintOpacity)
  }

  // Restrained vertical light falloff: a top sheen, clear middle and small
  // bottom shade. The stops carry their own alpha, so no extra mask or effect
  // is needed and the rounded corners are honoured by the Rectangle itself.
  Rectangle {
    visible: !glass.lensActive
    anchors.fill: parent
    radius: glass.radius
    gradient: Gradient {
      GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, glass.topAlpha) }
      GradientStop { position: 0.24; color: Qt.rgba(1, 1, 1, glass.midAlpha) }
      GradientStop { position: 0.58; color: Qt.rgba(1, 1, 1, 0.0) }
      GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, glass.bottomAlpha) }
    }
  }

  // Light materials need a dual edge: a dark outer hairline separates the
  // card from pale wallpaper, while the inset light stroke keeps the glass edge
  // crisp. The hairline is light-theme-only, so dark rendering is unchanged.
  Rectangle {
    visible: glass.lightTheme && !glass.lensActive
    anchors.fill: parent
    radius: glass.radius
    color: "transparent"
    border.width: Glass.edge.width
    border.color: Qt.rgba(glass.inkColor.r, glass.inkColor.g, glass.inkColor.b, glass.outerEdgeAlpha)
  }

  Rectangle {
    visible: !glass.lensActive
    anchors.fill: parent
    anchors.margins: glass.lightTheme ? 1 : 0
    radius: Math.max(0, glass.radius - (glass.lightTheme ? 1 : 0))
    color: "transparent"
    border.width: Glass.edge.width
    border.color: Qt.rgba(1, 1, 1, glass.edgeAlpha)
  }

  Rectangle {
    visible: glass.liquid && !glass.lensActive
    anchors.fill: parent
    anchors.margins: glass.lightTheme ? 2 : 1
    radius: Math.max(0, glass.radius - (glass.lightTheme ? 2 : 1))
    color: "transparent"
    border.width: Glass.edge.width
    border.color: Qt.rgba(1, 1, 1, glass.lightTheme ? Glass.edge.contourLight : Glass.edge.contourDark)
  }
}
