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

// Tint alpha by style and theme brightness. Strength 0 is the lightest tint
// that still passes the light-theme contrast floor (0.54 on the review
// wallpapers). Strength 100 is much denser. The span is at least 0.30 so a
// few slider steps are visible even when blur barely changes a smooth wall.
function tintOpacity(style, lightTheme, strength) {
  var s = unitStrength(strength)
  var liquid = normalizeStyle(style) === STYLE_LIQUID
  if (normalizeStyle(style) === STYLE_FLAT) return 0
  if (lightTheme) return (liquid ? 0.54 : 0.55) + (liquid ? 0.34 : 0.35) * s
  return (liquid ? 0.22 : 0.28) + (liquid ? 0.50 : 0.52) * s
}

// Frosted plate blur, in pixels of the card. 0 is a crisp sample of the
// wallpaper; 48 is a heavy frost. The QML effect uses this as MultiEffect
// blurMax and does not ask Hyprland to change its own blur.
var BLUR_MAX = 48

function plateBlurRadius(strength) {
  return BLUR_MAX * unitStrength(strength)
}

// Edge, sheen and shadow share one curve: about the previous weight near the
// default of 55, clearly lighter at 0 and heavier at 100.
function emphasis(strength) {
  return 0.40 + 1.10 * unitStrength(strength)
}

var edge = {
  frostedDark: 0.13,
  frostedLight: 0.38,
  liquidDark: 0.18,
  liquidLight: 0.44,
  contourDark: 0.08,
  contourLight: 0.20,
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
var lightText = {
  // Light-theme foregrounds are often deliberately soft (Catppuccin Latte's
  // is a mauve grey). Scale their RGB toward black for card text while keeping
  // the theme hue; dark-theme colors are never passed through this path.
  inkScale: 0.10,
  secondaryAlpha: 0.88,
  mutedAlpha: 0.80,
  dimAlpha: 0.70,
  trackAlpha: 0.52,
  statusMix: 0.68,
  accentMix: 0.55
}

var lightEdge = {
  outerFrosted: 0.10,
  outerLiquid: 0.12
}

var lightShadow = {
  contactAlpha: 0.12,
  contactBlur: 0.35,
  contactOffset: 1,
  wideAlpha: 0.075,
  wideBlur: 1.0,
  wideOffset: 8
}

function luminance(rgb) {
  function channel(v) {
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
  }
  return 0.2126 * channel(rgb.r) + 0.7152 * channel(rgb.g) + 0.0722 * channel(rgb.b)
}

function composite(fg, bg, alpha) {
  return {
    r: fg.r * alpha + bg.r * (1 - alpha),
    g: fg.g * alpha + bg.g * (1 - alpha),
    b: fg.b * alpha + bg.b * (1 - alpha)
  }
}

function contrastRatio(a, b) {
  var la = luminance(a), lb = luminance(b)
  var hi = Math.max(la, lb), lo = Math.min(la, lb)
  return (hi + 0.05) / (lo + 0.05)
}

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
  BLUR_MAX: BLUR_MAX,
  plateBlurRadius: plateBlurRadius,
  emphasis: emphasis,
  edge: edge,
  light: light,
  lightText: lightText,
  lightEdge: lightEdge,
  lightShadow: lightShadow,
  luminance: luminance,
  composite: composite,
  contrastRatio: contrastRatio,
  noiseAlpha: noiseAlpha,
  alert: alert
}
