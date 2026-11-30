const { test } = require('node:test')
const assert = require('node:assert/strict')
const history = require('../lib/MetricHistory.js')

const fill = (count, step = 1000, value = (i) => i) => {
  let samples = []
  for (let i = 0; i < count; i++) samples = history.append(samples, i * step, value(i), false)
  return samples
}

test('history is immutable, time bounded and count bounded', () => {
  let samples = fill(300, 100)
  assert.equal(samples.length, history.maxSamples)
  assert.equal(samples.at(-1).time, 29900)
  const before = samples
  samples = history.append(samples, 30000, 5, false)
  assert.equal(samples.length, history.maxSamples)
  assert.notEqual(samples, before)
  assert.equal(before.at(-1).time, 29900)
  assert.deepEqual(samples.at(-1), { time: 30000, value: 5, gap: false })
})

test('stale points drop out of the window', () => {
  const samples = fill(10, 1000)
  const later = history.append(samples, 9000 + history.windowMs, 1, false)
  assert.deepEqual(later.map((p) => p.time), [9000, 69000])
  assert.equal(history.append(samples, 9000 + history.windowMs + 5000, 1, false).length, 1)
  assert.equal(history.append(samples, 500000, 1, false).length, 1)
})

test('a repeated or earlier timestamp replaces instead of stacking', () => {
  let samples = history.append([], 1000, 10, false)
  samples = history.append(samples, 2000, 20, false)
  samples = history.append(samples, 2000, 25, false)
  assert.deepEqual(samples.map((p) => [p.time, p.value]), [[1000, 10], [2000, 25]])
  samples = history.append(samples, 1500, 99, false)
  assert.deepEqual(samples.map((p) => [p.time, p.value]), [[1000, 10], [1500, 99]])
})

test('gaps are markers with no value and collapse when repeated', () => {
  let samples = fill(3)
  samples = history.append(samples, 3000, 77, true)
  assert.deepEqual(samples.at(-1), { time: 3000, value: null, gap: true })
  const again = history.append(samples, 4000, undefined, true)
  assert.equal(again.length, samples.length)
  // NaN, Infinity and non-numbers are "no reading" rather than 0.
  for (const bad of [NaN, Infinity, -Infinity, 'x', null, undefined]) {
    const next = history.append(fill(2), 5000, bad, false)
    assert.equal(next.at(-1).gap, true, String(bad))
    assert.equal(next.at(-1).value, null)
  }
  assert.deepEqual(history.append([], 1000, 5, true), [{ time: 1000, value: null, gap: true }])
})

test('unusable timestamps and inputs never throw or grow the history', () => {
  const samples = fill(3)
  for (const bad of [NaN, Infinity, undefined, 'soon']) assert.equal(history.append(samples, bad, 1, false).length, 3)
  assert.deepEqual(history.append(undefined, 1000, 4, false), [{ time: 1000, value: 4, gap: false }])
  assert.deepEqual(history.segments(undefined, 1000, 100, 20, 0, 100, 5000), [])
})

test('appendAfterBreak puts a gap between the old reading and the resumed one', () => {
  const samples = fill(4, 1000)
  const resumed = history.appendAfterBreak(samples, 20000, 40)
  assert.deepEqual(resumed.slice(-2).map((p) => [p.time, p.gap]), [[19999, true], [20000, false]])
  const lines = history.segments(resumed, 20000, 120, 20, 0, 100, 5000)
  assert.equal(lines.length, 2)
  assert.equal(lines[1].length, 1)
  // A pause longer than the window leaves nothing to break from.
  assert.equal(history.appendAfterBreak(samples, 200000, 40).length, 1)
  assert.equal(history.appendAfterBreak([], 1000, 40).length, 1)
  // Back-to-back breaks do not stack markers.
  const twice = history.appendAfterBreak(history.append(samples, 5000, 1, true), 9000, 2)
  assert.equal(twice.filter((p) => p.gap).length, 1)
})

test('segments map time to x and fixed 0-100 values to y', () => {
  const samples = [0, 30000, 60000].reduce((acc, time, i) => history.append(acc, time, [0, 50, 100][i], false), [])
  const [line] = history.segments(samples, 60000, 120, 40, 0, 100, 40000)
  assert.deepEqual(line, [{ x: 0, y: 40 }, { x: 60, y: 20 }, { x: 120, y: 0 }])
})

