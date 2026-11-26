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
  assert.deepEqual([noLimits.width, noLimits.height], [500, 1000])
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

test('growth stops at a neighbour edge plus the card gap', () => {
  const right = { widgetId: 'media', x: 760, y: 280, width: 300, height: 240 }
  const r = R.resize(start, 'e', { x: 100, y: 0 }, limits, [right], { snap: false, gap: 12 })
  assert.equal(r.width, 348)
  assert.equal(r.x + r.width, 748)
  assert.ok(r.blockedWidth)
  assert.equal(R.limitLabel(r), 'Next card')
  const free2 = R.resize(start, 'e', { x: 40, y: 0 }, limits, [right], { snap: false, gap: 12 })
  assert.equal(free2.width, 340)
  assert.ok(!free2.blockedWidth)
})

test('left and top growth stop at neighbours too', () => {
  const left = { widgetId: 'a', x: 100, y: 280, width: 200, height: 240 }
  const w = R.resize(start, 'w', { x: -90, y: 0 }, limits, [left], { snap: false, gap: 12 })
  assert.equal(w.x, 312)
  assert.equal(w.x + w.width, 700)
  const above = { widgetId: 'b', x: 380, y: 100, width: 400, height: 150 }
  const n = R.resize(start, 'n', { x: 0, y: -90 }, limits, [above], { snap: false, gap: 12 })
  assert.equal(n.y, 262)
  assert.equal(n.y + n.height, 500)
})

test('a corner gives up the axis that keeps the most area', () => {
  const diagonal = { widgetId: 'd', x: 760, y: 520, width: 200, height: 200 }
  const r = R.resize(start, 'se', { x: 100, y: 100 }, limits, [diagonal], { snap: false, gap: 12 })
  assert.ok(r.x + r.width <= 748 || r.y + r.height <= 508)
  assert.ok(r.blockedWidth || r.blockedHeight)
  assert.ok(!(r.blockedWidth && r.blockedHeight))
  assert.ok(r.width * r.height >= 300 * 200)
})

test('cards the start rectangle already overlaps do not block a resize', () => {
  const overlapping = { widgetId: 'o', x: 650, y: 320, width: 200, height: 100 }
  const r = R.resize(start, 'e', { x: 40, y: 0 }, limits, [overlapping], { snap: false, gap: 12 })
  assert.equal(r.width, 340)
  assert.ok(!r.blockedWidth)
})

test('shrinking is never blocked by a neighbour', () => {
  const right = { widgetId: 'media', x: 712, y: 280, width: 300, height: 240 }
  const r = R.resize(start, 'e', { x: -60, y: 0 }, limits, [right], { snap: false, gap: 12 })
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
