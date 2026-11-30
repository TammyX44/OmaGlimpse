const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')

const read = (file) => fs.readFileSync(file, 'utf8')

test('sensor shell collectors have hard process deadlines', () => {
  const source = read('widgets/Temperature.qml')
  assert.match(source, /command: \["timeout", "--kill-after=0\.5s", "2s", "sh", "-c", "for z in/)
  assert.match(source, /command: \["timeout", "--kill-after=0\.5s", "2s", "sh", "-c", "max=-1/)
})

test('nvidia-smi has a kill-after deadline', () => {
  assert.match(read('widgets/GpuMonitor.qml'), /\["timeout", "--kill-after=1s", "5s", "nvidia-smi"/)
})
