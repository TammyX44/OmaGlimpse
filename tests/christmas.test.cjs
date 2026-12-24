const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')

global.Quickshell = { env: () => '/tmp/widgets-test' }
const christmas = require('../lib/Christmas.js')
const config = require('../lib/WidgetConfig.js')
const repo = path.join(__dirname, '..')
const read = (file) => fs.readFileSync(path.join(repo, file), 'utf8')

test('auto runs from 1 December to 6 January', () => {
  const on = [[2026, 11, 1], [2026, 11, 25], [2026, 11, 31], [2027, 0, 1], [2027, 0, 6]]
  const off = [[2026, 10, 30], [2027, 0, 7], [2027, 5, 15]]
  for (const [y, m, d] of on) assert.equal(christmas.isActive('auto', new Date(y, m, d, 23, 59)), true, `${y}-${m + 1}-${d}`)
  for (const [y, m, d] of off) assert.equal(christmas.isActive('auto', new Date(y, m, d)), false, `${y}-${m + 1}-${d}`)
  assert.equal(christmas.isActive('auto', new Date(NaN)), false)
  assert.equal(christmas.isActive('auto', undefined), false)
})

test('on and off ignore the date, and unknown values mean auto', () => {
  const july = new Date(2026, 6, 1), xmas = new Date(2026, 11, 25)
  assert.equal(christmas.isActive('on', july), true)
  assert.equal(christmas.isActive('off', xmas), false)
  for (const bad of ['', 'yes', null, undefined, {}, 1]) assert.equal(christmas.normalizeMode(bad), 'auto')
})

test('the setting is saved with the other global settings and cleaned on load', () => {
  assert.equal(config.defaultConfig().global.christmas, 'auto')
  for (const mode of christmas.MODES)
    assert.equal(config.parseConfig(JSON.stringify({ global: { christmas: mode } })).global.christmas, mode)
  for (const bad of ['"always"', '7', 'null', '[]', '{}'])
    assert.equal(config.parseConfig(`{"global":{"christmas":${bad}}}`).global.christmas, 'auto')
  assert.equal(config.parseConfig('{"global":{"cardRadius":12}}').global.christmas, 'auto')
  assert.match(read('Widgets.qml'), /key === "christmas"\)/)
  assert.match(read('settings/SettingsPanel.qml'), /globalConfigChanged\("christmas", value\)/)
})

test('every widget has its own garland, and every image it asks for exists', () => {
  const names = config.allWidgetIds().map(christmas.garlandName)
  assert.equal(new Set(names).size, config.allWidgetIds().length)
  for (const id of config.allWidgetIds())
    for (const name of [christmas.garlandName(id), christmas.pieceName('end', id), christmas.pieceName('more', id)]) {
      const file = path.join(repo, 'assets/christmas', name)
      assert.ok(fs.existsSync(file), name)
      // PNG header: every piece shares the artwork height, two pixels per unit.
      assert.equal(fs.readFileSync(file).readUInt32BE(20), 220, name)
    }
  assert.ok(fs.existsSync(path.join(repo, 'assets/christmas/scene-media.png')))
  assert.equal(christmas.garlandName('unknown'), '')
})

test('the garland reaches both corners at any card size without gaps', () => {
  for (const id of config.allWidgetIds())
    for (const w of [120, 200, 400, 719, 720, 760, 1300, 3840])
      for (const h of [56, 110, 200, 860]) {
        const fit = christmas.garlandLayout(id, w, h)
        assert.ok(fit.scale >= 0.4 && fit.scale <= 1)
        assert.ok(Math.abs(fit.x + fit.width - (w + 30 * fit.scale)) < 0.01, 'ends at the right corner')
        assert.ok(fit.cut >= fit.endX, 'the end piece overlaps the garland')
        let reach = 720 * fit.scale
        for (const x of fit.more) { assert.ok(x <= reach, `gap at ${x} on ${w}`); reach = x + 620 * fit.scale }
        assert.ok(reach >= fit.cut - 0.01, `${id} ${w}x${h}: garland stops at ${reach}, needs ${fit.cut}`)
      }
  assert.equal(christmas.garlandLayout('media', 0, 100).width, 0)
  assert.equal(christmas.garlandLayout('media', NaN, 100).more.length, 0)
})

test('decorations never take input and never run on a timer', () => {
  for (const file of ['components/ChristmasTrim.qml', 'widgets/MediaWinterScene.qml'])
    assert.doesNotMatch(read(file), /MouseArea|TapHandler|HoverHandler|DragHandler|Timer|loops|FrameAnimation|Canvas/, file)
})
