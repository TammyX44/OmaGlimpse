// Pure liquid-glass math. The fragment shader in
// components/shaders/liquid.frag copies these constants and the SDF,
// smoothstep and finite-difference normal. QML passes the results that
// depend on strength and theme in as uniforms so the two cannot drift
// on those values. No theme colours live here.

var BAND_MIN = 12
var BAND_MAX = 20
var BAND_REF = 280
var DEPTH_BASE = 6
var DEPTH_SPAN = 20
var CHROMA_MIN = 0.5
var CHROMA_SPAN = 1.0
var HIGHLIGHT_BASE = 0.35
var HIGHLIGHT_SPAN = 0.65
var SAT_MIN = 0.05
var SAT_SPAN = 0.05
var SPECULAR_GAIN_DARK = 16
var SPECULAR_GAIN_LIGHT = 8
// Light interiors stay a clear cool lift of the wallpaper. These match the
// lightTheme branch in components/shaders/liquid.frag. The dark branch does
// not read them, so dark Liquid stays pixel-identical.
var LIGHT_LIFT = 0.055
var LIGHT_COOL_MIX = 0.30
var LIGHT_SAT_SCALE = 0.35
var LIGHT_LIFT_RIM = 0.45
var COUNTER_SCALE = 0.55
var LIGHT_X = -0.55
var LIGHT_Y = -0.83
var COUNTER_X = 0.48
var COUNTER_Y = 0.88
var RIM_PX = 1.8
var CONTOUR_INNER = 1.1
var CONTOUR_OUTER = 3.3

var STILL_EXTENSIONS = [".png", ".jpg", ".jpeg", ".webp", ".bmp", ".gif"]
var VIDEO_EXTENSIONS = [".mp4", ".m4v", ".mov", ".webm", ".mkv", ".avi"]

function clamp(value, fallback, minimum, maximum) {
  var n = Number(value)
  if (!isFinite(n)) return fallback
  return Math.max(minimum, Math.min(maximum, n))
}

function unitStrength(value) {
  return clamp(value, 55, 0, 100) / 100
}

function clampedRadius(width, height, radius) {
  var limit = Math.min(Math.max(width, 0), Math.max(height, 0)) / 2
  return Math.max(0, Math.min(Number(radius) || 0, limit))
}

// Rounded-rectangle signed distance. Negative inside, zero on the outline,
// positive outside. `x` and `y` are pixels from the card's top-left.
function roundedRectSdf(x, y, width, height, radius) {
  var r = clampedRadius(width, height, radius)
  var dx = Math.abs(x - width / 2) - (width / 2 - r)
  var dy = Math.abs(y - height / 2) - (height / 2 - r)
  var ax = Math.max(dx, 0)
  var ay = Math.max(dy, 0)
  return Math.sqrt(ax * ax + ay * ay) + Math.min(Math.max(dx, dy), 0) - r
}

function sdfNormal(x, y, width, height, radius) {
  var e = 1
  var gx = roundedRectSdf(x + e, y, width, height, radius) - roundedRectSdf(x - e, y, width, height, radius)
  var gy = roundedRectSdf(x, y + e, width, height, radius) - roundedRectSdf(x, y - e, width, height, radius)
  var len = Math.sqrt(gx * gx + gy * gy)
  if (len < 1e-6) return { x: 0, y: 0 }
  return { x: gx / len, y: gy / len }
}

// Edge band in pixels. Grows from 12 toward 20 as the card gets larger, and
// never exceeds a quarter of the shorter side.
function bandWidth(width, height) {
  var shortSide = Math.min(Math.max(width, 1), Math.max(height, 1))
  var t = clamp((shortSide - 48) / (BAND_REF - 48), 0, 0, 1)
  var band = BAND_MIN + (BAND_MAX - BAND_MIN) * t
  return Math.min(band, shortSide * 0.25)
}

function smoothstep(t) {
  var x = clamp(t, 0, 0, 1)
  return x * x * (3 - 2 * x)
}

// 1 on the outline, 0 once `dist` (pixels inside the outline) reaches the band.
function lensWeight(dist, band) {
  if (!(band > 0) || !(dist > 0)) return 0
  if (dist >= band) return 0
  return 1 - smoothstep(dist / band)
}

