const { test } = require('node:test')
const assert = require('node:assert/strict')
const R = require('../lib/WidgetResize.js')

const start = { x: 400, y: 300, width: 300, height: 200 }
const limits = { minWidth: 200, maxWidth: 500, minHeight: 100, maxHeight: 1000,
  bounds: { left: 0, top: 60, right: 1920, bottom: 1020 } }
const free = (handle, dx, dy, extra) => R.resize(start, handle, { x: dx, y: dy }, limits, [], Object.assign({ snap: false }, extra))

test('right and bottom handles grow from the top-left corner', () => {
  const e = free('e', 40, 99)
  assert.deepEqual([e.x, e.y, e.width, e.height], [400, 300, 340, 200])
  const s = free('s', 99, 60)
  assert.deepEqual([s.x, s.y, s.width, s.height], [400, 300, 300, 260])
  const se = free('se', 40, 60)
  assert.deepEqual([se.x, se.y, se.width, se.height], [400, 300, 340, 260])
})

test('left and top handles keep the opposite edge fixed', () => {
  const w = free('w', -50, 99)
  assert.deepEqual([w.x, w.width, w.y, w.height], [350, 350, 300, 200])
  assert.equal(w.x + w.width, 700)
  const n = free('n', 99, -30)
  assert.deepEqual([n.y, n.height, n.x, n.width], [270, 230, 400, 300])
  assert.equal(n.y + n.height, 500)
  const nw = free('nw', -20, -40)
  assert.deepEqual([nw.x, nw.y, nw.width, nw.height], [380, 260, 320, 240])
  assert.equal(nw.x + nw.width, 700)
  assert.equal(nw.y + nw.height, 500)
})

test('the other corners move the right edges the right way', () => {
  const ne = free('ne', 30, -20)
  assert.deepEqual([ne.x, ne.y, ne.width, ne.height], [400, 280, 330, 220])
  assert.equal(ne.y + ne.height, 500)
  const sw = free('sw', -30, 20)
  assert.deepEqual([sw.x, sw.y, sw.width, sw.height], [370, 300, 330, 220])
  assert.equal(sw.x + sw.width, 700)
})

test('shrinking with a right or bottom handle', () => {
  const r = free('se', -50, -40)
  assert.deepEqual([r.width, r.height], [250, 160])
})

test('clamps to minimum and maximum and reports it', () => {
  const small = free('se', -400, -400)
  assert.deepEqual([small.width, small.height], [200, 100])
  assert.ok(small.atMinWidth && small.atMinHeight)
  assert.ok(!small.atMaxWidth && !small.atMaxHeight)
  const big = free('se', 900, 900)
  assert.deepEqual([big.width, big.height], [500, 720])
  assert.ok(big.atMaxWidth && big.atMaxHeight)
  const tall = R.resize({ x: 10, y: 60, width: 300, height: 200 }, 's', { x: 0, y: 5000 },
    { minHeight: 80, maxHeight: 1000 }, [], { snap: false })
  assert.equal(tall.height, 1000)
  assert.ok(tall.atMaxHeight)
})

test('left and top handles at a limit keep the far edge pinned', () => {
  const w = free('w', 900, 0)
  assert.equal(w.width, 200)
  assert.equal(w.x, 500)
  assert.ok(w.atMinWidth)
  const n = free('n', 0, 900)
  assert.equal(n.height, 100)
  assert.equal(n.y, 400)
  const wide = free('w', -900, 0)
  assert.equal(wide.width, 500)
  assert.equal(wide.x, 200)
  assert.ok(wide.atMaxWidth)
})

test('only the axes a handle controls are reported', () => {
  const e = free('e', -400, 0)
  assert.ok(e.touchedWidth && !e.touchedHeight)
  assert.ok(e.atMinWidth && !e.atMinHeight)
  assert.equal(e.height, 200)
  assert.equal(R.limitLabel(e), 'Minimum width')
  const corner = free('se', -400, -400)
  assert.equal(R.limitLabel(corner), 'Minimum size')
  assert.equal(R.limitLabel(free('se', 900, 5)), 'Maximum width')
  assert.equal(R.limitLabel(free('e', 10, 0)), '')
})

test('screen bounds stop growth at the right edge and under the bar', () => {
  const nearRight = { x: 1700, y: 300, width: 200, height: 200 }
  const r = R.resize(nearRight, 'e', { x: 300, y: 0 }, limits, [], { snap: false })
  assert.equal(r.width, 220)
  assert.equal(r.x + r.width, 1920)
  assert.ok(r.atMaxWidth)
  const nearBar = { x: 400, y: 100, width: 300, height: 200 }
  const t = R.resize(nearBar, 'n', { x: 0, y: -400 }, limits, [], { snap: false })
  assert.equal(t.y, 60)
  assert.equal(t.height, 240)
  assert.ok(t.atMaxHeight)
  const nearBottom = { x: 0, y: 900, width: 300, height: 100 }
  const b = R.resize(nearBottom, 's', { x: 0, y: 400 }, limits, [], { snap: false })
  assert.equal(b.y + b.height, 1020)
  const nearLeft = { x: 50, y: 300, width: 300, height: 200 }
  const l = R.resize(nearLeft, 'w', { x: -400, y: 0 }, limits, [], { snap: false })
  assert.equal(l.x, 0)
  assert.equal(l.width, 350)
})

