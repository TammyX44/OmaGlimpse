const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
global.Quickshell = { env: () => '/tmp/widgets-test' }
const Config = require('../lib/WidgetConfig.js')
const Profiles = require('../lib/LayoutProfiles.js')
const Sizing = require('../lib/WidgetSizing.js')
const Resize = require('../lib/WidgetResize.js')

const repo = path.resolve(__dirname, '..')
const read = file => fs.readFileSync(path.join(repo, file), 'utf8')

test('the three libraries agree on the size limits', () => {
  assert.equal(Resize.MIN_WIDTH, Sizing.minCardWidth)
  assert.equal(Resize.MIN_HEIGHT, Sizing.minCardHeight)
  assert.equal(Resize.MAX_SIZE, Sizing.maxCardSize)
  // The standalone config and profile libraries repeat the numbers; probe them.
  for (const [value, expected] of [[Sizing.minCardWidth - 1, Sizing.minCardWidth], [Sizing.maxCardSize + 1, Sizing.maxCardSize]]) {
    const cfg = Config.parseConfig(JSON.stringify({ widgets: { media: { cardWidth: value } } }))
    assert.equal(cfg.widgets.media.cardWidth, expected)
    const applied = Profiles.apply(Config.defaultConfig(), { widgets: { media: { cardWidth: value } } })
    assert.equal(applied.widgets.media.cardWidth, expected)
  }
  for (const [value, expected] of [[Sizing.minCardHeight - 1, Sizing.minCardHeight], [Sizing.maxCardSize + 1, Sizing.maxCardSize]]) {
    const cfg = Config.parseConfig(JSON.stringify({ widgets: { media: { cardHeight: value } } }))
    assert.equal(cfg.widgets.media.cardHeight, expected)
    const applied = Profiles.apply(Config.defaultConfig(), { widgets: { media: { cardHeight: value } } })
    assert.equal(applied.widgets.media.cardHeight, expected)
    assert.equal(Sizing.requestedHeight(value), expected)
  }
})

test('any size from the minimum to a big monitor survives config load, save and layout restore', () => {
  const sizes = [[120, 56], [140, 60], [150, 520], [200, 80], [333, 217], [500, 1000], [501, 1001],
    [700, 100], [1300, 700], [1488, 780], [2560, 1380], [3800, 2100]]
  for (const [w, h] of sizes) {
    const cfg = Config.defaultConfig()
    for (const id of Config.allWidgetIds()) { cfg.widgets[id].cardWidth = w; cfg.widgets[id].cardHeight = h }
    const loaded = Config.parseConfig(JSON.stringify(cfg))
    for (const id of Config.allWidgetIds()) {
      assert.equal(loaded.widgets[id].cardWidth, w, `${id} ${w}x${h}`)
      assert.equal(loaded.widgets[id].cardHeight, h, `${id} ${w}x${h}`)
    }
    assert.deepEqual(Config.parseConfig(JSON.stringify(loaded)), loaded, 'a second round trip changes nothing')
    const snap = JSON.parse(JSON.stringify(Profiles.snapshot(loaded)))
    const restored = Profiles.apply(Config.defaultConfig(), snap)
    for (const id of Config.allWidgetIds()) {
      assert.equal(restored.widgets[id].cardWidth, w)
      assert.equal(restored.widgets[id].cardHeight, h)
    }
  }
})

test('Auto (0) stays Auto and fractional or corrupt sizes are repaired', () => {
  const cfg = Config.parseConfig(JSON.stringify({ widgets: { battery: { cardWidth: 0, cardHeight: 0 },
    media: { cardWidth: 'x', cardHeight: 'x' }, diskUsage: { cardWidth: 1e12, cardHeight: 1e12 },
    temperature: { cardWidth: 1, cardHeight: 1 }, networkSpeed: { cardWidth: 333.4, cardHeight: 217.6 } } }))
  assert.deepEqual([cfg.widgets.battery.cardWidth, cfg.widgets.battery.cardHeight], [0, 0])
  assert.equal(cfg.widgets.media.cardHeight, 0)
  assert.deepEqual([cfg.widgets.diskUsage.cardWidth, cfg.widgets.diskUsage.cardHeight], [8192, 8192])
  assert.deepEqual([cfg.widgets.temperature.cardWidth, cfg.widgets.temperature.cardHeight], [120, 56])
  assert.equal(cfg.widgets.networkSpeed.cardHeight, 218)
})

