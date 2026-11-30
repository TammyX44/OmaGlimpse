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
var minFont = 10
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

// Card height that leaves exactly `content` pixels inside the vertical
// padding (the inverse of padY), so an Auto-height card fits what it shows.
function naturalHeight(content) {
  var c = Math.max(0, num(content, 0))
  if (c + 40 >= 20 / 0.07) return c + 40
  if (c + 12 <= 6 / 0.07) return c + 12
  return c / (1 - 0.14)
}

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
      // Beside the labels on wide strips, or under them in the label column
      // when the ring is tall enough for both.
      if (wantTrend && colRoom >= Tw * d0 + 8 * k0 - 0.01) { best.trend = true; best.trendPlace = "beside" }
      else if (wantTrend && d0 >= k0 * (Lh + 8 + 24) - 0.01) { best.trend = true; best.trendPlace = "under" }
      else best.trend = false
    }
  }
  if (!best) return { mode: "text", cols: 1, rows: n, d: 0, k: 1, trend: false, compact: false, blockWidth: W, blockHeight: H / n }
  var d = Math.floor(best.d)
  var k = ringK(d, ref)
  var out = { mode: best.mode, cols: best.cols, rows: best.rows, d: d, k: k, trend: best.trend, compact: !!best.compact,
    trendPlace: best.trend ? (best.mode === "grid" ? "under" : best.trendPlace) : "" }
  if (best.mode === "grid") {
    out.blockWidth = d
    out.blockHeight = d + k * (best.compact ? Math.max(Lminc, Lbc + (best.trend ? Tb : 0))
      : Math.max(Lmin, Lb + (best.trend ? Tb : 0)))
  } else {
    out.blockWidth = d + k * (8 + Lw) + (best.trend && best.trendPlace === "beside" ? Tw * d + 8 * k : 0)
    out.blockHeight = d
  }
  // Never taller or wider than the box (the trend fits in leftover room).
  out.blockHeight = Math.min(out.blockHeight, (H - (out.rows - 1) * g) / out.rows)
  out.blockWidth = Math.min(out.blockWidth, (W - (out.cols - 1) * g) / out.cols)
  return out
}

// ---------------------------------------------------------------------------
// Battery: one ring, a status line and (optionally) a row of profile pills.
//   stacked – ring, BATTERY label, status, pills under each other
//   beside  – ring left; status over pills on the right
//   line    – ring, status and pills in one row (short strips)
// Everything grows with the ring: k = max(1, d / refDiameter), capped at 2.5
// for the pills and text. Pills are hidden when dropping them buys a clearly
// bigger ring (max(with, without / 1.5), which keeps the ring monotonic).
// Returns { mode, d, k, pills }.
function batteryPack(spec) {
  var s = spec || {}
  var W = Math.max(0, num(s.width, 0)), H = Math.max(0, num(s.height, 0))
  var ref = Math.max(1, num(s.refDiameter, 120))
  var maxD = num(s.maxDiameter, Infinity)
  var hasPills = !!s.pills
  function kOf(d) { return Math.min(2.5, ringK(d, ref)) }
  function options(pills, height) {
    var Hh = height === undefined ? H : height
    var out = []
    var stacked = fitDiameter(function(d) {
      var k = kOf(d)
      return d <= W && d + k * (18 + 26 + (pills ? 36 : 0)) <= Hh && (!pills || 132 * k <= W)
    }, Math.min(W, Hh, maxD))
    if (stacked >= 40) out.push({ mode: "stacked", d: stacked, rank: 0 })
    var beside = fitDiameter(function(d) {
      var k = kOf(d)
      return d + 12 * k + (pills ? 150 : 90) * k <= W && d <= Hh
    }, Math.min(W, Hh, maxD))
    if (beside >= 34 && beside >= kOf(beside) * (16 + (pills ? 34 : 0))) out.push({ mode: "beside", d: beside, rank: 1 })
    var line = fitDiameter(function(d) {
      var k = kOf(d)
      return d + 8 * k + 90 * k + (pills ? 8 * k + 132 * k : 0) <= W && d <= Hh && 26 * k <= Hh
    }, Math.min(W, Hh, maxD))
    if (line >= 24) out.push({ mode: "line", d: line, rank: 2 })
    // Tight line: the ring (at most 40 px) and a short status (elided), so
    // tiny cards still show both; bigger cards use the arrangements above.
    if (!pills) {
      var tight = Math.max(0, Math.min(Hh, W - 8 - 60, maxD, 40))
      if (tight >= 16) out.push({ mode: "line", d: Math.floor(tight), rank: 3 })
    }
    var best = null
    for (var i = 0; i < out.length; i++)
      if (!best || out[i].d > best.d || (out[i].d === best.d && out[i].rank < best.rank)) best = out[i]
    return best
  }
  function showsPills(height) {
    var p = options(false, height), q = options(true, height)
    return !!q && (!p || q.d >= Math.floor(p.d / 1.5))
  }
  var plain = options(false)
  var best = plain, pills = false
  if (hasPills && W >= 132) {
    if (showsPills(H)) { best = options(true); pills = true }
    else if (plain) {
      // Pills appear once the card is tall enough (they stay unless dropping
      // them buys a ring half as big again). Below that height the ring is
      // held to the size it will have when they appear, so it grows
      // continuously and never shrinks as the card gets taller.
      // The exact first height (a coarse search, then back to the pixel).
      var cap = Infinity
      for (var h2 = Math.floor(H) + 8; h2 <= H + 1200; h2 += 8) {
        if (!showsPills(h2)) continue
        var first = h2
        while (first - 1 > H && showsPills(first - 1)) first--
        cap = options(true, first).d
        break
      }
      best = { mode: plain.mode, d: Math.min(plain.d, cap), rank: plain.rank }
    }
  }
  if (!best) best = { mode: "line", d: Math.max(1, Math.floor(Math.min(W, H))), rank: 3 }
  return { mode: best.mode, d: best.d, k: kOf(best.d), pills: pills }
}

