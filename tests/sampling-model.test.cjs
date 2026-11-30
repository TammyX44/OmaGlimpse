const { test } = require('node:test')
const assert = require('node:assert/strict')
const model = require('../lib/SamplingModel.js')

test('sampling intervals slow down, reject invalid values, and fit QML int', () => {
  assert.equal(model.interval(2000, 3), 6000)
  for (const multiplier of [0, -5, 0.5, NaN, Infinity, undefined])
    assert.equal(model.interval(2000, multiplier), 2000)
  assert.equal(model.interval(undefined, 3), 3000)
  assert.equal(model.interval(2000, Number.MAX_VALUE), 2147483647)
})
test('lock IPC accepts only an explicit boolean answer', () => {
  assert.equal(model.lockState('true\n'), true)
  assert.equal(model.lockState('false\n'), false)
  for (const value of ['', 'Target not found.', 'not ready', '0', 'TRUE'])
    assert.equal(model.lockState(value), null)
})
test('display sampling follows the requested output or any enabled output', () => {
  const raw = JSON.stringify([
    { name: 'eDP-1', dpmsStatus: false }, { name: 'DP-1', dpmsStatus: true }
  ])
  assert.equal(model.displayState(raw, ''), true)
  assert.equal(model.displayState(raw, 'eDP-1'), false)
  assert.equal(model.displayState(raw, 'DP-1'), true)
  assert.equal(model.displayState(raw, 'absent'), null)
  assert.equal(model.displayState('[{"dpmsStatus":true,"disabled":true}]', ''), false)
  assert.equal(model.displayState('[]', ''), false)
})
test('unknown DPMS data is never converted to a fabricated off state', () => {
  for (const raw of ['', 'bad json', '{}', '[null]', '[{}]', '[{"dpmsStatus":"false"}]'])
    assert.equal(model.displayState(raw, ''), null)
  assert.equal(model.displayState('[{}, {"dpmsStatus":true}]', ''), true)
  assert.equal(model.displayState('[{}, {"dpmsStatus":false}]', ''), null)
})
test('power profile mapping uses supplied enum constants, not assumed enum numbers', () => {
  assert.equal(model.profileName(17, 17, 23, 91), 'power-saver')
  assert.equal(model.profileName(23, 17, 23, 91), 'balanced')
  assert.equal(model.profileName(91, 17, 23, 91), 'performance')
  assert.equal(model.profileName(-1, 17, 23, 91), '')
})

test('Hyprland monitor snapshots reuse displayState semantics', () => {
  const list = [
    { name: 'eDP-1', lastIpcObject: { dpmsStatus: true, disabled: false } },
    { name: 'DP-1', lastIpcObject: { dpmsStatus: false, disabled: false } },
  ]
  const snaps = model.monitorSnapshots(list)
  assert.equal(model.displayState(JSON.stringify(snaps), ''), true)
  assert.equal(model.displayState(JSON.stringify(snaps), 'eDP-1'), true)
  assert.equal(model.snapshotsIncomplete(list, snaps, ''), false)
})

test('login1 gdbus chunks yield locked hints', () => {
  assert.equal(model.lockedHintFromGdbusGet('(true,)'), true)
  assert.equal(model.lockedHintFromGdbusGet('(false,)'), false)
  const monitor = '{"body":{"LockedHint":true}}'
  assert.equal(model.lockedHintFromGdbusMonitorChunk(monitor), true)
})

test('legacy two-second polling budget reaches about 120 execs per minute', () => {
  assert.equal(model.simulateLegacySpawns(60000, 2000), 124)
})

test('event-driven idle budget stays near zero spawn churn', () => {
  const legacy = model.simulateLegacySpawns(60000, 2000)
  const quiet = model.simulateEventSpawns(60000)
  assert.ok(legacy > 100)
  assert.ok(quiet < 15)
  assert.ok(quiet < legacy / 5)
})

test('lock and display events schedule recheck within a couple seconds', () => {
  let clock = 1_000_000
  const planner = model.createSpawnPlanner({
    monitoringEnabled: true,
    mode: 'events',
    now: () => clock,
  })
  planner.onBoot()
  clock += 5000
  planner.onLockSignal()
  const lockWait = planner.responseLatencyMs('lock')
  assert.ok(lockWait !== null)
  assert.ok(lockWait <= model.FAILSAFE_MAX_MS)
  planner.onDisplaySignal()
  const displayWait = planner.responseLatencyMs('display')
  assert.ok(displayWait !== null)
  assert.ok(displayWait <= model.FAILSAFE_MAX_MS)
})

test('fallback polling backs off exponentially', () => {
  assert.equal(model.backoffDelayMs(0, 30000, 60000), 30000)
  assert.equal(model.backoffDelayMs(1, 30000, 60000), 60000)
  assert.equal(model.backoffDelayMs(9, 30000, 60000), 60000)
})