test('a resize result can be saved as is: the geometry never leaves the config limits', () => {
  const limits = { minWidth: Resize.MIN_WIDTH, maxWidth: 3000, minHeight: Resize.MIN_HEIGHT, maxHeight: 2000 }
  for (const handle of ['n', 's', 'e', 'w', 'ne', 'nw', 'se', 'sw'])
    for (const d of [-9000, -300, -1, 1, 300, 9000]) {
      const r = Resize.resize({ x: 400, y: 300, width: 300, height: 200 }, handle, { x: d, y: d }, limits, [], { snap: false })
      const cfg = Config.defaultConfig()
      cfg.widgets.media.cardWidth = r.width
      cfg.widgets.media.cardHeight = r.height
      const loaded = Config.parseConfig(JSON.stringify(cfg))
      assert.equal(loaded.widgets.media.cardWidth, r.width, `${handle} ${d}`)
      assert.equal(loaded.widgets.media.cardHeight, r.height, `${handle} ${d}`)
    }
})

test('no fixed 500 x 1000 cap is left in the resize code paths', () => {
  const widgets = read('Widgets.qml')
  assert.doesNotMatch(widgets, /maxWidth:\s*500/)
  assert.doesNotMatch(widgets, /maxHeight:\s*1000/)
  assert.doesNotMatch(widgets, /minWidth:\s*200/)
  const controls = read('settings/WidgetSizeControls.qml')
  assert.doesNotMatch(controls, /\?\s*1000\s*:\s*500/)
  assert.doesNotMatch(controls, /: 200\b/)
  for (const file of ['lib/WidgetConfig.js', 'lib/LayoutProfiles.js', 'lib/WidgetSizing.js'])
    assert.doesNotMatch(read(file), /Math\.min\(1000,|200,\s*500|Math\.min\(500,/, file)
})

test('content zoom is 1 until both sizes are manual and larger than the virtual layout', () => {
  for (const [w, h] of [[0, 0], [0, 800], [900, 0], [300, 200], [480, 300], [479, 5000], [5000, 299], [NaN, 400], [-5, -5]])
    assert.equal(Sizing.zoomFor(w, h), 1, `${w}x${h}`)
  assert.ok(Sizing.zoomFor(960, 600) > 1.9 && Sizing.zoomFor(960, 600) < 2.1)
  // It follows the smaller ratio, never past the maximum, and is monotonic while dragging.
  let previous = 1
  for (let w = 480; w <= 3000; w += 40) {
    const z = Sizing.zoomFor(w, 900)
    assert.ok(z >= previous - 1e-9, `zoom shrank at ${w}`)
    assert.ok(z <= Sizing.maxZoom + 1e-9)
    previous = z
  }
  assert.equal(Math.round(Sizing.zoomFor(100000, 100000) * 1000) / 1000, Sizing.maxZoom)
})

test('a zoomed card is exactly the requested size, with a whole-pixel virtual height', () => {
  for (const [w, h] of [[1300, 700], [1536, 800], [961, 601], [2560, 1380], [700, 400], [1001, 997]]) {
    const z = Sizing.zoomFor(w, h)
    assert.ok(z >= 1)
    const virtualHeight = h / z
    assert.ok(Math.abs(virtualHeight - Math.round(virtualHeight)) < 1e-6, `${w}x${h}`)
    assert.ok(virtualHeight >= Sizing.zoomHeight - 1, 'virtual height keeps the reference size')
    assert.ok(w / z >= Sizing.zoomWidth - 1, 'virtual width keeps the reference size')
  }
})

test('rings arrange themselves to the shape of the card', () => {
  // Wide and short: one row, limited by the height.
  const wide = Sizing.ringGrid(3, 800, 110, 8, 38, 40, 300)
  assert.deepEqual([wide.cols, wide.rows], [3, 1])
  assert.equal(wide.diameter, 72)
  // Tall and narrow: one column, as large as the width allows.
  const tall = Sizing.ringGrid(3, 114, 600, 8, 78, 40, 300)
  assert.deepEqual([tall.cols, tall.rows], [1, 3])
  assert.equal(tall.diameter, 114)
  assert.equal(tall.fits, true)
  // Squarish: more columns only when they give a bigger ring.
  const square = Sizing.ringGrid(3, 300, 300, 8, 78, 40, 300)
  assert.ok(square.diameter >= 90)
  // Too small for the floor: reports it and says how tall the card must be.
  const small = Sizing.ringGrid(3, 114, 100, 8, 78, 40, 300)
  assert.equal(small.fits, false)
  assert.equal(small.diameter, 40)
  assert.ok(small.minHeight > 100)
  // Never more columns than the width holds at the minimum ring.
  for (const width of [60, 90, 120, 200, 400, 1000])
    for (const height of [50, 150, 400, 900]) {
      const g = Sizing.ringGrid(3, width, height, 8, 38, 40, 300)
      assert.ok(g.cols >= 1 && g.cols <= 3 && g.rows === Math.ceil(3 / g.cols))
      assert.ok(g.diameter >= 40 && g.diameter <= 300)
      if (g.cols > 1) assert.ok((width - (g.cols - 1) * 8) / g.cols >= 40 - 1e-9, `${width}x${height}`)
    }
  assert.equal(Sizing.ringGrid(0, 0, 0, 0, 0, 0, 0).cols, 1, 'garbage in, a valid grid out')
})