// ---------------------------------------------------------------------------
// Temperature: a hero reading with its status word, a sensor list and a trend.
// The reading + sensors block has a base size per arrangement and is drawn at
// scale u (fonts and gaps times u); the arrangement with the largest u wins:
//   split  – reading | divider | sensor list           (base 189 x max(63, list))
//   column – reading over the sensor list               (base 110 x 63 + 10 + list)
//   line   – reading and status in one line, sensors   (base 110 x 36, + 12 + n x
//            inline after them when they fit            sensor when they fit, 88)
// u never drops below 0.9 (text floor); the trend takes the height left over
// (at least 40 px with its caption) and is hidden when there is none.
// Returns { mode, u, sensorsShown, trend, trendHeight, blockWidth, blockHeight }.
// Base widths (u = 1): reading column, gap either side of the divider, list,
// and one sensor inline on a line.
var tempBase = { hero: 72, gap: 12, list: 92, inline: 88 }
var tempSplitWidth = tempBase.hero + 2 * tempBase.gap + 1 + tempBase.list

function tempPack(spec) {
  var s = spec || {}
  var W = Math.max(0, num(s.width, 0)), H = Math.max(0, num(s.height, 0))
  var n = Math.max(0, Math.floor(num(s.sensors, 0)))
  var wantTrend = !!s.trend
  var uMax = num(s.maxScale, Infinity)
  var list = n > 0 ? n * 18 + (n - 1) * 8 : 0
  var trendRoom = wantTrend ? 48 : 0
  // Richer arrangements win unless a poorer one is drawn clearly larger: each
  // candidate scores u times how much it shows (ViewThatFits with a margin).
  var candidates = [
    { mode: "split", w: n > 0 ? tempSplitWidth : 110, h: Math.max(63, list), trend: wantTrend, weight: 1, rank: 0 },
    { mode: "column", w: 110, h: 63 + (n > 0 ? 10 + list : 0), trend: wantTrend, weight: 1, rank: 1 },
    { mode: "split", w: n > 0 ? tempSplitWidth : 110, h: Math.max(63, list), trend: false, weight: wantTrend ? 0.6 : 1, rank: 2 },
    { mode: "column", w: 110, h: 63 + (n > 0 ? 10 + list : 0), trend: false, weight: wantTrend ? 0.6 : 1, rank: 3 },
    // Lines show no trend, so they also pay the trend's weight when one is wanted.
    { mode: "line", w: 110 + 12 + n * tempBase.inline, h: 36, trend: false, weight: 0.75 * (wantTrend ? 0.7 : 1), rank: 4, sensors: true },
    { mode: "line", w: 110, h: 36, trend: false, weight: 0.3 * (wantTrend ? 0.7 : 1), rank: 5, sensors: false }
  ].filter(function(c) { return n > 0 || c.rank !== 4 })
  // Only arrangements that fit at the text floor (u >= 0.9) compete, unless none does.
  var anyFits = false
  for (var j = 0; j < candidates.length; j++)
    if (Math.min(W / candidates[j].w, (H - (candidates[j].trend ? trendRoom : 0)) / candidates[j].h) >= 0.9) anyFits = true
  var best = null
  for (var i = 0; i < candidates.length; i++) {
    var c = candidates[i]
    var u = Math.min(W / c.w, (H - (c.trend ? trendRoom : 0)) / c.h, uMax)
    if (!(u > 0) || (anyFits && u < 0.9)) continue
    var score = u * c.weight
    if (!best || score > best.score + 1e-9 || (Math.abs(score - best.score) <= 1e-9 && c.rank < best.rank))
      best = { mode: c.mode, u: u, score: score, rank: c.rank, w: c.w, h: c.h,
        sensorsShown: c.sensors === undefined ? n > 0 : c.sensors }
  }
  if (!best) best = { mode: "line", u: 0.9, w: 110, h: 36, sensorsShown: false }
  var u = Math.max(0.9, best.u)
  var out = { mode: best.mode, u: u, sensorsShown: best.sensorsShown,
    blockWidth: Math.min(W, best.w * u), blockHeight: Math.min(H, best.h * u), trend: false, trendHeight: 0 }
  if (wantTrend && best.mode !== "line") {
    var room = H - out.blockHeight - 8
    if (room >= 40 - 0.5) {
      out.trend = true
      // The graph (above its caption) grows into the room, up to half the box
      // and never much taller than it is wide.
      out.trendHeight = Math.min(room, num(s.trendMax, Infinity), Math.max(40, Math.min(H * 0.5, W * 0.9)))
    }
  }
  return out
}

