// How a card responds to its size. Pure functions shared by Widgets.qml, the
// widgets and the tests. See README "How cards respond to size".
//
// Two mechanisms make one continuous result:
//  1. Content scale. Each card has a design size (its Auto size). A card larger
//     than that in both directions is laid out at a virtual size and drawn
//     `scale` times larger, so it fills the space with proportionally larger,
//     still crisp content. The scale is continuous and is 1 at and below the
//     design size.
//  2. Tiers. Inside its (virtual) box a card picks the richest arrangement that
//     fits, purely from the box size, so what a drag previews is exactly what
//     is saved and restored.

// Smallest text a card may show on screen, in pixels.
var minFont = 9
var maxScale = 8

// Auto sizes with default settings (see tests/resize-tier.test.cjs).
var designSizes = {
  systemMonitor: { width: 402, height: 228 },
  battery: { width: 260, height: 207 },
  media: { width: 340, height: 180 },
  topProcesses: { width: 300, height: 340 },
  networkSpeed: { width: 300, height: 257 },
  diskUsage: { width: 300, height: 209 },
  temperature: { width: 240, height: 158 }
}

function num(value, fallback) {
  var n = Number(value)
  return isFinite(n) ? n : fallback
}
function clamp(value, lo, hi) { return Math.max(lo, Math.min(hi, value)) }

// { scale, width, height }: the virtual size the widget lays out at. Only a
// card with both sizes set can scale (Auto cards keep their natural size).
// The virtual height is a whole number of pixels so the scaled card is
// exactly the requested height.
function contentScale(widgetId, width, height) {
  var w = num(width, 0), h = num(height, 0)
  var design = designSizes[widgetId]
  if (!design || w <= 0 || h <= 0) return { scale: 1, width: w, height: h }
  var z = Math.min(w / design.width, h / design.height)
  if (!(z > 1)) return { scale: 1, width: w, height: h }
  z = Math.min(maxScale, z)
  var vh = Math.max(1, Math.round(h / z))
  z = clamp(h / vh, 1, maxScale)
  return { scale: z, width: w / z, height: h / z }
}

// Card padding along one axis of a (virtual) box: 6 px on a 56-px strip,
// the classic 16-20 on roomy cards, never more. Each side depends only on its
// own axis and grows slower than the card, so the inner box never shrinks
// while the card grows.
function padX(width, maxPad) { return clamp(num(width, 0) * 0.06, 6, maxPad === undefined ? 20 : maxPad) }
function padY(height, maxPad) { return clamp(num(height, 0) * 0.07, 6, maxPad === undefined ? 20 : maxPad) }

// A theme border spec with its widths divided by the content scale, so the
// border stays the theme's width on screen however large the card is drawn.
function scaledBorder(spec, scale) {
  var s = num(scale, 1)
  if (!spec || !(s > 1)) return spec
  var out = {}
  for (var key in spec) out[key] = spec[key]
  var w = spec.widths
  if (typeof w === "number") out.widths = w / s
  else if (w && typeof w === "object") {
    out.widths = {}
    for (var side in w) out.widths[side] = typeof w[side] === "number" ? w[side] / s : w[side]
  }
  return out
}

// Text size that follows a growing element: `k` is the element's growth.
function fluidFont(base, k) { return Math.max(minFont, Math.round(num(base, 10) * Math.max(1, num(k, 1)) * 2) / 2) }

// ---------------------------------------------------------------------------
// Ring cards (System Monitor, Network Speed): pick how n rings and their labels
// fill a box. Labels grow with the ring: k = max(1, d / refDiameter).
//
//   grid  – rings in cols x rows, labels under each ring (+ optional trend)
//   strip – rings in cols x rows, labels beside each ring (+ optional trend)
//   text  – no ring would be big enough: one "LABEL value" line per metric
//
// spec: { n, width, height, gap,
//         below: { label, trend, min }   label block / trend height under a ring at k = 1;
//                                        min = tallest label block of any ring (GPU)
//         right: { label, lines, trend } label column width, label height, trend width factor
//         trend: bool,                   trends are wanted
//         minGrid, minStrip, refDiameter }
// Returns { mode, cols, rows, d, k, trend, blockWidth, blockHeight }.
function ringK(d, ref) { return Math.max(1, d / ref) }

