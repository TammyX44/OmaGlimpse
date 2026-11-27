// Card size limits. Only a floor that keeps a card readable and a ceiling that
// guards against corrupt config: the real maximum is the screen, which the
// resize handles apply. WidgetConfig.js and LayoutProfiles.js repeat these
// values (those libs stay standalone); a test keeps the three in step.
var minCardWidth = 120
var minCardHeight = 56
var maxCardSize = 8192

// Manual cards reflow to their compact floor; Auto retains the full footprint.
function requestedHeight(requested) {
  if (typeof requested !== "number" && typeof requested !== "string") return 0
  var value = Number(requested)
  return !isFinite(value) || value === 0 ? 0 : Math.round(Math.max(minCardHeight, Math.min(maxCardSize, value)))
}
function cardHeight(requested, natural, minimum) {
  var floor = Number(natural)
  floor = isFinite(floor) ? Math.max(0, floor) : 0
  var value = requestedHeight(requested)
  if (value === 0) return floor
  var compactFloor = Number(minimum)
  compactFloor = minimum !== undefined && isFinite(compactFloor) ? Math.max(minCardHeight, compactFloor) : floor
  return Math.max(compactFloor, value)
}


// Content zoom. A card laid out at up to zoomWidth x zoomHeight keeps filling
// its space by growing its own rings and rows. Beyond that the whole layout is
// kept at that virtual size and magnified, so a huge card shows proportionally
// larger content instead of a small one lost in the middle. Zoom is 1 until
// both dimensions are manual and larger than the virtual size; it then grows
// with the smaller ratio, which keeps it continuous while dragging. The
// virtual height is a whole number of pixels, so the zoomed card is exactly the
// requested size.
var zoomWidth = 480
var zoomHeight = 300
var maxZoom = 6
function zoomFor(width, height) {
  var w = Number(width), h = Number(height)
  if (!isFinite(w) || !isFinite(h) || w <= 0 || h <= 0) return 1
  var z = Math.min(w / zoomWidth, h / zoomHeight)
  if (!(z > 1)) return 1
  z = Math.min(maxZoom, z)
  var virtualHeight = Math.max(1, Math.round(h / z))
  return Math.max(1, Math.min(maxZoom, h / virtualHeight))
}

// Best arrangement of `count` equal blocks (a ring with its labels) in a box:
// the number of columns that allows the largest ring. `labels` is the height of
// the text under a ring and `gap` the space between blocks. The ring is clamped
// to [floor, ceiling]; if even the floor does not fit, the arrangement that
// comes closest is returned with fits = false. Ties prefer more columns.
function ringGrid(count, width, height, gap, labels, floor, ceiling) {
  var n = Math.max(1, Math.floor(Number(count)) || 1)
  var w = Math.max(0, Number(width) || 0), h = Math.max(0, Number(height) || 0)
  var g = Math.max(0, Number(gap) || 0), l = Math.max(0, Number(labels) || 0)
  var lo = Math.max(1, Number(floor) || 1)
  var hi = Math.max(lo, Number(ceiling) || lo)
  var best = null
  for (var cols = n; cols >= 1; cols--) {
    var rows = Math.ceil(n / cols)
    var byWidth = (w - (cols - 1) * g) / cols
    // Never pick more columns than the width can hold at the smallest ring.
    if (cols > 1 && byWidth < lo) continue
    var d = Math.min(byWidth, (h - (rows - 1) * g) / rows - l)
    if (!isFinite(d)) d = 0
    if (!best || d > best.raw + 0.5) best = { cols: cols, rows: rows, raw: d }
  }
  return { cols: best.cols, rows: best.rows, diameter: Math.max(lo, Math.min(hi, Math.floor(best.raw))),
    fits: best.raw >= lo,
    // Height the arrangement needs for rings of `floor` size.
    minHeight: best.rows * (lo + l) + (best.rows - 1) * g }
}

// Ring cards grow their rings into extra room a manual size gives them, up to
// twice the configured diameter and never past this many pixels. Beyond that
// the content zoom (see zoomFor) takes over, so big cards keep growing.
var ringGrowth = 2
var ringCeiling = 400
function ringCap(configured) {
  var base = Number(configured)
  base = isFinite(base) ? Math.max(0, base) : 0
  return Math.max(base, Math.min(ringCeiling, base * ringGrowth))
}
// Ring diameter for a card with `room` pixels of width per ring, where
// `autoRoom` is what the Auto width gives each ring. The configured diameter is
// a starting size: a card narrower than Auto keeps min(configured, room), and
// each pixel of room beyond the Auto width adds a pixel to the ring, up to the
// cap. Growing from the Auto size keeps a card continuous with Auto.
function ringDiameter(configured, room, autoRoom, floor) {
  var base = Number(configured)
  base = isFinite(base) ? base : 0
  var space = Number(room)
  space = isFinite(space) ? space : 0
  var auto = Number(autoRoom)
  auto = isFinite(auto) ? auto : space
  var minimum = floor === undefined ? 40 : Number(floor)
  var start = Math.max(minimum, Math.min(base, space))
  var extra = Math.max(0, space - Math.max(auto, base))
  return Math.max(start, Math.min(ringCap(base), start + extra))
}

if (typeof module !== "undefined") {
  module.exports = { cardHeight: cardHeight, requestedHeight: requestedHeight, ringCap: ringCap,
    ringDiameter: ringDiameter, ringGrowth: ringGrowth, ringCeiling: ringCeiling,
    minCardWidth: minCardWidth, minCardHeight: minCardHeight, maxCardSize: maxCardSize,
    zoomFor: zoomFor, ringGrid: ringGrid, zoomWidth: zoomWidth, zoomHeight: zoomHeight, maxZoom: maxZoom }
}