test('snaps to the 10px step and only when snapping is on', () => {
  const snapped = R.resize(start, 'se', { x: 23, y: -17 }, limits, [], {})
  assert.deepEqual([snapped.width, snapped.height], [320, 180])
  const plain = R.resize(start, 'se', { x: 23, y: -17 }, limits, [], { snap: false })
  assert.deepEqual([plain.width, plain.height], [323, 183])
  const half = R.resize(start, 'e', { x: 4, y: 0 }, limits, [], {})
  assert.equal(half.width, 300)
  const left = R.resize(start, 'w', { x: -23, y: 0 }, limits, [], {})
  assert.deepEqual([left.x, left.width], [380, 320])
})

test('snaps to a neighbour size within eight pixels, and reports which card', () => {
  const others = [{ widgetId: 'battery', x: 40, y: 80, width: 343, height: 157 }]
  const r = R.resize(start, 'se', { x: 41, y: -60 }, limits, others, {})
  assert.equal(r.width, 343)
  assert.equal(r.snappedWidthTo, 'battery')
  assert.equal(r.height, 140)
  assert.equal(r.snappedHeightTo, '')
  const tall = R.resize(start, 's', { x: 0, y: -40 }, limits, others, {})
  assert.equal(tall.height, 157)
  assert.equal(tall.snappedHeightTo, 'battery')
  const h = R.resize(start, 's', { x: 0, y: -46 }, limits, others, {})
  assert.equal(h.height, 157)
  assert.equal(h.snappedHeightTo, 'battery')
  const far = R.resize(start, 'e', { x: 52, y: 0 }, limits, others, {})
  assert.equal(far.width, 350)
  assert.equal(far.snappedWidthTo, '')
})

test('alt (snap off) skips both the step and neighbour snapping', () => {
  const others = [{ widgetId: 'battery', x: 40, y: 80, width: 343, height: 157 }]
  const r = R.resize(start, 'se', { x: 41, y: -46 }, limits, others, { snap: false })
  assert.deepEqual([r.width, r.height], [341, 154])
  assert.equal(r.snappedWidthTo, '')
  assert.equal(r.snappedHeightTo, '')
  const noCards = R.resize(start, 'e', { x: 41, y: 0 }, limits, others, { snapNeighbours: false })
  assert.equal(noCards.width, 340)
})

test('a neighbour size outside the limits is not a snap target', () => {
  const others = [{ widgetId: 'wide', x: 40, y: 80, width: 520, height: 157 }]
  const r = R.resize(start, 'e', { x: 195, y: 0 }, limits, others, {})
  assert.equal(r.width, 500)
  assert.equal(r.snappedWidthTo, '')
})

test('zero, negative and invalid deltas never break the geometry', () => {
  for (const handle of ['n', 's', 'e', 'w', 'ne', 'nw', 'se', 'sw']) {
    const zero = free(handle, 0, 0)
    assert.deepEqual([zero.x, zero.y, zero.width, zero.height], [400, 300, 300, 200])
    for (const bad of [NaN, Infinity, -Infinity, undefined, null, 'x', {}]) {
      const r = R.resize(start, handle, { x: bad, y: bad }, limits, [], { snap: false })
      assert.deepEqual([r.x, r.y, r.width, r.height], [400, 300, 300, 200])
    }
  }
  const missing = R.resize(start, 'se', undefined, limits, undefined, undefined)
  assert.deepEqual([missing.width, missing.height], [300, 200])
  const negative = free('e', -30, 0)
  assert.equal(negative.width, 270)
})

test('unknown handles and missing limits fall back safely', () => {
  const bad = R.resize(start, 'banana', { x: 50, y: 50 }, limits, [], { snap: false })
  assert.deepEqual([bad.x, bad.y, bad.width, bad.height], [400, 300, 300, 200])
  const noLimits = R.resize(start, 'se', { x: 900, y: 900 }, undefined, [], { snap: false })
  assert.deepEqual([noLimits.width, noLimits.height], [1200, 1100], 'the default limits are only a safety net')
  const garbage = R.resize({ x: 'a' }, 'se', { x: 10, y: 10 }, null, null, null)
  assert.ok([garbage.x, garbage.y, garbage.width, garbage.height].every(Number.isFinite))
})