// Largest whole-pixel diameter in [1, hi] for which `feasible` holds
// (feasible must be monotone: true up to some size, false above it).
function fitDiameter(feasible, hi) {
  var top = Math.floor(hi)
  if (!(top >= 1) || !feasible(1)) return 0
  var lo = 1
  while (lo < top) {
    var mid = Math.ceil((lo + top) / 2)
    if (feasible(mid)) lo = mid; else top = mid - 1
  }
  return lo
}

function ringPack(spec) {
  var s = spec || {}
  var n = Math.max(1, Math.floor(num(s.n, 1)))
  var W = Math.max(0, num(s.width, 0)), H = Math.max(0, num(s.height, 0))
  var g = Math.max(0, num(s.gap, 8))
  var ref = Math.max(1, num(s.refDiameter, 100))
  var below = s.below || {}, right = s.right || {}
  var Lb = num(below.label, 38), Tb = num(below.trend, 32), Lmin = num(below.min, 0)
  // Compact labels: only the name line under CPU/RAM, the short GPU block.
  var Lbc = num(below.compactLabel, Lb), Lminc = num(below.compactMin, Lmin)
  var Lw = num(right.label, 76), Lh = num(right.lines, 30), Tw = num(right.trend, 1.6)
  var minGrid = num(s.minGrid, 36), minStrip = num(s.minStrip, 26)
  var wantTrend = !!s.trend
  // Optional cap (Auto cards keep the configured ring).
  var maxD = num(s.maxDiameter, Infinity)

  // Largest ring wins (ties prefer labels under the
  // ring, compared in whole pixels). Every option's ring grows with the box, so the chosen ring never
  // shrinks while the card grows. A trend never costs ring size: it is shown
  // only in room the rings leave over.
  var best = null
  function consider(c) {
    if (!best || c.d > best.d || (c.d === best.d && c.rank < best.rank)) best = c
  }
  for (var cols = n; cols >= 1; cols--) {
    var rows = Math.ceil(n / cols)
    var gridOk = function(d) {
      var bh = d + ringK(d, ref) * Math.max(Lmin, Lb)
      return cols * d + (cols - 1) * g <= W + 0.01 && rows * bh + (rows - 1) * g <= H + 0.01
    }
    var compactOk = function(d) {
      var bh = d + ringK(d, ref) * Math.max(Lminc, Lbc)
      return cols * d + (cols - 1) * g <= W + 0.01 && rows * bh + (rows - 1) * g <= H + 0.01
    }
    var stripOk = function(d) {
      var bw = d + ringK(d, ref) * (8 + Lw)
      return cols * bw + (cols - 1) * g <= W + 0.01 && rows * d + (rows - 1) * g <= H + 0.01
    }
    var dg = fitDiameter(gridOk, Math.min(W, H, maxD))
    var ds = fitDiameter(stripOk, Math.min(W, H, maxD))
    var dc = fitDiameter(compactOk, Math.min(W, H, maxD * 1.12))
    // Compact labels only when they buy a clearly bigger ring: the ring is
    // max(full, compact / 1.12), so full labels stay while the difference would
    // hardly show, and the ring stays continuous and never shrinks as the card
    // grows (both terms only grow).
    var dcc = Math.floor(dc / 1.12)
    if (dcc > dg && dcc >= minGrid) consider({ mode: "grid", cols: cols, rows: rows, d: dcc, rank: 1, compact: true })
    else if (dg >= minGrid) consider({ mode: "grid", cols: cols, rows: rows, d: dg, rank: 0, compact: false })
    // Beside a ring its label lines must fit the ring height.
    if (ds >= minStrip && Lh * ringK(ds, ref) <= ds + 0.01) consider({ mode: "strip", cols: cols, rows: rows, d: ds, rank: 2, compact: false })
  }
  if (best) {
    var d0 = Math.floor(best.d), k0 = ringK(d0, ref)
    if (best.mode === "grid") {
      var rowRoom = (H - (best.rows - 1) * g) / best.rows - d0
      best.trend = wantTrend && rowRoom >= k0 * ((best.compact ? Lbc : Lb) + Tb) - 0.01
    } else {
      var colRoom = (W - (best.cols - 1) * g) / best.cols - d0 - k0 * (8 + Lw)
      best.trend = wantTrend && colRoom >= Tw * d0 + 8 * k0 - 0.01
    }
  }
  if (!best) return { mode: "text", cols: 1, rows: n, d: 0, k: 1, trend: false, compact: false, blockWidth: W, blockHeight: H / n }
  var d = Math.floor(best.d)
  var k = ringK(d, ref)
  var out = { mode: best.mode, cols: best.cols, rows: best.rows, d: d, k: k, trend: best.trend, compact: !!best.compact }
  if (best.mode === "grid") {
    out.blockWidth = d
    out.blockHeight = d + k * (best.compact ? Math.max(Lminc, Lbc + (best.trend ? Tb : 0))
      : Math.max(Lmin, Lb + (best.trend ? Tb : 0)))
  } else {
    out.blockWidth = d + k * (8 + Lw) + (best.trend ? Tw * d + 8 * k : 0)
    out.blockHeight = d
  }
  // Never taller or wider than the box (the trend fits in leftover room).
  out.blockHeight = Math.min(out.blockHeight, (H - (out.rows - 1) * g) / out.rows)
  out.blockWidth = Math.min(out.blockWidth, (W - (out.cols - 1) * g) / out.cols)
  return out
}

