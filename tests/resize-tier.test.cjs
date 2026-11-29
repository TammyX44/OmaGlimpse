const { test } = require('node:test')
const assert = require('node:assert/strict')
const T = require('../lib/SizeTier.js')

const ids = Object.keys(T.designSizes)

test('every card has a design size and the content scale is 1 up to it', () => {
  assert.deepEqual(ids.sort(), ['battery', 'diskUsage', 'media', 'networkSpeed', 'systemMonitor', 'temperature', 'topProcesses'])
  for (const id of ids) {
    const d = T.designSizes[id]
    for (const [w, h] of [[0, 0], [0, 900], [900, 0], [120, 56], [d.width, d.height], [d.width - 1, 5000], [5000, d.height - 1], [NaN, 400], [-5, -5]])
      assert.equal(T.contentScale(id, w, h).scale, 1, `${id} ${w}x${h}`)
    assert.equal(T.contentScale('unknown', 5000, 5000).scale, 1)
  }
})

test('the content scale is continuous, monotonic, bounded and exact', () => {
  for (const id of ids) {
    const d = T.designSizes[id]
    let previous = 1
    for (let w = d.width; w <= 4000; w += 7) {
      const v = T.contentScale(id, w, 2 * d.height)
      assert.ok(v.scale >= previous - 0.01, `${id} scale shrank at ${w}`)
      assert.ok(v.scale - previous < 0.06, `${id} scale jumped at ${w}`)
      assert.ok(v.scale <= T.maxScale + 1e-9)
      previous = v.scale
    }
    for (const [w, h] of [[1300, 700], [1536, 800], [961, 601], [2560, 1380], [3840, 2160], [1001, 997]]) {
      const v = T.contentScale(id, w, h)
      // The virtual height is whole, the virtual box times the scale is the card,
      // and once it scales one virtual side is the design size.
      assert.ok(Math.abs(v.height - Math.round(v.height)) < 1e-6, `${id} ${w}x${h}`)
      assert.ok(Math.abs(v.width * v.scale - w) < 1e-6 && Math.abs(v.height * v.scale - h) < 1e-6)
      if (v.scale > 1 && v.scale < T.maxScale)
        assert.ok(v.width >= d.width - 1 && v.height >= d.height - 1, `${id} ${w}x${h} keeps the design size`)
    }
  }
})

test('padding grows with its own axis only, bounded 6..20, and never shrinks the inner box', () => {
  for (let w = 40; w < 4000; w++) {
    const p = T.padX(w)
    assert.ok(p >= 6 && p <= 20)
    assert.ok(w + 1 - 2 * T.padX(w + 1) >= w - 2 * p - 1e-9, `inner width shrank at ${w}`)
    assert.ok(h(w))
  }
  function h(v) { return v + 1 - 2 * T.padY(v + 1) >= v - 2 * T.padY(v) - 1e-9 }
  assert.equal(T.padY(56), 6)
  assert.equal(T.padX(400), 20)
})

const system = (w, h) => ({ n: 3, width: w, height: h, gap: 8, refDiameter: 110, trend: true, minGrid: 40, minStrip: 34,
  below: { label: 38, trend: 32, min: 78, compactLabel: 22, compactMin: 52 }, right: { label: 80, lines: 34, trend: 1.6 } })

test('ring packing fits the box and the ring never shrinks while the card grows', () => {
  for (let w = 100; w < 1400; w += 9) {
    let previous = 0
    for (let h = 40; h < 1000; h += 3) {
      const r = T.ringPack(system(w, h))
      assert.ok(r.d >= previous, `ring shrank at ${w}x${h}`)
      previous = r.d
      if (r.mode === 'text') continue
      assert.ok(r.cols * r.blockWidth + (r.cols - 1) * 8 <= w + 0.5, `too wide ${w}x${h}`)
      assert.ok(r.rows * r.blockHeight + (r.rows - 1) * 8 <= h + 0.5, `too tall ${w}x${h}`)
      assert.ok(r.cols * r.rows >= 3)
    }
  }
  for (let h = 40; h < 1000; h += 11) {
    let previous = 0
    for (let w = 100; w < 1400; w += 2) {
      const r = T.ringPack(system(w, h))
      assert.ok(r.d >= previous, `ring shrank at ${w}x${h}`)
      previous = r.d
    }
  }
})

test('ring packing picks the arrangement that suits the shape', () => {
  const auto = T.ringPack(system(362, 188))
  assert.deepEqual([auto.mode, auto.cols, auto.rows, auto.d, auto.compact, auto.trend], ['grid', 3, 1, 110, false, true])
  const strip = T.ringPack(system(1260, 70))
  assert.equal(strip.mode, 'strip')
  assert.equal(strip.rows, 1)
  const tall = T.ringPack(system(160, 800))
  assert.equal(tall.cols, 1)
  assert.equal(T.ringPack(system(108, 44)).mode, 'text')
  const short = T.ringPack(system(351, 146))
  assert.equal(short.compact, true)
  assert.ok(short.d >= 80)
  // An Auto card keeps its configured ring.
  assert.equal(T.ringPack({ ...system(600, 400), maxDiameter: 109 }).d, 109)
})

test('helpers: spread, whole rows, text grid, handles, border, fluid font', () => {
  const s = T.spread(300, 3, 60, 8)
  assert.ok(Math.abs(s.gap - 40) < 1e-9 && Math.abs(s.lead - 20) < 1e-9)
  assert.equal(T.spread(100, 3, 40, 8).lead, 0)
  assert.equal(T.wholeRows(100, 22, 8), 3)
  assert.equal(T.wholeRows(21, 22, 8), 0)
  assert.equal(T.wholeRows(22, 22, 8), 1)
  assert.deepEqual(T.textGrid(3, 108, 44, 13, 2), { cols: 1, rows: 3 })
  assert.deepEqual(T.textGrid(3, 300, 20, 13, 2), { cols: 3, rows: 1 })
  const small = T.handleSizes(120, 56, 14, 24)
  assert.ok(small.corner <= 18 && small.edgeY <= 14 && small.edgeX <= 14)
  assert.ok(120 - 2 * small.corner > 60 && 56 - 2 * small.edgeY >= 28, 'a small card keeps a free middle')
  assert.deepEqual(T.handleSizes(400, 300, 14, 24), { corner: 24, edgeX: 14, edgeY: 14 })
  assert.deepEqual(T.scaledBorder({ widths: { top: 2, left: 1 }, color: 'x' }, 2), { widths: { top: 1, left: 0.5 }, color: 'x' })
  assert.equal(T.scaledBorder({ widths: 2 }, 4).widths, 0.5)
  const spec = { widths: 1 }
  assert.equal(T.scaledBorder(spec, 1), spec)
  assert.equal(T.fluidFont(10, 1), 10)
  assert.equal(T.fluidFont(10, 2.04), 20.5)
  assert.equal(T.fluidFont(4, 1), T.minFont)
})