test('results are whole pixels', () => {
  const fractional = { x: 400.4, y: 300.6, width: 300.5, height: 200.25 }
  for (const handle of ['n', 's', 'e', 'w', 'ne', 'nw', 'se', 'sw']) {
    const r = R.resize(fractional, handle, { x: 12.3, y: -7.7 }, limits, [], { snap: false })
    for (const v of [r.x, r.y, r.width, r.height]) assert.equal(v, Math.round(v))
  }
})

test('growth stops at a neighbour edge plus the card gap when blocking is asked for', () => {
  const right = { widgetId: 'media', x: 760, y: 280, width: 300, height: 240 }
  const r = R.resize(start, 'e', { x: 100, y: 0 }, limits, [right], { snap: false, gap: 12, blockNeighbours: true })
  assert.equal(r.width, 348)
  assert.equal(r.x + r.width, 748)
  assert.ok(r.blockedWidth)
  assert.equal(R.limitLabel(r), 'Next card')
  const free2 = R.resize(start, 'e', { x: 40, y: 0 }, limits, [right], { snap: false, gap: 12, blockNeighbours: true })
  assert.equal(free2.width, 340)
  assert.ok(!free2.blockedWidth)
})

test('left and top growth stop at neighbours too', () => {
  const left = { widgetId: 'a', x: 100, y: 280, width: 200, height: 240 }
  const w = R.resize(start, 'w', { x: -90, y: 0 }, limits, [left], { snap: false, gap: 12, blockNeighbours: true })
  assert.equal(w.x, 312)
  assert.equal(w.x + w.width, 700)
  const above = { widgetId: 'b', x: 380, y: 100, width: 400, height: 150 }
  const n = R.resize(start, 'n', { x: 0, y: -90 }, limits, [above], { snap: false, gap: 12, blockNeighbours: true })
  assert.equal(n.y, 262)
  assert.equal(n.y + n.height, 500)
})

test('a corner gives up the axis that keeps the most area', () => {
  const diagonal = { widgetId: 'd', x: 760, y: 520, width: 200, height: 200 }
  const r = R.resize(start, 'se', { x: 100, y: 100 }, limits, [diagonal], { snap: false, gap: 12, blockNeighbours: true })
  assert.ok(r.x + r.width <= 748 || r.y + r.height <= 508)
  assert.ok(r.blockedWidth || r.blockedHeight)
  assert.ok(!(r.blockedWidth && r.blockedHeight))
  assert.ok(r.width * r.height >= 300 * 200)
})

test('cards the start rectangle already overlaps do not block a resize', () => {
  const overlapping = { widgetId: 'o', x: 650, y: 320, width: 200, height: 100 }
  const r = R.resize(start, 'e', { x: 40, y: 0 }, limits, [overlapping], { snap: false, gap: 12, blockNeighbours: true })
  assert.equal(r.width, 340)
  assert.ok(!r.blockedWidth)
})

test('shrinking is never blocked by a neighbour', () => {
  const right = { widgetId: 'media', x: 712, y: 280, width: 300, height: 240 }
  const r = R.resize(start, 'e', { x: -60, y: 0 }, limits, [right], { snap: false, gap: 12, blockNeighbours: true })
  assert.equal(r.width, 240)
  assert.ok(!r.blockedWidth)
})

test('a neighbour snap that lands on the minimum still reports the limit', () => {
  const others = [{ widgetId: 'battery', x: 40, y: 80, width: 200, height: 157 }]
  const r = R.resize(start, 'w', { x: 95, y: 0 }, limits, others, {})
  assert.equal(r.width, 200)
  assert.ok(r.atMinWidth)
  assert.equal(r.x, 500)
})

test('by default a card is never stopped by a neighbour: it grows over it', () => {
  const right = { widgetId: 'media', x: 760, y: 280, width: 300, height: 240 }
  const r = R.resize(start, 'e', { x: 400, y: 0 }, limits, [right], { snap: false, gap: 12 })
  assert.equal(r.width, 500)
  assert.ok(!r.blockedWidth && !r.blockedHeight)
  assert.equal(R.limitLabel(r), 'Maximum width')
  const left = { widgetId: 'a', x: 100, y: 280, width: 200, height: 240 }
  const w = R.resize(start, 'w', { x: -150, y: 0 }, limits, [left], { snap: false, gap: 12 })
  assert.equal(w.width, 450)
  assert.equal(w.x, 250)
  const diagonal = { widgetId: 'd', x: 760, y: 520, width: 200, height: 200 }
  const corner = R.resize(start, 'se', { x: 150, y: 150 }, limits, [diagonal], { snap: false, gap: 12 })
  assert.deepEqual([corner.width, corner.height], [450, 350])
  assert.ok(!corner.blockedWidth && !corner.blockedHeight)
  // Overlap with several cards at once is fine too.
  const many = [right, diagonal, { widgetId: 'x', x: 700, y: 300, width: 50, height: 50 }]
  const all = R.resize(start, 'se', { x: 200, y: 400 }, limits, many, { snap: false })
  assert.deepEqual([all.width, all.height], [500, 600])
})