test('values outside the scale clamp to the edges instead of escaping the box', () => {
  const samples = [-20, 250, 50].reduce((acc, v, i) => history.append(acc, 1000 + i * 1000, v, false), [])
  const [line] = history.segments(samples, 3000, 100, 30, 0, 100, 5000)
  assert.deepEqual(line.map((p) => p.y), [30, 0, 15])
  for (const p of line) assert.ok(p.x >= 0 && p.x <= 100)
})

test('segments break on gap markers, over-long intervals and stale or future points', () => {
  const at = (time, value = 50, gap = false) => ({ time, value: gap ? null : value, gap })
  const points = [at(0), at(1000), at(2000, 0, true), at(3000), at(4000), at(10000), at(11000)]
  const lines = history.segments(points, 11000, 110, 20, 0, 100, 2500)
  assert.deepEqual(lines.map((l) => l.length), [2, 2, 2])
  assert.deepEqual(history.segments(points, 11000 + history.windowMs + 1, 110, 20, 0, 100, 2500), [])
  const future = history.segments([at(1000), at(9000)], 5000, 100, 20, 0, 100, 60000)
  assert.deepEqual(future.map((l) => l.length), [1])
  assert.deepEqual(history.segments([at(100), at(200)], 200, 100, 20, 0, 100, 0).map((l) => l.length), [2], 'no limit when maxGap is unusable')
})

test('degenerate geometry returns nothing rather than NaN', () => {
  const samples = fill(5)
  assert.deepEqual(history.segments(samples, 4000, 0, 20, 0, 100, 5000), [])
  assert.deepEqual(history.segments(samples, 4000, -5, 20, 0, 100, 5000), [])
  assert.deepEqual(history.segments(samples, 4000, 100, 0, 0, 100, 5000), [])
  assert.deepEqual(history.segments(samples, 4000, NaN, 20, 0, 100, 5000), [])
  assert.deepEqual(history.segments(samples, 4000, 100, 20, 50, 50, 5000), [])
  assert.deepEqual(history.segments(samples, 4000, 100, 20, 100, 0, 5000), [])
  assert.deepEqual(history.segments(samples, NaN, 100, 20, 0, 100, 5000), [])
  assert.deepEqual(history.segments([], 4000, 100, 20, 0, 100, 5000), [])
})

test('a single sample is one point at the right edge', () => {
  const samples = history.append([], 5000, 25, false)
  assert.deepEqual(history.segments(samples, 5000, 100, 40, 0, 100, 5000), [[{ x: 100, y: 30 }]])
  assert.deepEqual(history.latest(samples), { time: 5000, value: 25, gap: false })
})

test('latest skips gap markers; summary ignores gaps and stale points', () => {
  assert.equal(history.latest([]), null)
  assert.equal(history.latest(history.append([], 1000, 1, true)), null)
  const samples = history.append(fill(3, 1000, (i) => 40 + i), 3000, null, true)
  assert.equal(history.latest(samples).value, 42)
  assert.deepEqual(history.summary(samples, 3000), { count: 3, min: 40, max: 42, latest: 42 })
  assert.deepEqual(history.summary(samples, 2000 + history.windowMs), { count: 1, min: 42, max: 42, latest: 42 })
  assert.deepEqual(history.summary(samples, 2000 + history.windowMs + 1).count, 0)
  assert.deepEqual(history.summary([], 0), { count: 0, min: null, max: null, latest: null })
})

test('auto range keeps a steady line calm and pads a moving one', () => {
  const flat = fill(30, 1000, () => 45)
  assert.deepEqual(history.autoRange(flat, 29000, 10, 0.15), { min: 40, max: 50 })
  const [line] = history.segments(flat, 29000, 100, 30, 40, 50, 5000)
  for (const p of line) assert.equal(p.y, 15, 'flat series sits mid-height')
  const rising = fill(30, 1000, (i) => 40 + i)
  const range = history.autoRange(rising, 29000, 10, 0.15)
  assert.ok(Math.abs(range.min - (40 - 29 * 0.15)) < 1e-9 && Math.abs(range.max - (69 + 29 * 0.15)) < 1e-9)
  assert.deepEqual(history.autoRange([], 0, 10, 0.15), { min: 0, max: 10 })
  assert.deepEqual(history.autoRange(flat, 29000), { min: 40, max: 50 }, 'defaults for missing options')
  assert.deepEqual(history.autoRange(flat, 29000, -3, NaN), { min: 40, max: 50 })
  assert.deepEqual(history.percentRange, { min: 0, max: 100 })
})
