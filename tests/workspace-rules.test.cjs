const { test } = require('node:test')
const assert = require('node:assert/strict')
global.Quickshell = { env: () => '/tmp/widgets-test' }
const Rules = require('../lib/WorkspaceRules.js')
const Config = require('../lib/WidgetConfig.js')

test('parse reads numbers and ranges and tolerates spaces and separators', () => {
  assert.deepEqual(Rules.parse('1, 3-5'), [1, 3, 4, 5])
  assert.deepEqual(Rules.parse('  1,3 - 5  '), [1, 3, 4, 5])
  assert.deepEqual(Rules.parse('1 3 5'), [1, 3, 5])
  assert.deepEqual(Rules.parse('4;2,,2'), [2, 4])
  assert.deepEqual(Rules.parse('5-3'), [3, 4, 5])
  assert.deepEqual(Rules.parse('2–4'), [2, 3, 4])
  assert.deepEqual(Rules.parse('7'), [7])
  assert.deepEqual(Rules.parse(7), [7])
})

test('parse drops junk instead of throwing', () => {
  assert.deepEqual(Rules.parse(''), [])
  assert.deepEqual(Rules.parse('all'), [])
  assert.deepEqual(Rules.parse('1, x, 3'), [1, 3])
  assert.deepEqual(Rules.parse('0, 100, -1, 1.5, 3-'), [])
  assert.deepEqual(Rules.parse('1-200'), [])
  assert.deepEqual(Rules.parse('99, 98'), [98, 99])
  for (const bad of [null, undefined, {}, [], NaN, true, () => 1, Symbol.iterator.toString()])
    assert.deepEqual(Rules.parse(bad), [])
  assert.doesNotThrow(() => Rules.parse('9'.repeat(100000)))
  assert.deepEqual(Rules.parse('1-99').length, 99)
})

test('inspect reports what it did not understand', () => {
  assert.deepEqual(Rules.inspect('1, abc, 3').rejected, ['abc'])
  assert.deepEqual(Rules.inspect('1, 3').rejected, [])
  assert.ok(Rules.inspect('a b c d e f g h i j k l').rejected.length <= 8)
})

test('format collapses runs of three or more', () => {
  assert.equal(Rules.format([1, 3, 4, 5]), '1, 3-5')
  assert.equal(Rules.format([1, 2]), '1, 2')
  assert.equal(Rules.format([1, 2, 3]), '1-3')
  assert.equal(Rules.format([5, 1, 3, 4, 3]), '1, 3-5')
  assert.equal(Rules.format([1, 2, 3, 7, 9, 10, 11, 12]), '1-3, 7, 9-12')
  assert.equal(Rules.format([]), '')
  assert.equal(Rules.format(null), '')
  assert.equal(Rules.format(['x', 0, 100, -3, 4]), '4')
})

test('parse and format round-trip', () => {
  for (const list of [[], [1], [1, 2], [2, 4, 6], [1, 2, 3, 4, 10], [98, 99]])
    assert.deepEqual(Rules.parse(Rules.format(list)), list)
})

test('visibleOn: empty rule shows everywhere', () => {
  for (const id of [1, 5, 99, -1, null, undefined]) {
    assert.equal(Rules.visibleOn([], id), true)
    assert.equal(Rules.visibleOn(undefined, id), true)
    assert.equal(Rules.visibleOn(null, id), true)
  }
})

test('visibleOn: a rule follows the active workspace', () => {
  assert.equal(Rules.visibleOn([1, 3], 1), true)
  assert.equal(Rules.visibleOn([1, 3], 3), true)
  assert.equal(Rules.visibleOn([1, 3], 2), false)
  assert.equal(Rules.visibleOn([4], 1), false)
})

test('visibleOn: an unknown active workspace never hides a card', () => {
  for (const unknown of [-1, 0, null, undefined, NaN, 'x', '', -98, -1337, 2.5, Infinity, {}, []])
    assert.equal(Rules.visibleOn([4], unknown), true)
})

test('visibleOn: a normal workspace above 99 is known, so a rule hides the card there', () => {
  assert.equal(Rules.visibleOn([6], 100), false)
  assert.equal(Rules.visibleOn([6], 250), false)
  assert.equal(Rules.visibleOn([], 100), true)
  assert.equal(Rules.visibleOn([1, 3, 4, 5], 2), false)
  assert.equal(Rules.visibleOn([1, 3, 4, 5], 6), false)
  for (const id of [1, 3, 4, 5]) assert.equal(Rules.visibleOn(Rules.parse('1, 3-5'), id), true)
})

test('normalize bounds ids and count and never throws', () => {
  assert.deepEqual(Rules.normalize([5, 1, 3, 3, 1.5, 0, -2, 100, '4', null, NaN, Infinity]), [1, 3, 5])
  assert.deepEqual(Rules.normalize('1,2'), [])
  assert.deepEqual(Rules.normalize({ length: 3 }), [])
  const many = Array.from({ length: 5000 }, (_, i) => i + 1)
  assert.ok(Rules.normalize(many).length <= Rules.MAX_COUNT)
})

test('config keeps the workspaces key optional and sanitised', () => {
  const none = Config.parseConfig('{}')
  for (const id of Config.allWidgetIds()) {
    assert.equal('workspaces' in none.widgets[id], false)
    assert.deepEqual(Config.widgetWorkspaces(none, id), [])
  }
  const cfg = Config.parseConfig(JSON.stringify({ widgets: {
    media: { workspaces: [4, 4, 1, 'x', 200, 2.5] },
    battery: { workspaces: 'nope' },
    topProcesses: { workspaces: null },
    diskUsage: { workspaces: [] } } }))
  assert.deepEqual(cfg.widgets.media.workspaces, [1, 4])
  assert.deepEqual(cfg.widgets.battery.workspaces, [])
  assert.deepEqual(cfg.widgets.topProcesses.workspaces, [])
  assert.deepEqual(Config.widgetWorkspaces(cfg, 'media'), [1, 4])
  assert.deepEqual(Config.widgetWorkspaces(cfg, 'nothing'), [])
  assert.deepEqual(Config.widgetWorkspaces(null, 'media'), [])
})

test('config and rules sanitise the same way', () => {
  const samples = [[3, 1, 2], [1, 1, 1], [0, 100, 5], ['1', 2], [1.5], [], [99, 1, 50, 50]]
  for (const sample of samples) {
    const cfg = Config.parseConfig(JSON.stringify({ widgets: { media: { workspaces: sample } } }))
    assert.deepEqual(cfg.widgets.media.workspaces, Rules.normalize(sample))
  }
})

test('lists that crossed a QML signal (array-like objects) still count', () => {
  const sequence = { length: 3, 0: 4, 1: 1, 2: 4 }
  assert.deepEqual(Rules.normalize(sequence), [1, 4])
  assert.deepEqual(Rules.format(sequence), '1, 4')
  assert.equal(Rules.visibleOn(sequence, 4), true)
  assert.equal(Rules.visibleOn(sequence, 2), false)
  const cfg = Config.parseConfig(JSON.stringify({ widgets: { media: { workspaces: [2] } } }))
  cfg.widgets.media.workspaces = sequence
  assert.deepEqual(Config.widgetWorkspaces(cfg, 'media'), [1, 4])
  assert.deepEqual(Rules.normalize({ length: -1 }), [])
  assert.deepEqual(Rules.normalize({ length: 'x' }), [])
})
