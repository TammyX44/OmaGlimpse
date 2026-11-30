const { test } = require('node:test')
const assert = require('node:assert/strict')
global.Quickshell = { env: () => '/tmp/widgets-test' }
const config = require('../lib/WidgetConfig.js')
const theme = require('../lib/WidgetTheme.js')

test('battery power defaults on and explicit false survives', () => {
  assert.equal(config.defaultConfig().widgets.battery.showPower, true)
  assert.equal(config.parseConfig('{"widgets":{"battery":{"showPower":false}}}').widgets.battery.showPower, false)
  assert.equal(config.defaultConfig().widgets.battery.gaugeDiameter, 94)
  assert.equal(config.defaultConfig().widgets.temperature.unit, 'celsius')
  assert.equal(config.parseConfig('{"widgets":{"temperature":{"unit":"fahrenheit"}}}').widgets.temperature.unit, 'fahrenheit')
  assert.equal(config.parseConfig('{"widgets":{"temperature":{"unit":"kelvin"}}}').widgets.temperature.unit, 'celsius')
})
test('legacy global keys migrate before default merge', () => {
  assert.equal(config.parseConfig('{"cardRadius":0}').global.cardRadius, 0)
  assert.equal(config.parseConfig('{"blurIntensity":80}').global.materialStrength, 80)
  assert.equal(config.parseConfig('{"blurIntensity":80,"global":{"blurIntensity":30}}').global.materialStrength, 30)
  assert.equal(config.parseConfig('{"blurEnabled":false}').global.cardStyle, 'flat')
})

test('blur settings migrate to card style and material strength exactly once', () => {
  const migrated = config.parseConfig('{"global":{"blurEnabled":false,"blurIntensity":82,"cardRadius":12},"widgets":{"battery":{"cardWidth":280}}}')
  assert.equal(migrated.global.cardStyle, 'flat')
  assert.equal(migrated.global.materialStrength, 82)
  assert.equal(migrated.global.cardRadius, 12)
  assert.equal(migrated.widgets.battery.cardWidth, 280)
  assert.equal(Object.hasOwn(migrated.global, 'blurEnabled'), false)
  assert.equal(Object.hasOwn(migrated.global, 'blurIntensity'), false)

  const explicit = config.parseConfig('{"global":{"blurEnabled":false,"cardStyle":"liquid","materialStrength":35}}')
  assert.equal(explicit.global.cardStyle, 'liquid', 'an explicit new style beats the legacy blur switch')
  assert.equal(explicit.global.materialStrength, 35)

  const defaults = config.defaultConfig()
  assert.equal(defaults.global.cardStyle, 'frosted')
  assert.equal(defaults.global.materialStrength, 55)
  assert.equal(config.parseConfig('{}').global.cardStyle, 'frosted')
  assert.equal(config.parseConfig('{"global":{"cardStyle":"mirrored","materialStrength":400}}').global.cardStyle, 'frosted')
  assert.equal(config.parseConfig('{"global":{"materialStrength":400}}').global.materialStrength, 100)
  assert.equal(config.parseConfig('{"global":{"materialStrength":-2}}').global.materialStrength, 0)
})
test('parse result rejects malformed configuration rather than replacing it', () => {
  for (const raw of ['{', '[]', 'null', '{"global":[]}', '{"widgets":{"battery":false}}'])
    assert.equal(config.parseConfigResult(raw).ok, false, raw)
})
test('normalizes numbers and strips prototype keys without polluting objects', () => {
  const cfg = config.parseConfig('{"__proto__":{"polluted":true},"widgets":{"battery":{"cardWidth":-50,"gaugeDiameter":900,"refreshInterval":1,"showPower":"false"}}}')
  assert.equal(cfg.widgets.battery.cardWidth, 120, 'a corrupt width falls back to the readable minimum')
  assert.equal(cfg.widgets.battery.gaugeDiameter, 100)
  assert.equal(cfg.widgets.battery.refreshInterval, 500)
  assert.equal(cfg.widgets.battery.showPower, true)
  assert.equal(Object.hasOwn(cfg, '__proto__'), false)
  assert.equal({}.polluted, undefined)
})
test('custom colors accept only supported six/eight digit hex values', () => {
  assert.equal(theme.normalizeHex('#7aa2f7'), '#7aa2f7')
  assert.equal(theme.normalizeHex('  #7AA2F7cc  '), '#7AA2F7cc')
  for (const value of ['', '#fff', '#12345', '#123456789', 'red', null, undefined])
    assert.equal(theme.normalizeHex(value), '', String(value))
})

test('oversized configuration is rejected before JSON parsing', () => {
  const raw = '{"a":"' + 'x'.repeat(256 * 1024) + '"}'
  const result = config.parseConfigResult(raw)
  assert.equal(result.ok, false)
  assert.match(result.error, /size limit/)
})

test('positions, network interface and mount lists are bounded', () => {
  const cfg = config.parseConfig(JSON.stringify({ widgets: {
    battery: { x: 1e30, y: -40 },
    networkSpeed: { interface: 'very-long-interface-name' },
    diskUsage: { mounts: ['/a', '/a', '/b\n', 'relative', ...Array.from({length: 40}, (_, i) => '/m' + i)] }
  }}))
  assert.equal(cfg.widgets.battery.x, 100000)
  assert.equal(cfg.widgets.battery.y, -1)
  assert.equal(cfg.widgets.networkSpeed.interface, 'auto')
  assert.deepEqual(cfg.widgets.diskUsage.mounts.slice(0, 2), ['/a', '/b'])
  assert.equal(cfg.widgets.diskUsage.mounts.length, 32)
  assert.equal(config.parseConfig('{"widgets":{"networkSpeed":{"interface":"wlan0"}}}').widgets.networkSpeed.interface, 'wlan0')
})
