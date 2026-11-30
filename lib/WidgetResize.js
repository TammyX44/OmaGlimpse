// Pure geometry for resizing a card by one of its eight handles.
//
// Handles are named by the edges they move: "n", "s", "e", "w" and the corners
// "ne", "nw", "se", "sw". A left or top handle keeps the opposite edge fixed,
// so the card also moves. The result is clamped to the card's size limits and
// the usable screen area, then snapped to a step or to a neighbour's size.
// Snapping is a soft assist (options.snap = false turns it off). A card may
// overlap its neighbours while it is dragged; set options.blockNeighbours to
// hold it back at the next card instead.
//
// The default limits are only a safety net. Callers pass screen-derived limits;
// the ceiling just keeps a corrupt value from asking for an absurd card.

var MIN_WIDTH = 120
var MIN_HEIGHT = 56
var MAX_SIZE = 8192
var DEFAULT_LIMITS = { minWidth: MIN_WIDTH, maxWidth: MAX_SIZE, minHeight: MIN_HEIGHT, maxHeight: MAX_SIZE }
var DEFAULT_OPTIONS = { snap: true, snapNeighbours: true, step: 10, snapDistance: 8, gap: 0, blockNeighbours: false,
  hysteresis: 3 }

function finite(value, fallback) {
  if (typeof value !== "number" && typeof value !== "string") return fallback
  if (value === "") return fallback
  var n = Number(value)
  return isFinite(n) ? n : fallback
}

function handleEdges(handle) {
  var h = String(handle === undefined || handle === null ? "" : handle)
  if (!/^(n|s)?(e|w)?$/.test(h)) h = ""
  return { north: h.indexOf("n") !== -1, south: h.indexOf("s") !== -1,
    east: h.indexOf("e") !== -1, west: h.indexOf("w") !== -1 }
}

function overlaps(a, b, gap) {
  return !(a.x + a.width + gap <= b.x || b.x + b.width + gap <= a.x
    || a.y + a.height + gap <= b.y || b.y + b.height + gap <= a.y)
}

function normaliseLimits(limits) {
  var l = limits || {}
  var out = {
    minWidth: Math.max(1, finite(l.minWidth, DEFAULT_LIMITS.minWidth)),
    maxWidth: finite(l.maxWidth, DEFAULT_LIMITS.maxWidth),
    minHeight: Math.max(1, finite(l.minHeight, DEFAULT_LIMITS.minHeight)),
    maxHeight: finite(l.maxHeight, DEFAULT_LIMITS.maxHeight),
    bounds: null
  }
  out.maxWidth = Math.max(out.minWidth, out.maxWidth)
  out.maxHeight = Math.max(out.minHeight, out.maxHeight)
  var b = l.bounds
  if (b && isFinite(Number(b.left)) && isFinite(Number(b.right))
      && isFinite(Number(b.top)) && isFinite(Number(b.bottom)))
    out.bounds = { left: Number(b.left), top: Number(b.top), right: Number(b.right), bottom: Number(b.bottom) }
  return out
}

function normaliseOptions(options) {
  var o = options || {}
  return {
    snap: o.snap !== false,
    snapNeighbours: o.snapNeighbours !== false,
    step: Math.max(1, finite(o.step, DEFAULT_OPTIONS.step)),
    snapDistance: Math.max(0, finite(o.snapDistance, DEFAULT_OPTIONS.snapDistance)),
    gap: Math.max(0, finite(o.gap, DEFAULT_OPTIONS.gap)),
    blockNeighbours: o.blockNeighbours === true,
    hysteresis: Math.max(0, finite(o.hysteresis, DEFAULT_OPTIONS.hysteresis)),
    previous: o.previous && typeof o.previous === "object" ? o.previous : null
  }
}

