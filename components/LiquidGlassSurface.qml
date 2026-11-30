import QtQuick
import "../lib/LiquidGlass.js" as Liquid
import "../lib/GlassTokens.js" as Glass

// Thick-glass lens. Samples one shared wallpaper plate (already cover-fitted
// to the monitor) and displaces it along the rounded-rect inward normal.
// Shown only for the liquid style when that plate is a still image; Flat and
// Frosted never instantiate it.
ShaderEffect {
  id: lens

  property Item backdropPlate: null
  property real strength: Glass.DEFAULT_STRENGTH
  property real radius: 18
  property color baseColor: "#101315"
  property color ink: "#ffffff"
  property real originX: 0
  property real originY: 0
  property real screenWidth: 1
  property real screenHeight: 1
  property bool lightSurface: false

  // Sampler. The name matches the shader.
  property variant backdrop: backdropPlate ? backdropPlate.texture : null

  // Uniforms, in the shader's block order, after qt_Matrix and qt_Opacity.
  property real cardWidth: width
  property real cardHeight: height
  property real band: Liquid.bandWidth(width, height)
  property real depth: Liquid.refractionDepth(strength)
  property real chroma: Liquid.chromaPx(strength)
  property real satBoost: Liquid.saturationBoost(strength)
  property real highlight: Liquid.highlightAmount(strength)
  property real specularGain: Liquid.specularGain(lightSurface)
  property real lightTheme: lightSurface ? 1.0 : 0.0
  property real contourAlpha: lightSurface ? Glass.edge.contourLight : Glass.edge.contourDark
  property real topSheen: Glass.light.liquidTop * highlight
  property real bottomShade: (Glass.light.liquidBottom + (lightSurface ? 0.04 : 0)) * highlight
  property color tint: Qt.rgba(baseColor.r, baseColor.g, baseColor.b, Glass.tintOpacity(Glass.STYLE_LIQUID, lightSurface, strength))
  property color rimColor: Qt.rgba(1, 1, 1, lightSurface ? Glass.edge.liquidLight : Glass.edge.liquidDark)
  property color counterColor: Qt.rgba(1, 1, 1, (lightSurface ? Glass.edge.liquidLight : Glass.edge.liquidDark) * Liquid.COUNTER_SCALE)
  property color inkColor: Qt.rgba(ink.r, ink.g, ink.b, lightSurface ? Glass.lightEdge.outerLiquid : 0)

  fragmentShader: Qt.resolvedUrl("shaders/liquid.frag.qsb")
  blending: true
}