function refractionDepth(strength) {
  return DEPTH_BASE + DEPTH_SPAN * unitStrength(strength)
}

function chromaPx(strength) {
  return CHROMA_MIN + CHROMA_SPAN * unitStrength(strength)
}

function highlightAmount(strength) {
  return HIGHLIGHT_BASE + HIGHLIGHT_SPAN * unitStrength(strength)
}

function saturationBoost(strength) {
  return SAT_MIN + SAT_SPAN * unitStrength(strength)
}

function specularGain(lightTheme) {
  return lightTheme ? SPECULAR_GAIN_LIGHT : SPECULAR_GAIN_DARK
}

// Cool-white lift derived from the theme background. Mostly white, so the
// glass stays bright; the theme hue keeps it from going sterile.
function lightLiftColor(tint) {
  var mix = LIGHT_COOL_MIX
  return {
    r: 1 * (1 - mix) + tint.r * mix,
    g: 1 * (1 - mix) + tint.g * mix,
    b: 1 * (1 - mix) + tint.b * mix
  }
}

// Interior treatment for a light theme. Saturation preserves luminance, and
// the lift is additive, so the result is never darker than the wallpaper.
// `weight` is the lens band (0 in the flat interior).
function lightInterior(rgb, tint, weight, satBoost) {
  var luma = 0.2126 * rgb.r + 0.7152 * rgb.g + 0.0722 * rgb.b
  var sat = 1 + (satBoost || 0) * LIGHT_SAT_SCALE
  var out = {
    r: luma * (1 - sat) + rgb.r * sat,
    g: luma * (1 - sat) + rgb.g * sat,
    b: luma * (1 - sat) + rgb.b * sat
  }
  var lift = lightLiftColor(tint)
  var amount = LIGHT_LIFT * (1 - LIGHT_LIFT_RIM * (weight || 0))
  out.r = Math.min(1, out.r + lift.r * amount)
  out.g = Math.min(1, out.g + lift.g * amount)
  out.b = Math.min(1, out.b + lift.b * amount)
  var lifted = luma + (0.2126 * lift.r + 0.7152 * lift.g + 0.0722 * lift.b) * amount
  return { rgb: out, sourceLuma: luma, liftedLuma: lifted }
}

// Displacement of the backdrop sample, in card pixels, along the inward
// normal. The interior (past the band) is exactly zero so text stays put.
function displacement(x, y, width, height, radius, strength) {
  var sd = roundedRectSdf(x, y, width, height, radius)
  var dist = sd < 0 ? -sd : 0
  var band = bandWidth(width, height)
  var weight = sd <= 0 ? lensWeight(dist, band) : 0
  var n = sdfNormal(x, y, width, height, radius)
  var shift = refractionDepth(strength) * weight
  return {
    dx: weight === 0 ? 0 : -n.x * shift,
    dy: weight === 0 ? 0 : -n.y * shift,
    weight: weight,
    chroma: chromaPx(strength) * weight,
    nx: n.x,
    ny: n.y,
    dist: dist,
    sd: sd,
    band: band
  }
}

function specular(nx, ny, dist, strength) {
  var amount = highlightAmount(strength)
  var fresnel = dist > 0 ? Math.pow(Math.max(0, 1 - dist / RIM_PX), 2) : 0
  var llen = Math.sqrt(LIGHT_X * LIGHT_X + LIGHT_Y * LIGHT_Y)
  var clen = Math.sqrt(COUNTER_X * COUNTER_X + COUNTER_Y * COUNTER_Y)
  var ndl = nx * (LIGHT_X / llen) + ny * (LIGHT_Y / llen)
  var ndc = nx * (COUNTER_X / clen) + ny * (COUNTER_Y / clen)
  var facing = Math.pow(Math.max(0, ndl), 2)
  var counterFacing = Math.pow(Math.max(0, ndc), 2)
  var rim = fresnel * (0.25 + 0.75 * facing) * amount
  var counter = fresnel * counterFacing * amount * COUNTER_SCALE
  var contour = 0
  if (dist > CONTOUR_INNER && dist < CONTOUR_OUTER) {
    var u = (dist - CONTOUR_INNER) / (CONTOUR_OUTER - CONTOUR_INNER)
    contour = Math.sin(Math.max(0, Math.min(1, u)) * Math.PI) * amount
  }
  return { rim: rim, counter: counter, contour: contour, fresnel: fresnel }
}

