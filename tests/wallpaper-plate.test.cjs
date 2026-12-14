const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')

const source = fs.readFileSync('components/WallpaperPlate.qml', 'utf8')

test('the wallpaper link is watched without reading the image into memory', () => {
  const fileView = source.match(/FileView \{[\s\S]*?\n  \}/)
  assert.ok(fileView, 'FileView block')
  assert.match(fileView[0], /preload: false/)
  assert.doesNotMatch(fileView[0], /blockLoading: true/)
})

test('the wallpaper decodes off the GUI thread at the plate size', () => {
  const image = source.match(/Image \{[\s\S]*?\n  \}/)
  assert.ok(image, 'Image block')
  assert.match(image[0], /asynchronous: true/)
  assert.doesNotMatch(image[0], /asynchronous: false/)
  assert.match(image[0], /sourceSize\.width:/)
  assert.match(image[0], /sourceSize\.height:/)
})

test('only a path the size probe accepted reaches the Image', () => {
  assert.match(source, /scripts\/wallpaper_probe\.py/)
  assert.match(source, /command: \["python3", plate\.probeScript, plate\.overridePath \|\| plate\.linkPath\]/)
  assert.doesNotMatch(source, /readlink/)
  // The override no longer bypasses the probe.
  assert.doesNotMatch(source, /resolvedPath = plate\.overridePath/)
  assert.match(source, /plate\.usable = next !== "" && Liquid\.isStillImagePath\(next\)/)
})
