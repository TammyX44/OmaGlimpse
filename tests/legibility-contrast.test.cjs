const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('fs')
const path = require('path')
const zlib = require('zlib')

// WCAG contrast for the colours the cards actually resolve, measured over the
// real wallpapers rather than idealized white/black swatches. The wallpapers
// are small deflate+base64 fixtures generated from the 1080p review images:
//   ffmpeg -i wall.png -vf scale=192:108:flags=lanczos -pix_fmt rgb24 -f rawvideo out.rgb
//   raw -> zlib deflate -> base64 JSON
// Keeping them text-encoded makes the fixtures reviewable and small enough to
// live in the patch without adding a PNG dependency.

global.Quickshell = { env: () => '/tmp/widgets-test' }
global.Qt = {
  rgba: (r, g, b, a) => ({ r: r, g: g, b: b, a: a === undefined ? 1 : a })
}

const glass = require('../lib/GlassTokens.js')
const widgetConfig = require('../lib/WidgetConfig.js')
const theme = require('../lib/WidgetTheme.js')

function hexColor(value) {
  return {
    r: parseInt(value.slice(1, 3), 16) / 255,
    g: parseInt(value.slice(3, 5), 16) / 255,
    b: parseInt(value.slice(5, 7), 16) / 255,
    a: 1
  }
}

function parseColorsToml(file) {
  const out = {}
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const match = line.match(/^\s*([A-Za-z0-9_-]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
    if (match) out[match[1]] = match[2]
  }
  return out
}

function readThemes() {
  const root = '/usr/share/omarchy/themes'
  const themes = []
  for (const name of fs.readdirSync(root).sort()) {
    const file = path.join(root, name, 'colors.toml')
    if (!fs.existsSync(file)) continue
    const colors = parseColorsToml(file)
    if (!colors.background || !colors.foreground) continue
    const background = hexColor(colors.background)
    themes.push({
      name: name,
      file: file,
      colors: colors,
      background: background,
      foreground: hexColor(colors.foreground),
      accent: hexColor(colors.accent || colors.blue || colors.foreground),
      urgent: hexColor(colors.red || colors.color1 || colors.foreground),
      warning: hexColor(colors.yellow || colors.color3 || colors.accent || colors.foreground),
      light: glass.luminance(background) >= 0.5
    })
  }
  return themes
}

function installTheme(themeSpec) {
  global.Commons = {
    Color: {
      background: themeSpec.background,
      foreground: themeSpec.foreground,
      accent: themeSpec.accent,
      urgent: themeSpec.urgent,
      warning: themeSpec.warning,
      muted: themeSpec.foreground
    }
  }
}

function loadWallpaper(name) {
  const fixture = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', name), 'utf8'))
  assert.equal(fixture.width, 192)
  assert.equal(fixture.height, 108)
  assert.equal(fixture.format, 'rgb24')
  const data = zlib.inflateSync(Buffer.from(fixture.data, 'base64'))
  assert.equal(data.length, fixture.width * fixture.height * 3)
  return { width: fixture.width, height: fixture.height, data: data }
}

function pixelAt(image, x, y) {
  const i = (y * image.width + x) * 3
  return {
    r: image.data[i] / 255,
    g: image.data[i + 1] / 255,
    b: image.data[i + 2] / 255
  }
}

function boxBlur(image, radius) {
  const width = image.width
  const height = image.height
  const tmp = Buffer.alloc(image.data.length)
  const out = Buffer.alloc(image.data.length)

  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      let r = 0, g = 0, b = 0, n = 0
      for (let xx = Math.max(0, x - radius); xx <= Math.min(width - 1, x + radius); xx++) {
        const si = (y * width + xx) * 3
        r += image.data[si]
        g += image.data[si + 1]
        b += image.data[si + 2]
        n++
      }
      const di = (y * width + x) * 3
      tmp[di] = r / n
      tmp[di + 1] = g / n
      tmp[di + 2] = b / n
    }
  }

  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      let r = 0, g = 0, b = 0, n = 0
      for (let yy = Math.max(0, y - radius); yy <= Math.min(height - 1, y + radius); yy++) {
        const si = (yy * width + x) * 3
        r += tmp[si]
        g += tmp[si + 1]
        b += tmp[si + 2]
        n++
      }
      const di = (y * width + x) * 3
      out[di] = r / n
      out[di + 1] = g / n
      out[di + 2] = b / n
    }
  }

  return { width: width, height: height, data: out }
}

