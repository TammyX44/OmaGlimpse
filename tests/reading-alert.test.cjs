const test = require('node:test')
const assert = require('node:assert/strict')
const A = require('../lib/ReadingAlert.js')

const cpu = A.spec('cpu')
const battery = A.spec('battery')
const temp = A.spec('temperature')

// Feed one reading per second; returns the level after each.
function run(values, s, start = 0, state = A.initial()) {
  const levels = []
  values.forEach((v, i) => { state = A.step(state, v, start + i * 1000, s); levels.push(state.level) })
  return { levels, state }
}

test('levels and hysteresis for a high-is-bad reading', () => {
  assert.equal(A.levelFor(50, cpu, 0), 0)
  assert.equal(A.levelFor(85, cpu, 0), 1)
  assert.equal(A.levelFor(95, cpu, 0), 2)
  assert.equal(A.levelFor(82, cpu, 1), 1, 'kept inside the margin')
  assert.equal(A.levelFor(80, cpu, 1), 0, 'released once past the margin')
  assert.equal(A.levelFor(92, cpu, 2), 2)
  assert.equal(A.levelFor(90, cpu, 2), 1)
  assert.equal(A.levelFor(NaN, cpu, 2), 0)
  assert.equal(A.levelFor(null, cpu, 0), 0)
})

test('low battery is the other way round', () => {
  assert.equal(A.levelFor(50, battery, 0), 0)
  assert.equal(A.levelFor(20, battery, 0), 1)
  assert.equal(A.levelFor(9, battery, 0), 2)
  assert.equal(A.levelFor(21, battery, 1), 1)
  assert.equal(A.levelFor(22, battery, 1), 0)
})