// Text tier for ring cards: n "LABEL value" lines, in as many columns as the
// height requires. lineHeight is the height of one line.
function textGrid(n, width, height, lineHeight, gap) {
  var count = Math.max(1, Math.floor(num(n, 1)))
  var lh = num(lineHeight, 13), g = num(gap, 4)
  for (var cols = 1; cols <= count; cols++) {
    var rows = Math.ceil(count / cols)
    if (rows * lh + (rows - 1) * g <= num(height, 0) + 0.5) return { cols: cols, rows: rows }
  }
  return { cols: count, rows: 1 }
}

// Even distribution of spare room: `count` blocks of `size` in `space` get
// equal gaps between them and half gaps at the ends (space-evenly style),
// never less than `minGap` between blocks.
function spread(space, count, size, minGap) {
  var n = Math.max(1, count)
  var free = num(space, 0) - n * num(size, 0)
  var between = n > 1 ? Math.max(num(minGap, 0), free / n) : 0
  var lead = (num(space, 0) - n * num(size, 0) - (n - 1) * between) / 2
  return { gap: between, lead: Math.max(0, lead) }
}

// Whole list rows that fit `space` (rows of rowHeight separated by gap).
function wholeRows(space, rowHeight, gap) {
  var h = num(rowHeight, 22), g = num(gap, 0)
  return Math.max(0, Math.floor((num(space, 0) + g + 0.01) / (h + g)))
}

// Resize handle hit sizes for a card: never more than a third of a side, so a
// tiny card keeps a free middle to move it by.
function handleSizes(width, height, edge, corner) {
  var w = num(width, 0), h = num(height, 0)
  var e = num(edge, 14), c = num(corner, 24)
  var cw = Math.max(6, Math.min(c, Math.floor(w / 3))), ch = Math.max(6, Math.min(c, Math.floor(h / 3)))
  return { corner: Math.min(cw, ch), edgeX: Math.max(4, Math.min(e, Math.floor(w / 4))),
    edgeY: Math.max(4, Math.min(e, Math.floor(h / 4))) }
}

if (typeof module !== "undefined") module.exports = {
  minFont: minFont, maxScale: maxScale, designSizes: designSizes, contentScale: contentScale,
  padX: padX, padY: padY, scaledBorder: scaledBorder, fluidFont: fluidFont, ringPack: ringPack,
  textGrid: textGrid, ringK: ringK, spread: spread, wholeRows: wholeRows, handleSizes: handleSizes, clamp: clamp
}
