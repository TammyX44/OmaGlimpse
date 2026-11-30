const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')

test('IPC-driven layout presets are allow-listed before any undo or save work', () => {
  const source = fs.readFileSync('Widgets.qml', 'utf8')
  const apply = source.indexOf('function applyPreset(preset)')
  assert.notEqual(apply, -1)
  assert.ok(source.slice(apply, apply + 260).includes('["spread", "left", "right", "top", "bottom", "center"].indexOf(preset) === -1'))
})
