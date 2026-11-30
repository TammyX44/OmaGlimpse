const fs = require('fs')
const path = require('path')
const { test } = require('node:test')
const assert = require('node:assert/strict')

const liquid = require('../lib/LiquidGlass.js')

test('rounded-rect sdf is negative inside, near zero on the edge, positive outside', () => {
  const w = 200, h = 110, r = 18
  const center = liquid.roundedRectSdf(w / 2, h / 2, w, h, r)
  assert.ok(center < -20, `center should be well inside, got ${center}`)
  const top = liquid.roundedRectSdf(w / 2, 0, w, h, r)
  assert.ok(Math.abs(top) < 0.6, `top midpoint should lie on the outline, got ${top}`)
  const outside = liquid.roundedRectSdf(-4, -4, w, h, r)
  assert.ok(outside > 0, `outside corner should be positive, got ${outside}`)
  const corner = liquid.roundedRectSdf(0, 0, w, h, r)
  assert.ok(corner > 0, 'square corner of a rounded rect is outside the shape')
})

test('edge normal points outward and displacement points inward', () => {
  const w = 420, h = 260, r = 18
  const top = liquid.displacement(w / 2, 2, w, h, r, 100)
  assert.ok(top.ny < -0.9, `top outward normal should point up, got ${top.ny}`)
  assert.ok(top.dy > 0, 'top edge samples downward, toward the interior')
  assert.ok(Math.abs(top.dx) < 0.5, 'top midpoint has no horizontal shift')
  const left = liquid.displacement(2, h / 2, w, h, r, 100)
  assert.ok(left.nx < -0.9)
  assert.ok(left.dx > 0, 'left edge samples toward the interior')
  const corner = liquid.sdfNormal(8, 8, w, h, r)
  assert.ok(corner.x < -0.4 && corner.y < -0.4, 'top-left bevel faces up-left')
})

test('refraction is confined to the edge band and the interior is undistorted', () => {
  const w = 420, h = 260, r = 18
  const band = liquid.bandWidth(w, h)
  assert.ok(band >= liquid.BAND_MIN && band <= liquid.BAND_MAX, `band ${band}`)
  assert.ok(band <= Math.min(w, h) * 0.25)
  const rim = liquid.displacement(w / 2, 2, w, h, r, 55)
  assert.ok(rim.weight > 0.5, 'rim is inside the lens band')
  const interior = liquid.displacement(w / 2, h / 2, w, h, r, 100)
  assert.equal(interior.dx, 0)
  assert.equal(interior.dy, 0)
  assert.equal(interior.weight, 0)
  const past = liquid.displacement(w / 2, band + 4, w, h, r, 100)
  assert.equal(past.weight, 0, 'past the band the backdrop is not moved')
})

test('band stays within a quarter of a small card', () => {
  const band = liquid.bandWidth(40, 36)
  assert.ok(band <= 9, `small-card band ${band}`)
  assert.ok(liquid.bandWidth(200, 110) <= 110 * 0.25)
  assert.ok(liquid.bandWidth(200, 110) >= 12)
})

test('strength scales depth, chroma and highlight, and chroma stays in range', () => {
  const depths = [0, 55, 100].map(liquid.refractionDepth)
  const chroma = [0, 55, 100].map(liquid.chromaPx)
  const lights = [0, 55, 100].map(liquid.highlightAmount)
  assert.ok(depths[0] < depths[1] && depths[1] < depths[2])
  assert.ok(chroma[0] < chroma[1] && chroma[1] < chroma[2])
  assert.ok(lights[0] < lights[1] && lights[1] < lights[2])
  for (const c of chroma) {
    assert.ok(c >= 0.5 && c <= 1.5, `chroma ${c}`)
  }
  assert.ok(liquid.saturationBoost(0) >= 0.05 && liquid.saturationBoost(100) <= 0.10)
  assert.ok(liquid.specularGain(false) > liquid.specularGain(true))
})

test('specular highlight prefers the top-left rim over the bottom-right', () => {
  const w = 420, h = 260, r = 18
  const topLeft = liquid.sdfNormal(6, 6, w, h, r)
  const bottomRight = liquid.sdfNormal(w - 6, h - 6, w, h, r)
  const a = liquid.specular(topLeft.x, topLeft.y, 0.8, 55)
  const b = liquid.specular(bottomRight.x, bottomRight.y, 0.8, 55)
  assert.ok(a.rim > b.rim, 'top-left rim is the bright highlight')
  assert.ok(b.counter > a.counter, 'bottom-right carries the softer counter highlight')
  const deep = liquid.specular(topLeft.x, topLeft.y, 40, 55)
  assert.equal(deep.rim, 0, 'specular dies away from the edge')
  assert.ok(liquid.specular(topLeft.x, topLeft.y, 0.8, 100).rim > liquid.specular(topLeft.x, topLeft.y, 0.8, 0).rim)
})