test('limits can be as generous as the screen: wide, tall and tiny cards', () => {
  const screen = { minWidth: R.MIN_WIDTH, maxWidth: 1488, minHeight: R.MIN_HEIGHT, maxHeight: 700,
    bounds: { left: 0, top: 60, right: 1536, bottom: 864 } }
  const big = R.resize({ x: 24, y: 84, width: 300, height: 200 }, 'se', { x: 5000, y: 5000 }, screen, [], { snap: false })
  assert.deepEqual([big.width, big.height], [1488, 700])
  assert.ok(big.atMaxWidth && big.atMaxHeight)
  assert.equal(R.limitLabel(big), 'Maximum size')
  const tiny = R.resize({ x: 24, y: 84, width: 300, height: 200 }, 'se', { x: -5000, y: -5000 }, screen, [], { snap: false })
  assert.deepEqual([tiny.width, tiny.height], [120, 56])
  assert.ok(tiny.atMinWidth && tiny.atMinHeight)
  // A card that is already past the limits (a smaller monitor) shrinks to them.
  const over = R.resize({ x: 0, y: 70, width: 2000, height: 900 }, 'e', { x: 0, y: 0 }, screen, [], { snap: false })
  assert.equal(over.width, 1488)
})

test('the limits are the documented 120 x 56 floor and a corrupt-value ceiling', () => {
  assert.equal(R.DEFAULT_LIMITS.minWidth, 120)
  assert.equal(R.DEFAULT_LIMITS.minHeight, 56)
  assert.equal(R.DEFAULT_LIMITS.maxWidth, 8192)
  assert.equal(R.DEFAULT_LIMITS.maxHeight, 8192)
  const crazy = R.resize(start, 'se', { x: 1e9, y: 1e9 }, undefined, [], { snap: false })
  assert.deepEqual([crazy.width, crazy.height], [8192, 8192])
})

test('snapping stays a soft assist even while overlapping a neighbour', () => {
  const others = [{ widgetId: 'battery', x: 450, y: 320, width: 343, height: 157 }]
  const r = R.resize(start, 'se', { x: 41, y: -40 }, limits, others, {})
  assert.equal(r.width, 343)
  assert.equal(r.snappedWidthTo, 'battery')
  const off = R.resize(start, 'se', { x: 41, y: -40 }, limits, others, { snap: false })
  assert.deepEqual([off.width, off.height], [341, 160])
})

test('sticky snapping: pointer jitter at a step or neighbour boundary never flips the size', () => {
  const origin = { x: 0, y: 0, width: 300, height: 200 }
  const neighbours = [{ widgetId: 'other', x: 900, y: 0, width: 347, height: 50 }]
  function run(seq, options) {
    let previous = null
    return seq.map(dx => {
      previous = R.resize(origin, 'e', { x: dx, y: 0 }, {}, neighbours, { ...(options || {}), previous })
      return previous.width
    })
  }
  // Without memory a wobble around the midpoint flips 300/310; with it, it holds.
  const wobble = [0, 3, 4, 5, 6, 4, 5, 6, 5, 4, 6, 4, 6]
  assert.ok(new Set(wobble.map(dx => R.resize(origin, 'e', { x: dx, y: 0 }, {}, []).width)).size > 1)
  assert.deepEqual([...new Set(run(wobble))], [300])
  // A steady drag changes once per step, 3 px past the midpoint, both ways.
  const out = run([0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30])
  assert.deepEqual(out, [300, 300, 300, 300, 310, 310, 310, 310, 310, 320, 320, 320, 320, 320, 330, 330])
  const back = run([30, 28, 26, 24, 22, 20, 18, 16, 14, 12, 10, 8, 6, 4, 2, 0])
  assert.deepEqual(back, [330, 330, 330, 330, 320, 320, 320, 320, 320, 310, 310, 310, 310, 310, 300, 300])
  // A neighbour match holds a little beyond its capture distance, then lets go.
  const n = run([39, 41, 47, 55, 58, 60])
  assert.deepEqual(n, [347, 347, 347, 347, 347, 360])
  // Snapping off (Alt) stays pixel exact.
  assert.deepEqual(run([0, 1, 2, 3, 4, 5], { snap: false }), [300, 301, 302, 303, 304, 305])
  // The result only depends on the pointer and the previous size: replaying gives the same sizes.
  assert.deepEqual(run(wobble), run(wobble))
})
