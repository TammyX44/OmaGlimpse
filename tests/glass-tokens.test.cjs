const { test } = require('node:test')
const assert = require('node:assert/strict')

global.Quickshell = { env: () => '/tmp/widgets-test' }
const glass = require('../lib/GlassTokens.js')
const config = require('../lib/WidgetConfig.js')

test('style and strength normalization match the settings contract', () => {
  assert.deepEqual(glass.STYLES, ['flat', 'frosted', 'liquid'])
  assert.equal(glass.normalizeStyle('flat'), 'flat')
  assert.equal(glass.normalizeStyle('frosted'), 'frosted')
  assert.equal(glass.normalizeStyle('liquid'), 'liquid')
  assert.equal(glass.normalizeStyle('Frosted'), 'frosted')
  assert.equal(glass.normalizeStyle('mirrored'), 'frosted')
  assert.equal(glass.normalizeStyle(''), 'frosted')
  assert.equal(glass.normalizeStrength(-1), 0)
  assert.equal(glass.normalizeStrength(101), 100)
  assert.equal(glass.normalizeStrength('55'), 55)
  assert.equal(glass.normalizeStrength('bad'), 55)
})

test('config defaults and migration use the same glass tokens', () => {
  assert.equal(config.defaultConfig().global.cardStyle, glass.DEFAULT_STYLE)
  assert.equal(config.defaultConfig().global.materialStrength, glass.DEFAULT_STRENGTH)
  assert.equal(config.parseConfig('{"global":{"blurEnabled":false}}').global.cardStyle, glass.STYLE_FLAT)
  assert.equal(config.parseConfig('{"global":{"blurIntensity":80}}').global.materialStrength, 80)
})

test('tint keeps a readability floor and responds monotonically to strength', () => {
  assert.equal(glass.tintOpacity('flat', false, 100), 0)
  for (const lightTheme of [false, true]) {
    for (const style of ['frosted', 'liquid']) {
      const zero = glass.tintOpacity(style, lightTheme, 0)
      const mid = glass.tintOpacity(style, lightTheme, 55)
      const full = glass.tintOpacity(style, lightTheme, 100)
      assert.ok(zero >= 0.38, `${style} has a no-blur readability floor`)
      assert.ok(zero < mid && mid < full, `${style} tint increases with strength`)
      assert.ok(full <= 0.70, `${style} does not become opaque`)
    }
    assert.ok(glass.tintOpacity('frosted', lightTheme, 55) > glass.tintOpacity('liquid', lightTheme, 55),
      'liquid is the clearer variant at the same strength')
  }
  assert.ok(glass.tintOpacity('frosted', true, 55) > glass.tintOpacity('frosted', false, 55),
    'light glass needs more tint for dark text')
})

test('edge, highlight, noise and alert tokens stay restrained', () => {
  assert.equal(glass.edge.width, 1)
  assert.ok(glass.edge.frostedDark <= 0.16)
  assert.ok(glass.edge.frostedLight <= 0.26)
  assert.ok(glass.edge.liquidDark <= 0.20)
  assert.ok(glass.edge.liquidLight <= 0.30)
  assert.ok(glass.light.frostedTop < glass.light.liquidTop)
  assert.equal(glass.noiseAlpha, 0, 'no extra QML noise layer costs frames')
  assert.equal(glass.alert.warnTintAlpha, 0.04)
  assert.equal(glass.alert.criticalTintAlpha, 0.07)
  assert.equal(glass.alert.dotSize, 6)
  assert.equal(glass.alert.dotInset, 10)
  assert.equal(glass.alert.compactDotInset, 6)
  assert.equal(glass.alert.compactHeight, 80)
})