// Size on one axis. `sizes` are the neighbours' sizes on that axis. `prev`
// is the size this axis had at the previous pointer step (or undefined).
//
// Snapping is sticky: a neighbour match holds until the pointer is
// `hysteresis` px beyond its capture distance, and a grid step changes only
// once the pointer is `hysteresis` px past the midpoint. Pointer jitter at a
// boundary therefore cannot flip the size (or the card's layout tier) back and
// forth. The result depends only on the pointer and the previous size, so
// what is previewed is exactly what is saved.
function axisSize(raw, lo, hi, sizes, opts, prev, prevMatchId) {
  var size = raw, match = null
  var hasPrev = typeof prev === "number" && isFinite(prev)
  if (opts.snap) {
    if (opts.snapNeighbours) {
      var best = Infinity
      for (var i = 0; i < sizes.length; i++) {
        var s = sizes[i]
        var d = Math.abs(raw - s.size)
        // The neighbour matched last step keeps a wider capture distance.
        var reach = opts.snapDistance + (hasPrev && prevMatchId && s.id === prevMatchId ? opts.hysteresis : 0)
        if (s.size >= lo && s.size <= hi && d <= reach && d < best) { best = d; match = s }
      }
    }
    if (match) size = match.size
    else {
      size = Math.round(raw / opts.step) * opts.step
      if (hasPrev && size !== prev && Math.abs(prev / opts.step - Math.round(prev / opts.step)) < 1e-9
          && Math.abs(raw - prev) < opts.step / 2 + opts.hysteresis) size = prev
    }
  }
  size = Math.max(lo, Math.min(hi, size))
  return { size: size, match: match, atMin: size <= lo, atMax: size >= hi }
}