// Image.PreserveAspectCrop, the fill mode the Omarchy background uses.
// Returns the view-space rectangle the image occupies (it overflows the view
// equally on the cropped axis) and a mapper from view pixels to image uv.
function coverMapping(imageW, imageH, viewW, viewH) {
  var iw = Math.max(1, imageW)
  var ih = Math.max(1, imageH)
  var vw = Math.max(1, viewW)
  var vh = Math.max(1, viewH)
  var scale = Math.max(vw / iw, vh / ih)
  var drawnW = iw * scale
  var drawnH = ih * scale
  return {
    scale: scale,
    offsetX: (vw - drawnW) / 2,
    offsetY: (vh - drawnH) / 2,
    drawnW: drawnW,
    drawnH: drawnH
  }
}

function coverUv(viewX, viewY, imageW, imageH, viewW, viewH) {
  var m = coverMapping(imageW, imageH, viewW, viewH)
  return {
    u: (viewX - m.offsetX) / m.scale / Math.max(1, imageW),
    v: (viewY - m.offsetY) / m.scale / Math.max(1, imageH)
  }
}

function extensionOf(path) {
  var base = String(path || "").split("?")[0].split("#")[0].split("/").pop()
  var dot = base.lastIndexOf(".")
  return dot < 0 ? "" : base.slice(dot).toLowerCase()
}

function isVideoPath(path) {
  return VIDEO_EXTENSIONS.indexOf(extensionOf(path)) !== -1
}

function isStillImagePath(path) {
  if (!path || isVideoPath(path)) return false
  return STILL_EXTENSIONS.indexOf(extensionOf(path)) !== -1
}

// file:// URL with each segment encoded, matching Commons.Util.fileUrl.
function fileUrl(path) {
  if (!path) return ""
  return "file://" + String(path).split("/").map(function(seg) {
    return encodeURIComponent(seg)
  }).join("/")
}

if (typeof module !== "undefined") module.exports = {
  BAND_MIN: BAND_MIN,
  BAND_MAX: BAND_MAX,
  DEPTH_BASE: DEPTH_BASE,
  DEPTH_SPAN: DEPTH_SPAN,
  CHROMA_MIN: CHROMA_MIN,
  CHROMA_SPAN: CHROMA_SPAN,
  SPECULAR_GAIN_DARK: SPECULAR_GAIN_DARK,
  SPECULAR_GAIN_LIGHT: SPECULAR_GAIN_LIGHT,
  LIGHT_LIFT: LIGHT_LIFT,
  LIGHT_COOL_MIX: LIGHT_COOL_MIX,
  LIGHT_SAT_SCALE: LIGHT_SAT_SCALE,
  LIGHT_LIFT_RIM: LIGHT_LIFT_RIM,
  lightLiftColor: lightLiftColor,
  lightInterior: lightInterior,
  COUNTER_SCALE: COUNTER_SCALE,
  LIGHT_X: LIGHT_X,
  LIGHT_Y: LIGHT_Y,
  COUNTER_X: COUNTER_X,
  COUNTER_Y: COUNTER_Y,
  RIM_PX: RIM_PX,
  CONTOUR_INNER: CONTOUR_INNER,
  CONTOUR_OUTER: CONTOUR_OUTER,
  unitStrength: unitStrength,
  clampedRadius: clampedRadius,
  roundedRectSdf: roundedRectSdf,
  sdfNormal: sdfNormal,
  bandWidth: bandWidth,
  lensWeight: lensWeight,
  refractionDepth: refractionDepth,
  chromaPx: chromaPx,
  highlightAmount: highlightAmount,
  saturationBoost: saturationBoost,
  specularGain: specularGain,
  displacement: displacement,
  specular: specular,
  coverMapping: coverMapping,
  coverUv: coverUv,
  isVideoPath: isVideoPath,
  isStillImagePath: isStillImagePath,
  fileUrl: fileUrl
}
