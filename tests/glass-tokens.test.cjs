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
      assert.ok(zero >= (lightTheme ? 0.54 : 0.22), `${style} keeps the contrast floor`)
      assert.ok(zero < mid && mid < full, `${style} tint increases with strength`)
      assert.ok(full - zero >= 0.30, `${style} tint span is visible (${full - zero})`)
      assert.ok(full <= 0.92, `${style} does not become opaque`)
      let previous = -1
      for (let strength = 0; strength <= 100; strength += 5) {
        const alpha = glass.tintOpacity(style, lightTheme, strength)
        assert.ok(alpha >= previous, `${style} tint steps down at ${strength}`)
        previous = alpha
      }
    }
    assert.ok(glass.tintOpacity('frosted', lightTheme, 55) > glass.tintOpacity('liquid', lightTheme, 55),
      'liquid is the clearer variant at the same strength')
  }
  assert.ok(glass.tintOpacity('frosted', true, 55) > glass.tintOpacity('frosted', false, 55),
    'light glass needs more tint for dark text')
})

test('plate blur radius tracks strength from crisp to heavy frost', () => {
  assert.equal(glass.plateBlurRadius(0), 0)
  assert.ok(glass.plateBlurRadius(100) - glass.plateBlurRadius(0) >= 24)
  assert.equal(glass.plateBlurRadius(100), glass.BLUR_MAX)
  let previous = -1
  for (let strength = 0; strength <= 100; strength += 5) {
    const radius = glass.plateBlurRadius(strength)
    assert.ok(radius >= previous, `blur steps down at ${strength}`)
    previous = radius
  }
  assert.ok(glass.emphasis(0) < glass.emphasis(55) && glass.emphasis(55) < glass.emphasis(100))
  assert.ok(Math.abs(glass.emphasis(55) - 1) < 0.08, 'the default strength stays near the previous edge weight')
})

test('edge, highlight, noise and alert tokens stay restrained', () => {
  assert.equal(glass.edge.width, 1)
  assert.ok(glass.edge.frostedDark <= 0.16)
  assert.ok(glass.edge.frostedLight <= 0.42)
  assert.ok(glass.edge.liquidDark <= 0.20)
  assert.ok(glass.edge.liquidLight <= 0.46)
  assert.ok(glass.light.frostedTop < glass.light.liquidTop)
  assert.equal(glass.noiseAlpha, 0, 'no extra QML noise layer costs frames')
  assert.equal(glass.alert.warnTintAlpha, 0.04)
  assert.equal(glass.alert.criticalTintAlpha, 0.07)
  assert.equal(glass.alert.dotSize, 6)
  assert.equal(glass.alert.dotInset, 10)
  assert.equal(glass.alert.compactDotInset, 6)
  assert.equal(glass.alert.compactHeight, 80)
})


test('light material text tokens meet contrast targets on white and mid-grey backdrops', () => {
  function hex(value) {
    return {
      r: parseInt(value.slice(1, 3), 16) / 255,
      g: parseInt(value.slice(3, 5), 16) / 255,
      b: parseInt(value.slice(5, 7), 16) / 255
    }
  }
  // Catppuccin Latte is deliberately soft; it is the hard case among the light
  // themes used for visual review. Card text uses the token-scaled ink colour.
  const themeBackground = hex('#eff1f5')
  const themeForeground = hex('#4c4f69')
  const ink = {
    r: themeForeground.r * glass.lightText.inkScale,
    g: themeForeground.g * glass.lightText.inkScale,
    b: themeForeground.b * glass.lightText.inkScale
  }
  for (const style of ['frosted', 'liquid']) {
    const alpha = glass.tintOpacity(style, true, 50)
    for (const backdropHex of ['#ffffff', '#808080']) {
      const surface = glass.composite(themeBackground, hex(backdropHex), alpha)
      const primary = glass.contrastRatio(ink, surface)
      const secondaryInk = glass.composite(ink, surface, glass.lightText.secondaryAlpha)
      const secondary = glass.contrastRatio(secondaryInk, surface)
      assert.ok(primary >= 7, `${style} primary on ${backdropHex}: ${primary}`)
      assert.ok(secondary >= 4.5, `${style} secondary on ${backdropHex}: ${secondary}`)
    }
  }
  assert.ok(glass.lightText.trackAlpha >= 0.20, 'light gauge tracks remain visible')
  assert.ok(glass.lightEdge.outerFrosted >= 0.08 && glass.lightEdge.outerFrosted <= 0.12)
  assert.ok(glass.lightEdge.outerLiquid >= 0.08 && glass.lightEdge.outerLiquid <= 0.12)
})