// Card-sized regions as a conservative superset of the places review walls
// use: three top slots and two wider bottom slots. Together they cover the
// parts of the wallpaper a card can realistically occupy while excluding only
// the extreme edges of the desktop.
function cardRegionPixels(image) {
  const regions = [
    [0.02, 0.05, 0.31, 0.42],
    [0.345, 0.05, 0.31, 0.42],
    [0.67, 0.05, 0.31, 0.42],
    [0.02, 0.53, 0.48, 0.42],
    [0.50, 0.53, 0.48, 0.42]
  ]
  const pixels = []
  const seen = new Set()
  for (const region of regions) {
    const x0 = Math.floor(region[0] * image.width)
    const y0 = Math.floor(region[1] * image.height)
    const x1 = Math.min(image.width, Math.ceil((region[0] + region[2]) * image.width))
    const y1 = Math.min(image.height, Math.ceil((region[1] + region[3]) * image.height))
    for (let y = y0; y < y1; y++) {
      for (let x = x0; x < x1; x++) {
        const key = y * image.width + x
        if (seen.has(key)) continue
        seen.add(key)
        pixels.push(pixelAt(image, x, y))
      }
    }
  }
  return pixels
}

function luminanceDeciles(pixels) {
  const sorted = pixels.slice().sort((a, b) => glass.luminance(a) - glass.luminance(b))
  const count = Math.max(1, Math.floor(sorted.length * 0.10))
  return {
    darkest: sorted.slice(0, count),
    lightest: sorted.slice(sorted.length - count)
  }
}

function backdropSets(image) {
  const raw = luminanceDeciles(cardRegionPixels(image))
  const blurred = luminanceDeciles(cardRegionPixels(boxBlur(image, 8)))
  return [
    { name: 'raw lightest 10%', pixels: raw.lightest },
    { name: 'raw darkest 10%', pixels: raw.darkest },
    { name: 'blur8 lightest 10%', pixels: blurred.lightest },
    { name: 'blur8 darkest 10%', pixels: blurred.darkest }
  ]
}

function colorAlpha(color) {
  return color && color.a !== undefined ? Math.max(0, Math.min(1, color.a)) : 1
}

function contrastAgainstSurface(color, surface) {
  const alpha = colorAlpha(color)
  const effective = alpha >= 1 ? color : glass.composite(color, surface, alpha)
  return glass.contrastRatio(effective, surface)
}

function surfaceAlphaFor(style, strength, cardColor, lightTheme) {
  if (style === glass.STYLE_FLAT) return colorAlpha(cardColor)
  return glass.tintOpacity(style, lightTheme, strength)
}

function ringTrackColor(cfg, textColor) {
  // Measure what CircularGauge.qml actually does. The fixed version delegates
  // to Theme.resolveTrackColor; before that fix the component hard-picked 0.10.
  const source = fs.readFileSync(path.join(__dirname, '..', 'components', 'CircularGauge.qml'), 'utf8')
  if (source.indexOf('Theme.resolveTrackColor') !== -1) {
    return theme.resolveTrackColor(cfg, textColor)
  }
  if (source.indexOf('Glass.lightText.trackAlpha') !== -1) {
    return Qt.rgba(textColor.r, textColor.g, textColor.b, glass.lightText.trackAlpha)
  }
  const match = source.match(/property\s+color\s+trackColor:\s*Qt\.rgba\(textColor\.r,\s*textColor\.g,\s*textColor\.b,\s*([0-9.]+)\)/)
  assert.ok(match, 'CircularGauge track alpha is recognizable')
  return Qt.rgba(textColor.r, textColor.g, textColor.b, Number(match[1]))
}

