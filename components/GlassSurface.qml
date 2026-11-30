import QtQuick
import QtQuick.Effects
import qs.Commons as Commons
import "../lib/GlassTokens.js" as Glass

// Shared frosted/liquid card material. Liquid refracts the shared wallpaper
// plate. Frosted, when that plate is a still image, blurs the same plate
// inside the card; the blur is captured when the card, the strength or the
// wallpaper changes, not on every frame. Hyprland's blur is left alone. Video
// and software rendering fall back to the tinted rectangle. No animated glare
// and no noise canvas.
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
  readonly property real emphasis: Glass.emphasis(strength)
  readonly property real edgeAlpha: emphasis * (liquid
    ? (lightTheme ? Glass.edge.liquidLight : Glass.edge.liquidDark)
    : (lightTheme ? Glass.edge.frostedLight : Glass.edge.frostedDark))
  readonly property real topAlpha: emphasis * (liquid ? Glass.light.liquidTop : Glass.light.frostedTop)
  readonly property real midAlpha: emphasis * (liquid ? Glass.light.liquidMid : Glass.light.frostedMid)
  readonly property real bottomAlpha: emphasis * ((liquid ? Glass.light.liquidBottom : Glass.light.frostedBottom) + (lightTheme ? 0.04 : 0))
  readonly property real outerEdgeAlpha: emphasis * (liquid ? Glass.lightEdge.outerLiquid : Glass.lightEdge.outerFrosted)
  readonly property real blurRadius: Glass.plateBlurRadius(strength)
  // Long side stays within 360 px. Higher strength samples even smaller, which
  // is both cheaper and a coarser frost. One card is well under half a megabyte.
  readonly property real sampleScale: 1 - 0.55 * Glass.unitStrength(strength)
  readonly property int sampleW: Math.max(48, Math.min(360, Math.round(Math.max(1, width) * sampleScale)))
  readonly property int sampleH: Math.max(32, Math.min(360, Math.round(Math.max(1, height) * sampleScale)))
  // Set by Widgets.qml when the shared wallpaper plate is a still image.
  // Software rendering cannot run ShaderEffect or MultiEffect, so the tinted
  // rectangle stays in place there.
  property Item backdropPlate: null
  property real originX: 0
  property real originY: 0
  property real screenWidth: 0
  property real screenHeight: 0
  readonly property bool plateLive: backdropPlate && backdropPlate.ready
    && screenWidth > 1 && screenHeight > 1
    && GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null
  readonly property bool lensActive: liquid && plateLive
  readonly property bool frostActive: active && !liquid && plateLive
  readonly property string platePath: backdropPlate ? backdropPlate.resolvedPath : ""

  function refreshFrost() {
    if (!frostActive) return
    frostCrop.scheduleUpdate()
  }

  visible: active

  onFrostActiveChanged: refreshFrost()
  onOriginXChanged: refreshFrost()
  onOriginYChanged: refreshFrost()
  onWidthChanged: refreshFrost()
  onHeightChanged: refreshFrost()
  onBlurRadiusChanged: refreshFrost()
  onRadiusChanged: refreshFrost()
  onPlatePathChanged: refreshFrost()
  onSampleWChanged: refreshFrost()
  onSampleHChanged: refreshFrost()

  // Rounded mask for the frosted crop. Kept out of the blurred item so the
  // effect can read it.
  Rectangle {
    id: frostMask
    anchors.fill: parent
    radius: glass.radius
    color: "white"
    visible: false
  }

  // The crop is live:false, so the shared plate is sampled only when
  // refreshFrost runs. The layer caches the blur; it updates when that crop
  // or the strength changes, not on a timer. A second ShaderEffectSource does
  // not see this layer while the item is hidden, so the blurred item is shown
  // directly.
  Item {
    id: frostSource
    width: glass.width
    height: glass.height
    visible: glass.frostActive
    ShaderEffectSource {
      id: frostCrop
      anchors.fill: parent
      sourceItem: glass.backdropPlate ? glass.backdropPlate.texture : null
      sourceRect: Qt.rect(glass.originX, glass.originY, Math.max(1, glass.width), Math.max(1, glass.height))
      live: false
      hideSource: false
      smooth: true
      textureSize: Qt.size(glass.sampleW, glass.sampleH)
    }
    layer.enabled: glass.frostActive
    layer.effect: MultiEffect {
      blurEnabled: glass.blurRadius >= 0.5
      blur: Math.min(1, glass.blurRadius / Glass.BLUR_MAX)
      blurMax: Glass.BLUR_MAX
      // The default multiplier is 0, which leaves the image sharp.
      blurMultiplier: 1
      maskEnabled: true
      maskSource: frostMask
    }
  }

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
    border.color: Qt.rgba(1, 1, 1, glass.emphasis * (glass.lightTheme ? Glass.edge.contourLight : Glass.edge.contourDark))
  }
}