test('cover mapping matches PreserveAspectCrop', () => {
  const wide = liquid.coverMapping(1920, 1080, 400, 400)
  assert.ok(wide.drawnH === 400)
  assert.ok(wide.drawnW > 400)
  assert.ok(wide.offsetX < 0 && Math.abs(wide.offsetY) < 1e-6)
  const tall = liquid.coverMapping(100, 400, 200, 100)
  assert.ok(tall.drawnW === 200)
  assert.ok(tall.offsetY < 0)
  const center = liquid.coverUv(200, 200, 1920, 1080, 400, 400)
  assert.ok(Math.abs(center.u - 0.5) < 1e-6)
  assert.ok(Math.abs(center.v - 0.5) < 1e-6)
  const edge = liquid.coverUv(0, 0, 1920, 1080, 1920, 1080)
  assert.ok(Math.abs(edge.u) < 1e-9 && Math.abs(edge.v) < 1e-9)
})

test('only still images opt into the lens; video and missing paths fall back', () => {
  assert.equal(liquid.isStillImagePath('/tmp/wall.png'), true)
  assert.equal(liquid.isStillImagePath('/tmp/Wall.JPEG'), true)
  assert.equal(liquid.isStillImagePath('/tmp/a.webp'), true)
  assert.equal(liquid.isStillImagePath('/tmp/clip.mp4'), false)
  assert.equal(liquid.isStillImagePath('/tmp/clip.webm'), false)
  assert.equal(liquid.isStillImagePath('/tmp/clip.MKV'), false)
  assert.equal(liquid.isStillImagePath(''), false)
  assert.equal(liquid.isStillImagePath('/tmp/no-extension'), false)
  assert.equal(liquid.isVideoPath('/tmp/x.mov'), true)
  assert.equal(liquid.fileUrl('/home/a b/c.png'), 'file:///home/a%20b/c.png')
})

test('the shader copies the shared lens constants', () => {
  const src = fs.readFileSync(path.join(__dirname, '../components/shaders/liquid.frag'), 'utf8')
  for (const token of [
    '#define LIGHT_X -0.55',
    '#define LIGHT_Y -0.83',
    '#define COUNTER_X 0.48',
    '#define COUNTER_Y 0.88',
    '#define RIM_PX 1.8',
    '#define CONTOUR_INNER 1.1',
    '#define CONTOUR_OUTER 3.3',
    '#define COUNTER_SCALE 0.55',
    '#define LIGHT_LIFT 0.055',
    '#define LIGHT_COOL_MIX 0.30',
    '#define LIGHT_SAT_SCALE 0.35',
    '#define LIGHT_LIFT_RIM 0.45'
  ]) assert.ok(src.includes(token), token)
  assert.equal(liquid.LIGHT_X, -0.55)
  assert.equal(liquid.COUNTER_SCALE, 0.55)
  assert.equal(liquid.RIM_PX, 1.8)
  assert.equal(liquid.LIGHT_LIFT, 0.055)
  assert.equal(liquid.LIGHT_COOL_MIX, 0.30)
})

test('light interior is a cool lift and is never darker than the wallpaper', () => {
  const latte = { r: 0xef / 255, g: 0xf1 / 255, b: 0xf5 / 255 }
  const samples = [
    { r: 0.96, g: 0.93, b: 0.84 },
    { r: 0.82, g: 0.86, b: 0.78 },
    { r: 0.25, g: 0.32, b: 0.28 },
    { r: 0.99, g: 0.98, b: 0.96 },
    { r: 0.55, g: 0.62, b: 0.70 }
  ]
  function luma(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
  for (const sample of samples) {
    const interior = liquid.lightInterior(sample, latte, 0, 0.07)
    const got = luma(interior.rgb)
    assert.ok(got + 1e-6 >= interior.sourceLuma, `darkened ${got} < ${interior.sourceLuma}`)
    const target = Math.min(1, interior.liftedLuma)
    const ratio = got / Math.max(1e-4, target)
    assert.ok(ratio >= 0.92 && ratio <= 1.05, `ratio ${ratio} for luma ${interior.sourceLuma}`)
  }
  const lift = liquid.lightLiftColor(latte)
  assert.ok(lift.b >= lift.r, 'the lift is cool, not warm grey')
  assert.ok(luma(lift) > 0.97, 'the lift stays near white')
})