function resize(startRect, handle, delta, limits, neighbours, options) {
  var s = startRect || {}
  var sx = finite(s.x, 0), sy = finite(s.y, 0)
  var sw = Math.max(0, finite(s.width, 0)), sh = Math.max(0, finite(s.height, 0))
  var d = delta || {}
  var dx = finite(d.x, 0), dy = finite(d.y, 0)
  var lim = normaliseLimits(limits), opts = normaliseOptions(options)
  var edges = handleEdges(handle)
  var touchW = edges.east || edges.west, touchH = edges.north || edges.south
  var right = sx + sw, bottom = sy + sh
  var list = Array.isArray(neighbours) ? neighbours.filter(function(o) {
    return o && isFinite(Number(o.x)) && isFinite(Number(o.y)) && isFinite(Number(o.width)) && isFinite(Number(o.height))
  }).map(function(o) {
    return { widgetId: o.widgetId, x: Number(o.x), y: Number(o.y), width: Number(o.width), height: Number(o.height) }
  }) : []

  var w = sw, h = sh
  var result = { x: Math.round(sx), y: Math.round(sy), width: Math.round(sw), height: Math.round(sh),
    atMinWidth: false, atMaxWidth: false, atMinHeight: false, atMaxHeight: false,
    blockedWidth: false, blockedHeight: false, snappedWidthTo: "", snappedHeightTo: "",
    touchedWidth: touchW, touchedHeight: touchH }

  var wMatch = null, hMatch = null
  if (touchW) {
    var availW = lim.bounds ? (edges.east ? lim.bounds.right - sx : right - lim.bounds.left) : Infinity
    var hiW = Math.max(lim.minWidth, Math.min(lim.maxWidth, availW))
    var rawW = edges.east ? sw + dx : sw - dx
    var pw = opts.previous && opts.previous.touchedWidth ? Number(opts.previous.width) : undefined
    var aw = axisSize(rawW, lim.minWidth, hiW, list.map(function(o) { return { size: o.width, id: o.widgetId } }), opts,
      pw, opts.previous ? opts.previous.snappedWidthTo : "")
    w = aw.size; wMatch = aw.match
    result.atMinWidth = aw.atMin; result.atMaxWidth = aw.atMax
  }
  if (touchH) {
    var availH = lim.bounds ? (edges.south ? lim.bounds.bottom - sy : bottom - lim.bounds.top) : Infinity
    var hiH = Math.max(lim.minHeight, Math.min(lim.maxHeight, availH))
    var rawH = edges.south ? sh + dy : sh - dy
    var ph = opts.previous && opts.previous.touchedHeight ? Number(opts.previous.height) : undefined
    var ah = axisSize(rawH, lim.minHeight, hiH, list.map(function(o) { return { size: o.height, id: o.widgetId } }), opts,
      ph, opts.previous ? opts.previous.snappedHeightTo : "")
    h = ah.size; hMatch = ah.match
    result.atMinHeight = ah.atMin; result.atMaxHeight = ah.atMax
  }

  var cur = { x: edges.west ? right - w : sx, y: edges.north ? bottom - h : sy, width: w, height: h }

  // Optional (blockNeighbours): never grow into a card the start rectangle was
  // already clear of. Cards the start rectangle overlapped are ignored, so a
  // layout that already overlaps can still be resized.
  var start = { x: sx, y: sy, width: sw, height: sh }
  var others = opts.blockNeighbours ? list.filter(function(o) { return !overlaps(start, o, opts.gap) }) : []
  for (var pass = 0; pass <= others.length; pass++) {
    var changed = false
    for (var i = 0; i < others.length; i++) {
      var o = others[i]
      if (!overlaps(cur, o, opts.gap)) continue
      var fixes = []
      var curRight = cur.x + cur.width, curBottom = cur.y + cur.height
      if (edges.east && o.x - opts.gap >= right)
        fixes.push({ x: cur.x, y: cur.y, width: o.x - opts.gap - cur.x, height: cur.height, axis: "w" })
      if (edges.west && o.x + o.width + opts.gap <= sx)
        fixes.push({ x: o.x + o.width + opts.gap, y: cur.y, width: curRight - (o.x + o.width + opts.gap), height: cur.height, axis: "w" })
      if (edges.south && o.y - opts.gap >= bottom)
        fixes.push({ x: cur.x, y: cur.y, width: cur.width, height: o.y - opts.gap - cur.y, axis: "h" })
      if (edges.north && o.y + o.height + opts.gap <= sy)
        fixes.push({ x: cur.x, y: o.y + o.height + opts.gap, width: cur.width, height: curBottom - (o.y + o.height + opts.gap), axis: "h" })
      if (!fixes.length) continue
      var pick = fixes[0]
      for (var f = 1; f < fixes.length; f++)
        if (fixes[f].width * fixes[f].height > pick.width * pick.height) pick = fixes[f]
      cur = { x: pick.x, y: pick.y, width: pick.width, height: pick.height }
      if (pick.axis === "w") { result.blockedWidth = true; wMatch = null; result.atMinWidth = false; result.atMaxWidth = false }
      else { result.blockedHeight = true; hMatch = null; result.atMinHeight = false; result.atMaxHeight = false }
      changed = true
    }
    if (!changed) break
  }

  // Whole pixels. A neighbour-limited size rounds down so it cannot intrude.
  var fw = result.blockedWidth ? Math.floor(cur.width) : Math.round(cur.width)
  var fh = result.blockedHeight ? Math.floor(cur.height) : Math.round(cur.height)
  if (touchW) { result.width = fw; result.x = edges.west ? Math.round(right - fw) : Math.round(sx) }
  if (touchH) { result.height = fh; result.y = edges.north ? Math.round(bottom - fh) : Math.round(sy) }
  if (wMatch && result.width === Math.round(wMatch.size)) result.snappedWidthTo = wMatch.id || ""
  if (hMatch && result.height === Math.round(hMatch.size)) result.snappedHeightTo = hMatch.id || ""
  return result
}

// Short text for the badge when a limit is in play, or "" when none is.
function limitLabel(result) {
  if (!result) return ""
  var minW = result.touchedWidth && result.atMinWidth, maxW = result.touchedWidth && result.atMaxWidth
  var minH = result.touchedHeight && result.atMinHeight, maxH = result.touchedHeight && result.atMaxHeight
  var parts = []
  if (minW && minH) parts.push("Minimum size")
  else if (maxW && maxH) parts.push("Maximum size")
  else {
    if (minW) parts.push("Minimum width")
    if (maxW) parts.push("Maximum width")
    if (minH) parts.push("Minimum height")
    if (maxH) parts.push("Maximum height")
  }
  if ((result.blockedWidth && result.touchedWidth) || (result.blockedHeight && result.touchedHeight)) parts.push("Next card")
  return parts.join(" · ")
}

if (typeof module !== "undefined") module.exports = {
  resize: resize, limitLabel: limitLabel, handleEdges: handleEdges,
  DEFAULT_LIMITS: DEFAULT_LIMITS, DEFAULT_OPTIONS: DEFAULT_OPTIONS,
  MIN_WIDTH: MIN_WIDTH, MIN_HEIGHT: MIN_HEIGHT, MAX_SIZE: MAX_SIZE
}
