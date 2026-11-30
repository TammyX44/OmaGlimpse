const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')

const read = (file) => fs.readFileSync(file, 'utf8')

test('media metadata and image decode are bounded away from the UI thread', () => {
  const source = read('widgets/MediaWidget.qml')
  assert.match(source, /boundedMediaText\(activePlayer\.trackTitle \|\| "Unknown track", 512\)/)
  assert.match(source, /boundedMediaText\(activePlayer\.trackArtist, 512\)/)
  assert.match(source, /boundedMediaText\(activePlayer\.trackArtUrl, 8192\)/)
  assert.match(source, /asynchronous: true/)
})
