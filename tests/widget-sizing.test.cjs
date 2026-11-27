const { test } = require('node:test')
const assert = require('node:assert/strict')
const Sizing = require('../lib/WidgetSizing.js')

test('Auto height preserves the natural card footprint', () => {
  for (const natural of [110, 180, 237.5, 640]) {
    for (const requested of [0, undefined, null, '', NaN, Infinity, false, true, {}])
      assert.equal(Sizing.cardHeight(requested, natural), natural)
  }
})

test('manual height enlarges independently and refuses to crop dynamic content', () => {
  assert.equal(Sizing.cardHeight(360, 180), 360)
  assert.equal(Sizing.cardHeight(80, 180), 180)
  assert.equal(Sizing.cardHeight(360, 420), 420)
  assert.equal(Sizing.cardHeight(360, 180), 360)
  assert.equal(Sizing.cardHeight(360.6, 180), 361)
  assert.equal(Sizing.cardHeight(5000, 180), 5000, 'no fixed cap: the screen is the limit')
  assert.equal(Sizing.cardHeight(99999, 180), 8192, 'only a corrupt value is held to the safety ceiling')
  assert.equal(Sizing.cardHeight(-1, 40), 56)
  assert.equal(Sizing.cardHeight(1000, 1400), 1400)
})

test('adaptive cards can shrink below the full layout without ignoring their compact floor', () => {
  assert.equal(Sizing.cardHeight(100, 180, 100), 100)
  assert.equal(Sizing.cardHeight(80, 180, 100), 100)
  assert.equal(Sizing.cardHeight(0, 180, 100), 180)
  assert.equal(Sizing.cardHeight(120, 640, 80), 120)
  assert.equal(Sizing.cardHeight(1000, 1400, 80), 1000)
  assert.equal(Sizing.cardHeight(70, 180, 60), 70, 'a small floor is honoured')
})

test('ring diameter grows with the room beyond the Auto width, from the configured size', () => {
  // Cards no wider than Auto keep today's min(configured, room).
  assert.equal(Sizing.ringDiameter(110, 110, 110), 110)
  assert.equal(Sizing.ringDiameter(110, 80, 110), 80)
  assert.equal(Sizing.ringDiameter(110, 20, 110, 40), 40)
  // Each extra pixel of room adds a pixel to the ring.
  assert.equal(Sizing.ringDiameter(110, 136, 110), 136)
  // A small Auto width floor (Battery) must not make a card at Auto width jump.
  assert.equal(Sizing.ringDiameter(100, 212, 212, 0), 100)
  assert.equal(Sizing.ringDiameter(100, 262, 212, 0), 150)
  // Capped at twice the configured diameter, and never past the ceiling.
  assert.equal(Sizing.ringDiameter(60, 400, 60), 120)
  assert.equal(Sizing.ringDiameter(160, 400, 160), 320)
  assert.equal(Sizing.ringCap(160), 320)
  assert.equal(Sizing.ringCap(100), 200)
  assert.equal(Sizing.ringCap(250), 400, 'twice the setting is held to the ceiling')
  assert.equal(Sizing.ringCap(500), 500, 'a configured size above the ceiling is never reduced')
  // Bad input falls back to the floor instead of NaN.
  assert.equal(Sizing.ringDiameter(NaN, NaN, NaN), 40)
  assert.equal(Sizing.ringDiameter(undefined, 100, 100), 40)
})
