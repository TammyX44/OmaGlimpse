const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')

const root = path.resolve(__dirname, '..')
const tokens = require('../lib/WidgetTokens.js')
const read = (name) => fs.readFileSync(path.join(root, name), 'utf8')

const cardFiles = [
  'widgets/SystemMonitor.qml',
  'widgets/BatteryWidget.qml',
  'widgets/MediaWidget.qml',
  'widgets/TopProcesses.qml',
  'widgets/NetworkSpeed.qml',
  'widgets/DiskUsage.qml',
  'widgets/Temperature.qml',
  'widgets/GpuGauge.qml',
  'widgets/GpuPage.qml',
  'components/CircularGauge.qml',
  'components/ResizeHandles.qml',
  'components/WidgetContextMenu.qml',
]

test('every type token is at least 10 px', () => {
  for (const [name, value] of Object.entries(tokens.type))
    assert.ok(value >= 10, `type.${name} is ${value}px`)
})

test('literal font sizes in card QML are at least 10 px', () => {
  const violations = []
  for (const file of cardFiles) {
    read(file).split('\n').forEach((line, index) => {
      const match = line.match(/font\.pixelSize:\s*([0-9]+(?:\.[0-9]+)?)\s*(?:\/\/.*)?$/)
      if (match && Number(match[1]) < 10)
        violations.push(`${file}:${index + 1} is ${match[1]}px`)
    })
  }
  assert.deepEqual(violations, [])
})

test('dynamic compact-text floors cannot fall below 10 px', () => {
  const tier = read('lib/SizeTier.js').match(/var minFont = ([0-9]+(?:\.[0-9]+)?)/)
  assert.ok(tier, 'SizeTier.js exposes a minimum font floor')
  assert.ok(Number(tier[1]) >= 10, `SizeTier minFont is ${tier[1]}px`)

  const gauge = read('components/CircularGauge.qml').match(/minimumPixelSize:\s*([0-9]+(?:\.[0-9]+)?)/)
  assert.ok(gauge, 'CircularGauge exposes a fitted-text minimum')
  assert.ok(Number(gauge[1]) >= 10, `CircularGauge minimumPixelSize is ${gauge[1]}px`)
})

test('text that can render under 12 px uses at least semibold weight', () => {
  const smallSizeMarkers = [
    'T.type.caption',
    'T.type.label',
    'T.type.body',
    'root.textFont',
    'root.statusFontSize',
    'root.detailFontSize',
    'root.captionFontSize',
  ]
  // FontMetrics items only measure text; they are never painted.
  // The context-menu check mark is a single glyph used as an icon, not text
  // copy, and the CircularGauge centre reading is a primary bold reading.
  const allowedNonText = new Set([
    'components/WidgetContextMenu.qml:274', // check-mark glyph, not prose
  ])
  const violations = []

  for (const file of cardFiles) {
    const lines = read(file).split('\n')
    lines.forEach((line, index) => {
      const match = line.match(/font\.pixelSize:\s*(.+)/)
      if (!match) return
      if (lines.slice(Math.max(0, index - 2), index + 1).join('\n').includes('FontMetrics')) return

      const expression = match[1]
      const literal = expression.match(/^([0-9]+(?:\.[0-9]+)?)\s*(?:\/\/.*)?$/)
      const small = (literal && Number(literal[1]) < 12)
        || smallSizeMarkers.some((marker) => expression.includes(marker))
      if (!small) return

      const location = `${file}:${index + 1}`
      if (allowedNonText.has(location)) return
      const nearby = lines.slice(index, index + 7).join('\n')
      const heavyEnough = /font\.weight:\s*(?:T\.weight\.(?:semibold|bold)|[6-9]00|Font\.(?:DemiBold|Bold))|font\.bold:\s*true/.test(nearby)
      if (!heavyEnough) violations.push(`${location} (${expression.trim()})`)
    })
  }
  assert.deepEqual(violations, [])
})

test('small network ring readings abbreviate instead of shrinking below 10 px', () => {
  const model = require('../lib/WidgetModel.js')
  assert.equal(model.formatSpeedCompact(180000), '176 KB/s')
  assert.equal(model.formatSpeedCompact(1250000), '1.2 MB/s')
  const source = read('widgets/NetworkSpeed.qml')
  assert.match(source, /compactRingNumbers: effectiveGaugeDiameter < 80/)
  assert.match(source, /Model\.formatSpeedCompact\(root\.rxSpeed\)/)
  assert.match(source, /Model\.formatSpeedCompact\(root\.txSpeed\)/)
})