function measureWallpaper(themes, wallpaper, lightThemes) {
  const cfg = widgetConfig.defaultConfig()
  const results = {}
  const sets = backdropSets(wallpaper)
  const strengths = [0, 50, 100]
  const styles = [glass.STYLE_FLAT, glass.STYLE_FROSTED, glass.STYLE_LIQUID]

  function record(key, ratio, context) {
    if (!results[key] || ratio < results[key].ratio) results[key] = { ratio: ratio, context: context }
  }

  for (const themeSpec of themes) {
    installTheme(themeSpec)
    const cardColor = theme.resolveCardColor(cfg)
    const textColor = theme.resolveTextColor(cfg)
    const secondaryColor = theme.resolveSecondaryColor(textColor)
    const dimColor = theme.resolveDimColor(textColor)
    function resolvedColor(value) {
      return typeof value === 'string' ? hexColor(value) : value
    }
    const status = {
      warning: resolvedColor(theme.resolveStatusColor(themeSpec.warning)),
      urgent: resolvedColor(theme.resolveStatusColor(themeSpec.urgent)),
      accent: resolvedColor(theme.resolveAccent(cfg)),
      green: resolvedColor(theme.resolveStatusColor('#9ece6a')),
      warm: resolvedColor(theme.resolveStatusColor('#e0af68')),
      orange: resolvedColor(theme.resolveStatusColor('#db9d4f'))
    }
    const trackColor = lightThemes ? ringTrackColor(cfg, textColor) : Qt.rgba(textColor.r, textColor.g, textColor.b, 0.10)

    for (const style of styles) {
      for (const strength of strengths) {
        const alpha = surfaceAlphaFor(style, strength, cardColor, lightThemes)
        for (const set of sets) {
          for (const backdrop of set.pixels) {
            const surface = glass.composite(cardColor, backdrop, alpha)
            const where = `${themeSpec.name}/${style}@${strength}/${set.name} rgb(${Math.round(backdrop.r * 255)},${Math.round(backdrop.g * 255)},${Math.round(backdrop.b * 255)})`
            record('primary', contrastAgainstSurface(textColor, surface), where)
            record('secondary', contrastAgainstSurface(secondaryColor, surface), where)
            record('tertiary/dim', contrastAgainstSurface(dimColor, surface), where)
            for (const name of Object.keys(status)) {
              record(`status ${name}`, contrastAgainstSurface(status[name], surface), where)
              record('sparkline stroke', contrastAgainstSurface(status[name], surface), `${where} (${name})`)
            }
            record('ring track', contrastAgainstSurface(trackColor, surface), where)
          }
        }
      }
    }
  }
  return results
}

function report(results) {
  const lines = []
  for (const key of Object.keys(results).sort()) {
    lines.push(`${key}: ${results[key].ratio.toFixed(2)}:1 @ ${results[key].context}`)
  }
  return lines.join('\n')
}

function assertMinimums(results, targets) {
  const failures = []
  for (const key of Object.keys(targets)) {
    const got = results[key] ? results[key].ratio : 0
    if (got < targets[key]) failures.push(`${key}: ${got.toFixed(2)}:1, need ${targets[key]}:1 (${results[key] ? results[key].context : 'not measured'})`)
  }
  assert.deepEqual(failures, [], `contrast targets missed\n${report(results)}`)
}

const themes = readThemes()
const lightThemes = themes.filter((item) => item.light)
const darkThemes = themes.filter((item) => !item.light)
const lightWallpaper = loadWallpaper('wall-light-192x108.json')
const darkWallpaper = loadWallpaper('wall-dark-192x108.json')


test('WidgetTheme and GlassTokens light contrast constants stay in sync', () => {
  const source = fs.readFileSync(path.join(__dirname, '..', 'lib', 'WidgetTheme.js'), 'utf8')
  const pairs = [
    ['lightInkScale', 'inkScale'],
    ['lightSecondaryAlpha', 'secondaryAlpha'],
    ['lightMutedAlpha', 'mutedAlpha'],
    ['lightDimAlpha', 'dimAlpha'],
    ['lightTrackAlpha', 'trackAlpha'],
    ['lightStatusMix', 'statusMix'],
    ['lightAccentMix', 'accentMix']
  ]
  for (const pair of pairs) {
    const match = source.match(new RegExp('var ' + pair[0] + ' = ([0-9.]+)'))
    assert.ok(match, pair[0] + ' exists in WidgetTheme.js')
    assert.equal(Number(match[1]), glass.lightText[pair[1]], pair[0] + ' matches GlassTokens.lightText.' + pair[1])
  }
})

test('wallpaper fixtures and theme inventory cover the required light themes', () => {
  const names = lightThemes.map((item) => item.name)
  for (const required of ['catppuccin-latte', 'flexoki-light', 'white', 'lupine', 'rose-pine']) {
    assert.ok(names.includes(required), `${required} is a light theme`)
  }
  assert.ok(cardRegionPixels(lightWallpaper).length > 10000, 'card regions contain enough real pixels')
})

test('light card text and graphics meet WCAG contrast over the worst light-wallpaper backdrops', () => {
  const results = measureWallpaper(lightThemes, lightWallpaper, true)
  console.log(`light contrast minima\n${report(results)}`)
  assertMinimums(results, {
    'primary': 10,
    'secondary': 7,
    'tertiary/dim': 4.5,
    'status warning': 4.5,
    'status urgent': 4.5,
    'status accent': 4.5,
    'status green': 4.5,
    'status warm': 4.5,
    'status orange': 4.5,
    'ring track': 3,
    'sparkline stroke': 3
  })
})

test('dark contrast report over the lake wallpaper (diagnostic only)', () => {
  const results = measureWallpaper(darkThemes, darkWallpaper, false)
  console.log(`dark contrast minima (report only)\n${report(results)}`)
  assert.ok(results.primary && results.secondary && results['tertiary/dim'], 'dark report was measured')
})
