// Shared glass-material tokens. Pure data and small pure functions so the
// values can be tested outside QML; theme colours themselves are resolved in
// QML from Commons.Color or the user's custom colour overrides.

var STYLE_FLAT = "flat"
var STYLE_FROSTED = "frosted"
var STYLE_LIQUID = "liquid"
var STYLES = [STYLE_FLAT, STYLE_FROSTED, STYLE_LIQUID]
var DEFAULT_STYLE = STYLE_FROSTED
var DEFAULT_STRENGTH = 55

function clamp(value, fallback, minimum, maximum) {
  var n = Number(value)
  if (!isFinite(n)) return fallback
  return Math.max(minimum, Math.min(maximum, n))
}

function normalizeStyle(value) {
  var s = String(value || "").toLowerCase()
  return STYLES.indexOf(s) !== -1 ? s : DEFAULT_STYLE
}

function normalizeStrength(value) {
  return clamp(value, DEFAULT_STRENGTH, 0, 100)
}

function unitStrength(value) {
  return normalizeStrength(value) / 100
}

// Tint alpha by style and theme brightness. Even at strength 0 the tint keeps
// a readability floor: compositor support cannot be detected through
// Quickshell 0.3, so Frosted must remain legible when no blur is composited.
function tintOpacity(style, lightTheme, strength) {
  var s = unitStrength(strength)
  var liquid = normalizeStyle(style) === STYLE_LIQUID
  if (normalizeStyle(style) === STYLE_FLAT) return 0
  if (liquid) return (lightTheme ? 0.44 : 0.38) + (lightTheme ? 0.18 : 0.22) * s
  return (lightTheme ? 0.50 : 0.45) + (lightTheme ? 0.20 : 0.25) * s
}

var edge = {
  frostedDark: 0.13,
  frostedLight: 0.24,
  liquidDark: 0.18,
  liquidLight: 0.30,
  contourDark: 0.08,
  contourLight: 0.14,
  width: 1
}

var light = {
  frostedTop: 0.07,
  frostedMid: 0.025,
  liquidTop: 0.11,
  liquidMid: 0.045,
  frostedBottom: 0.04,
  liquidBottom: 0.07
}

// The compositor already applies grain to its blur, and a QML noise canvas is
// a texture/repaint cost on every resize. The production material therefore
// deliberately uses no additional noise.
var noiseAlpha = 0

var alert = {
  warnTintAlpha: 0.04,
  criticalTintAlpha: 0.07,
  dotSize: 6,
  dotInset: 10,
  compactDotInset: 6,
  compactHeight: 80
}

if (typeof module !== "undefined") module.exports = {
  STYLE_FLAT: STYLE_FLAT,
  STYLE_FROSTED: STYLE_FROSTED,
  STYLE_LIQUID: STYLE_LIQUID,
  STYLES: STYLES,
  DEFAULT_STYLE: DEFAULT_STYLE,
  DEFAULT_STRENGTH: DEFAULT_STRENGTH,
  normalizeStyle: normalizeStyle,
  normalizeStrength: normalizeStrength,
  unitStrength: unitStrength,
  tintOpacity: tintOpacity,
  edge: edge,
  light: light,
  noiseAlpha: noiseAlpha,
  alert: alert
}
