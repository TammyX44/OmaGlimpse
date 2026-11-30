// Color resolution helpers: theme-following or custom overrides.
// When themeMode === "theme", colors come from the Color singleton
// (which reads the active Omarchy theme's colors.toml + shell.toml).
// When themeMode === "custom", user-specified hex colors from config win.
// Qt 6.12 adds a QtQuick `Color` singleton that shadows Omarchy's, so the
// theme palette is read through the `Commons` alias every importer declares.
function palette() { return typeof Commons !== "undefined" && Commons.Color ? Commons.Color : Color }

// Light-theme contrast tokens. These mirror GlassTokens.lightText; the two
// files stay separate because QML JavaScript resources cannot use Node-style
// requires and these files are also loaded by the pure Node tests.
var lightInkScale = 0.10
var lightSecondaryAlpha = 0.88
var lightMutedAlpha = 0.80
var lightDimAlpha = 0.70
var lightTrackAlpha = 0.52
var lightStatusMix = 0.68
var lightAccentMix = 0.55

function normalizeHex(hex) {
  var s = String(hex === null || hex === undefined ? "" : hex).trim()
  return /^#(?:[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$/.test(s) ? s : ""
}

function hexToColor(hex) {
  var s = normalizeHex(hex)
  if (!s) return null
  var h = s.match(/^#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?$/)
  if (!h) return null
  return Qt.rgba(
    parseInt(h[1].substr(0, 2), 16) / 255,
    parseInt(h[1].substr(2, 2), 16) / 255,
    parseInt(h[1].substr(4, 2), 16) / 255,
    h[2] ? parseInt(h[2], 16) / 255 : 1)
}

function resolveAccent(config) {
  if (config && config.themeMode === "custom") {
    var c = hexToColor(config.colors && config.colors.accent)
    if (c) return c
  }
  var accent = palette().accent
  if (!lightSurface()) return accent
  return mixToward(accent, scaleColor(palette().foreground, lightInkScale), lightAccentMix)
}

function luma(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
function lightSurface() {
  if (typeof Commons === "undefined" && typeof Color === "undefined") return false
  return luma(palette().background) >= 0.5
}
function scaleColor(c, scale) { return Qt.rgba(c.r * scale, c.g * scale, c.b * scale, c.a) }
function mixToward(c, target, amount) {
  return Qt.rgba(c.r * (1 - amount) + target.r * amount,
    c.g * (1 - amount) + target.g * amount,
    c.b * (1 - amount) + target.b * amount, c.a)
}

function resolveTextColor(config) {
  if (config && config.themeMode === "custom") {
    var c = hexToColor(config.colors && config.colors.textColor)
    if (c) return c
  }
  var fg = palette().foreground
  // Dark-theme foregrounds are already high contrast. On light surfaces many
  // themes use a soft mauve/grey foreground; deepen it, preserving its hue.
  return lightSurface() ? scaleColor(fg, lightInkScale) : fg
}

function resolveCardColor(config) {
  var opacity = config && config.colors ? Number(config.colors.cardOpacity) : 0.92
  if (!isFinite(opacity)) opacity = 0.92
  opacity = Math.max(0, Math.min(1, opacity))

  if (config && config.themeMode === "custom") {
    var c = hexToColor(config.colors && config.colors.cardBackground)
    if (c) return Qt.rgba(c.r, c.g, c.b, opacity)
  }

  // Theme mode: use background color with opacity. On light themes a nearly
  // opaque Flat card reads as white paper; keep it a little translucent.
  var bg = palette().background
  if (lightSurface()) opacity = Math.min(opacity, 0.82)
  return Qt.rgba(bg.r, bg.g, bg.b, opacity)
}

function resolveBorderColor(config) {
  var opacity = config && config.colors ? Number(config.colors.borderOpacity) : 0.12
  if (!isFinite(opacity)) opacity = 0.12
  opacity = Math.max(0, Math.min(1, opacity))

  if (config && config.themeMode === "custom") {
    var c = hexToColor(config.colors && config.colors.borderColor)
    if (c) return Qt.rgba(c.r, c.g, c.b, opacity)
  }

  // Theme mode: use foreground with low opacity. Pale wallpapers need a
  // slightly stronger hairline than the dark-theme default.
  var fg = palette().foreground
  if (lightSurface() && Math.abs(opacity - 0.12) < 0.001) opacity = 0.20
  return Qt.rgba(fg.r, fg.g, fg.b, opacity)
}

function resolveTrackColor(config, textColor) {
  // Gauge track ring — always a dim version of foreground
  var fg = textColor || palette().foreground
  return Qt.rgba(fg.r, fg.g, fg.b, lightSurface() ? lightTrackAlpha : 0.10)
}

function resolveStatusColor(c) {
  if (!lightSurface()) return c
  var col = typeof c === "string" ? hexToColor(c) : c
  if (!col) return c
  return mixToward(col, scaleColor(palette().foreground, lightInkScale), lightStatusMix)
}

function resolveTempColor(temp) {
  // Semantic temperature colors: green=cool, yellow=warm, orange=hot, red=critical
  if (temp >= 85) return palette().urgent
  if (temp >= 70) return resolveStatusColor("#db9d4f")  // orange
  if (temp >= 55) return resolveStatusColor("#e0af68")  // yellow
  return resolveStatusColor("#9ece6a")                  // green
}

function resolveTempStatus(temp) {
  if (temp >= 85) return "Critical"
  if (temp >= 70) return "Hot"
  if (temp >= 55) return "Warm"
  return "Cool"
}

// Semantic resource color: green=low, yellow=moderate, orange=high, red=critical
function resolveLoadColor(percent) {
  if (percent >= 90) return palette().urgent
  if (percent >= 75) return resolveStatusColor("#db9d4f")  // orange
  if (percent >= 50) return resolveStatusColor("#e0af68")  // yellow
  return resolveStatusColor("#9ece6a")                     // green
}

// Semantic battery color: green=good, yellow=low, red=critical
function resolveBatteryColor(percent, charging) {
  if (charging) return resolveStatusColor("#9ece6a") // green when charging
  if (percent < 15) return palette().urgent
  if (percent < 30) return resolveStatusColor("#db9d4f")   // orange
  return resolveStatusColor("#9ece6a")                     // green
}

// Resolve gauge color mode: per-widget overrides global. "auto" = use global.
function resolveGaugeMode(config, widgetId) {
  if (config && config.widgets && config.widgets[widgetId] && config.widgets[widgetId].gaugeColorMode
      && config.widgets[widgetId].gaugeColorMode !== "auto")
    return config.widgets[widgetId].gaugeColorMode
  if (config && config.global && config.global.gaugeColorMode)
    return config.global.gaugeColorMode
  return "semantic"
}

// Resolve gauge color: semantic (green/yellow/red) or theme accent
function resolveGaugeColor(config, widgetId, percent, accentColor) {
  if (resolveGaugeMode(config, widgetId) === "accent") return accentColor
  return resolveLoadColor(percent)
}

// Resolve battery gauge color: semantic or theme accent
function resolveBatteryGaugeColor(config, widgetId, percent, charging, accentColor) {
  if (resolveGaugeMode(config, widgetId) === "accent") return accentColor
  return resolveBatteryColor(percent, charging)
}

// Resolve temperature gauge color: semantic or theme accent
function resolveTempGaugeColor(config, widgetId, temp, accentColor) {
  if (resolveGaugeMode(config, widgetId) === "accent") return accentColor
  return resolveTempColor(temp)
}
// Text emphasis levels (opacities live in WidgetTokens.js).
// Secondary text: values that support the primary reading (70% opacity)
function resolveSecondaryColor(textColor) {
  return Qt.rgba(textColor.r, textColor.g, textColor.b, lightSurface() ? lightSecondaryAlpha : 0.70)
}

function resolveMutedColor(textColor) {
  return Qt.rgba(textColor.r, textColor.g, textColor.b, lightSurface() ? lightMutedAlpha : 0.60)
}

// Very muted text for secondary info (45% opacity)
function resolveDimColor(textColor) {
  return Qt.rgba(textColor.r, textColor.g, textColor.b, lightSurface() ? lightDimAlpha : 0.45)
}

if (typeof module !== "undefined") {
  module.exports = {
    normalizeHex: normalizeHex,
    hexToColor: hexToColor,
    resolveAccent: resolveAccent,
    resolveTextColor: resolveTextColor,
    resolveCardColor: resolveCardColor,
    resolveBorderColor: resolveBorderColor,
    resolveTrackColor: resolveTrackColor,
    resolveStatusColor: resolveStatusColor,
    resolveTempColor: resolveTempColor,
    resolveTempStatus: resolveTempStatus,
    resolveLoadColor: resolveLoadColor,
    resolveBatteryColor: resolveBatteryColor,
    resolveGaugeColor: resolveGaugeColor,
    resolveBatteryGaugeColor: resolveBatteryGaugeColor,
    resolveTempGaugeColor: resolveTempGaugeColor,
    resolveSecondaryColor: resolveSecondaryColor,
    resolveMutedColor: resolveMutedColor,
    resolveDimColor: resolveDimColor
  }
}
