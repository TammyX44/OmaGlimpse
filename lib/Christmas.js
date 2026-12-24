// When the Christmas decorations show, and how the garland fits a card.
// Pure functions: ChristmasTrim.qml draws, the tests check these directly.

var MODES = ["auto", "on", "off"]
var DEFAULT_MODE = "auto"

// Artwork is drawn for a card this wide and stored at two pixels per unit.
// ART_LEFT/ART_TOP is where the card's top-left corner sits inside the image.
var ART_WIDTH = 780
var ART_HEIGHT = 110
var ART_LEFT = 30
var ART_TOP = 36
var ART_CARD = 720
var END_WIDTH = 110
// A plain length of garland with a soft left edge, for cards wider than the
// artwork. Each one starts this far after the last.
var MORE_WIDTH = 620
var MORE_STEP = 570
var MORE_START = 640
// The garland rests on the card's edge rather than over its first line.
var LIFT = 7

function normalizeMode(value) {
  return MODES.indexOf(String(value)) !== -1 ? String(value) : DEFAULT_MODE
}

// 1 December to 6 January, in local time.
function inSeason(date) {
  if (!date || typeof date.getMonth !== "function" || !isFinite(date.getTime())) return false
  var month = date.getMonth()
  return month === 11 || (month === 0 && date.getDate() <= 6)
}

function isActive(mode, date) {
  var m = normalizeMode(mode)
  return m === "on" || (m === "auto" && inSeason(date))
}

// Cards whose title starts at the left wear their ornament on the right.
function mirrored(widgetId) {
  return widgetId === "topProcesses" || widgetId === "diskUsage"
}

function garlandName(widgetId) {
  var known = ["systemMonitor", "networkSpeed", "media", "topProcesses", "temperature", "diskUsage", "battery"]
  return known.indexOf(widgetId) !== -1 ? "garland-" + widgetId + ".png" : ""
}

// Shared pieces come in the two snow depths the long garlands use.
function pieceName(piece, widgetId) {
  if (!garlandName(widgetId)) return ""
  return "garland-" + piece + (["systemMonitor", "networkSpeed", "media"].indexOf(widgetId) !== -1
    ? "-thick.png" : "-thin.png")
}

// Moves the ornament out over the corner, away from the first reading.
function nudge(widgetId) {
  if (widgetId === "temperature") return { x: 14, y: 3 }
  return { x: mirrored(widgetId) ? 12 : 6, y: 0 }
}

// Narrow or short cards get a smaller garland.
function garlandScale(cardWidth, cardHeight) {
  var w = Number(cardWidth), h = Number(cardHeight)
  if (!isFinite(w) || w <= 0 || !isFinite(h) || h <= 0) return 0
  return Math.max(0.4, Math.min(1, w / 230, h / 140))
}

// The parts of a card its decoration reaches, in card pixels: the strip of fir
// along the top edge and the ornament in the corner. The size sweep keeps every
// text clear of both.
function coveredAreas(widgetId, cardWidth, cardHeight) {
  var s = garlandScale(cardWidth, cardHeight)
  if (!s || !garlandName(widgetId)) return []
  var out = nudge(widgetId)
  var ornament = (33 - out.x) * s
  return [
    { x: 0, y: 0, w: Number(cardWidth), h: 10 * s },
    { x: mirrored(widgetId) ? Number(cardWidth) - ornament : 0, y: 0, w: ornament, h: (26 - out.y) * s }
  ]
}

// The winter scene needs room for its trees on both sides of the text.
function sceneFits(cardWidth, cardHeight) {
  return Number(cardWidth) >= 290 && Number(cardHeight) >= 130
}

// Everything the component needs, in card pixels. `cut` is where the long
// garland stops; the end piece starts END_WIDTH before the far edge.
function garlandLayout(widgetId, cardWidth, cardHeight) {
  var s = garlandScale(cardWidth, cardHeight)
  var full = s > 0 ? Number(cardWidth) + 2 * ART_LEFT * s : 0
  var endX = full - END_WIDTH * s
  var out = nudge(widgetId)
  // The end piece is opaque from a quarter of its width on.
  var cut = Math.max(0, endX + 28 * s)
  var more = []
  for (var x = MORE_START * s; s > 0 && x + 30 * s < cut && more.length < 32; x += MORE_STEP * s) more.push(x)
  return {
    scale: s,
    x: -ART_LEFT * s,
    y: -(ART_TOP + LIFT) * s,
    ornamentX: -out.x * s,
    ornamentY: -out.y * s,
    more: more,
    width: Math.max(0, full),
    height: ART_HEIGHT * s,
    endX: endX,
    cut: cut
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    MODES: MODES,
    DEFAULT_MODE: DEFAULT_MODE,
    ART_LEFT: ART_LEFT,
    ART_CARD: ART_CARD,
    normalizeMode: normalizeMode,
    inSeason: inSeason,
    isActive: isActive,
    mirrored: mirrored,
    garlandName: garlandName,
    pieceName: pieceName,
    garlandScale: garlandScale,
    coveredAreas: coveredAreas,
    sceneFits: sceneFits,
    garlandLayout: garlandLayout
  }
}