test('a brief spike stays quiet', () => {
  const { levels } = run([20, 99, 99, 99, 99, 30, 99, 99, 30, 20], cpu)
  assert.deepEqual(levels, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
})

test('a sustained reading warms after the hold time, once', () => {
  const { levels, state } = run([20, 90, 90, 90, 90, 90, 90, 90], cpu)
  // 90 first seen at t=1000; 5 s later (t=6000, index 6) it is shown.
  assert.deepEqual(levels, [0, 0, 0, 0, 0, 0, 1, 1])
  assert.equal(state.dueAt, 0)
})

test('rising from amber to red waits only from when it first rose', () => {
  // 90 from t=1000, 99 from t=3000: red is due 5 s after the first rise.
  const { levels } = run([20, 90, 90, 99, 99, 99, 99, 99], cpu)
  assert.deepEqual(levels, [0, 0, 0, 0, 0, 0, 2, 2])
})

test('recovery settles back after the release time with hysteresis', () => {
  let { state } = run([99, 99, 99, 99, 99, 99], cpu)
  assert.equal(state.level, 2)
  // 91 is inside the red margin (95 - 5): stays red however long.
  let r = run([91, 91, 91, 91, 91, 91], cpu, 6000, state)
  assert.deepEqual(r.levels, [2, 2, 2, 2, 2, 2])
  // 50: below everything; shown after 3 s of recovery.
  r = run([50, 50, 50, 50, 50], cpu, 12000, r.state)
  assert.deepEqual(r.levels, [2, 2, 2, 0, 0])
})

test('a reading hovering on the threshold never flickers', () => {
  let state = A.initial()
  const levels = []
  for (let i = 0; i < 60; i++) {
    state = A.step(state, i % 2 ? 86 : 83, i * 1000, cpu)
    levels.push(state.level)
  }
  const changes = levels.filter((l, i) => i > 0 && l !== levels[i - 1]).length
  assert.ok(changes <= 1, 'at most one change: ' + levels.join(''))
})

test('dueAt says when a pending change lands without new readings', () => {
  let s = A.step(A.initial(), 90, 1000, cpu)
  assert.equal(s.level, 0)
  assert.equal(s.dueAt, 6000)
  s = A.step(s, 90, 6000, cpu)
  assert.equal(s.level, 1)
  assert.equal(s.dueAt, 0)
  // Battery events can be minutes apart: the same value re-stepped at dueAt lands.
  let b = A.step(A.initial(), 15, 0, battery)
  assert.equal(b.dueAt, A.holdMs)
  b = A.step(b, 15, b.dueAt, battery)
  assert.equal(b.level, 1)
})

test('no reading drops a pending change and keeps the shown level', () => {
  let s = A.step(A.initial(), 99, 0, cpu)
  s = A.step(s, null, 2000, cpu)
  assert.equal(s.level, 0); assert.equal(s.dueAt, 0)
  s = A.step(s, 99, 3000, cpu)
  assert.equal(s.dueAt, 8000, 'the wait starts again')
  let red = run([99, 99, 99, 99, 99, 99], cpu).state
  red = A.step(red, NaN, 7000, cpu)
  assert.equal(red.level, 2)
})

test('custom timing and bad input never throw', () => {
  let s = A.step(A.initial(), 99, 0, cpu, { holdMs: 0 })
  assert.equal(s.level, 2)
  s = A.step(s, 0, 10, cpu, { releaseMs: 0 })
  assert.equal(s.level, 0)
  for (const bad of [undefined, null, {}, { level: 'x' }])
    assert.equal(A.step(bad, 50, 0, cpu).level, 0)
  assert.equal(A.step(A.initial(), 99, NaN, cpu).level, 0)
  assert.equal(A.step(A.initial(), 99, 0, null).level, 0)
})

test('temperature red matches the card\'s Critical label', () => {
  assert.equal(temp.critical, 85)
  assert.equal(A.levelFor(85, temp, 0), 2)
  assert.equal(A.levelFor(80, temp, 0), 1)
  assert.equal(A.levelFor(70, temp, 0), 0)
})

test('worst of several readings', () => {
  assert.equal(A.worst([0, 1, 0]), 1)
  assert.equal(A.worst([2, 1]), 2)
  assert.equal(A.worst([]), 0)
  assert.equal(A.worst(null), 0)
  assert.equal(A.worst([NaN, 7]), 2)
})

test('switches: global and per card, on unless explicitly off', () => {
  assert.equal(A.enabledFor({}, 'cpu'), true)
  assert.equal(A.enabledFor({ global: {}, widgets: { systemMonitor: {} } }, 'systemMonitor'), true)
  assert.equal(A.enabledFor({ global: { readingAlerts: false }, widgets: {} }, 'systemMonitor'), false)
  assert.equal(A.enabledFor({ global: { readingAlerts: true }, widgets: { battery: { readingAlert: false } } }, 'battery'), false)
  assert.equal(A.enabledFor({ widgets: { battery: { readingAlert: true } } }, 'battery'), true)
  assert.equal(A.supports('systemMonitor'), true)
  assert.equal(A.supports('media'), false)
})

test('config: older files turn the highlight on; explicit choices are kept', () => {
  global.Quickshell = global.Quickshell || { env: () => '/tmp/widgets-test' }
  const Config = require('../lib/WidgetConfig.js')
  const old = Config.parseConfig(JSON.stringify({ widgets: { systemMonitor: { enabled: true } }, global: { cardRadius: 12 } }))
  assert.equal(old.global.readingAlerts, true)
  assert.equal(A.enabledFor(old, 'systemMonitor'), true)
  const off = Config.parseConfig(JSON.stringify({ global: { readingAlerts: false }, widgets: { battery: { readingAlert: false } } }))
  assert.equal(off.global.readingAlerts, false)
  assert.equal(off.widgets.battery.readingAlert, false)
  const card = Config.parseConfig(JSON.stringify({ widgets: { battery: { readingAlert: false }, temperature: { readingAlert: 'yes' } } }))
  assert.equal(A.enabledFor(card, 'battery'), false)
  assert.equal(card.widgets.temperature.readingAlert, true)
  assert.equal(A.enabledFor(card, 'temperature'), true)
  assert.equal(Config.defaultConfig().global.readingAlerts, true)
})