// ---------------------------------------------------------------------------
// List cards (Top Processes, Disk Usage): a header and whole rows.
// The header shows by priority: the title always, column labels once two rows
// fit under them, the note once three rows fit too. The list viewport is a
// whole number of rows (never a half row); rows that do not fit scroll. When
// every row fits, spare height first spaces the rows (up to 1.5x their pitch)
// and the rest centres the block.
// spec: { height, title, note, labels, gap, rowHeight, rowGap, count }
// Returns { showTitle, showNote, showLabels, headerHeight, fitRows, shownRows,
//           pitch, viewportHeight, listY, blockHeight }.
function listPack(spec) {
  var s = spec || {}
  var H = Math.max(0, num(s.height, 0))
  var title = num(s.title, 16), note = num(s.note, 0), labels = num(s.labels, 0)
  var gap = num(s.gap, 8), rowH = Math.max(1, num(s.rowHeight, 22)), rowGap = num(s.rowGap, 8)
  var count = Math.max(0, Math.floor(num(s.count, 0)))
  function rowsHeight(n) { return n > 0 ? n * rowH + (n - 1) * rowGap : 0 }
  function header(withLabels, withNote) {
    return title + (withNote && note > 0 ? gap + note : 0) + (withLabels && labels > 0 ? gap + labels : 0)
  }
  // Data before the title: on a card too short for title and a row, the title gives way.
  var showTitle = !(count > 0 && title > 0 && title + gap + rowH > H + 0.01 && rowH <= H + 0.01)
  if (!showTitle) title = 0
  var want2 = Math.min(count, 2), want3 = Math.min(count, 3)
  var showLabels = labels > 0 && header(true, false) + gap + rowsHeight(Math.max(1, want2)) <= H + 0.01
  var showNote = note > 0 && showLabels && header(true, true) + gap + rowsHeight(Math.max(1, want3)) <= H + 0.01
  var headerHeight = header(showLabels, showNote)
  var avail = Math.max(0, H - headerHeight - (showTitle ? gap : 0))
  var fit = wholeRows(avail, rowH, rowGap)
  var shown = Math.min(count, fit)
  var basePitch = rowH + rowGap
  var pitch = basePitch
  if (count > 1 && count <= fit) pitch = Math.min(basePitch * 1.5, (avail - rowH) / (count - 1))
  pitch = Math.max(basePitch, pitch)
  var viewport = shown > 0 ? (shown - 1) * pitch + rowH : 0
  return { showTitle: showTitle, showNote: showNote, showLabels: showLabels, headerHeight: headerHeight, fitRows: fit,
    shownRows: shown, pitch: pitch, viewportHeight: viewport, listY: showTitle ? headerHeight + gap : 0,
    blockHeight: Math.min(H, headerHeight + (viewport > 0 ? (showTitle ? gap : 0) + viewport : 0)) }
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
  padX: padX, padY: padY, naturalHeight: naturalHeight, scaledBorder: scaledBorder, fluidFont: fluidFont, ringPack: ringPack, batteryPack: batteryPack, tempPack: tempPack, tempBase: tempBase, tempSplitWidth: tempSplitWidth, listPack: listPack,
  textGrid: textGrid, ringK: ringK, spread: spread, wholeRows: wholeRows, handleSizes: handleSizes, clamp: clamp
}
