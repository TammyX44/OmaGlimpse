const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { spawnSync } = require('node:child_process')
global.Quickshell = { env: () => '/tmp/widgets-test' }
const config = require('../lib/WidgetConfig.js')
const tokens = require('../lib/WidgetTokens.js')

test('System Monitor and Temperature default to showing the trend and keep it a real boolean', () => {
  const defaults = config.defaultConfig().widgets
  assert.equal(defaults.systemMonitor.showHistory, true)
  assert.equal(defaults.temperature.showHistory, true)
  assert.equal(defaults.networkSpeed.showHistory, true)
  const saved = (widgets) => config.parseConfig(JSON.stringify({ widgets })).widgets
  // Layouts saved before the option existed get the default.
  assert.equal(saved({ systemMonitor: { showCpu: false } }).systemMonitor.showHistory, true)
  assert.equal(saved({ temperature: { unit: 'fahrenheit' } }).temperature.showHistory, true)
  assert.equal(saved({ systemMonitor: { showHistory: false } }).systemMonitor.showHistory, false)
  assert.equal(saved({ temperature: { showHistory: false } }).temperature.showHistory, false)
  for (const bad of ['no', 0, null, [], {}]) {
    const widgets = saved({ systemMonitor: { showHistory: bad }, temperature: { showHistory: bad } })
    assert.equal(widgets.systemMonitor.showHistory, true, String(bad))
    assert.equal(widgets.temperature.showHistory, true, String(bad))
  }
  // Each card keeps its own setting.
  const mixed = saved({ systemMonitor: { showHistory: false }, temperature: { showHistory: true } })
  assert.deepEqual([mixed.systemMonitor.showHistory, mixed.temperature.showHistory], [false, true])
})

test('history graph sizes come from the shared tokens', () => {
  assert.ok(tokens.sparkline.height >= 20 && tokens.sparkline.height <= 32)
  assert.ok(tokens.sparkline.fillAlpha < 0.3 && tokens.sparkline.baselineAlpha < 0.2)
  assert.ok(tokens.sparkline.minRingDiameter >= 60)
  const repo = path.resolve(__dirname, '..')
  // Comments explain the no-animation rule; only code must obey it.
  const sparkline = fs.readFileSync(path.join(repo, 'components/Sparkline.qml'), 'utf8').replace(/\/\/.*$/gm, '')
  assert.doesNotMatch(sparkline, /Timer|Behavior|NumberAnimation|Animation\b|requestAnimationFrame/)
})

test('history graph runtime: samples, gaps, layout and idle repaint cost', { skip: !process.env.HISTORY_QML_TESTS }, () => {
  const repo = path.resolve(__dirname, '..')
  const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'omawidgets-history-'))
  try {
    for (const name of ['widgets', 'components', 'lib', 'scripts'])
      fs.symlinkSync(path.join(repo, name), path.join(stage, name))
    const shellDir = process.env.OMARCHY_SHELL_DIR || '/usr/share/omarchy/shell'
    for (const name of ['Commons', 'Ui']) fs.symlinkSync(path.join(shellDir, name), path.join(stage, name))
    fs.mkdirSync(path.join(stage, 'runtime'), { mode: 0o700 })
    fs.writeFileSync(path.join(stage, 'shell.qml'), `
import QtQuick
import QtTest
import Quickshell
import "widgets"
import "components"
ShellRoot {
  id: root
  property bool ready: false
  Timer { interval: 200; running: true; onTriggered: root.ready = true }
  FloatingWindow {
    visible: true
    implicitWidth: 1200; implicitHeight: 700
    SystemMonitor {
      id: system
      x: 0; y: 0
      samplingEnabled: true
      config: ({widgets: {systemMonitor: {refreshInterval: 30000, showGpu: false}}})
    }
    Temperature {
      id: temp
      x: 500; y: 0
      samplingEnabled: true
      config: ({widgets: {temperature: {refreshInterval: 30000, sensors: ["cpu"], showFan: false}}})
    }
    Sparkline { id: spark; x: 900; y: 0; width: 120 }
    TestCase {
      name: "HistoryGraphs"
      when: root.ready
      property int passes: 0
      property int failures: 0
      property real t0: 1000000
      function meminfo(usedPercent) {
        return "MemTotal: 1000000 kB\\nMemFree: 1000 kB\\nMemAvailable: " + Math.round(1000000 - usedPercent * 10000) + " kB\\n"
      }
      function stat(busy, idle) { return "cpu  " + busy + " 0 0 " + idle + " 0 0 0 0\\n" }
      function initTestCase() { wait(500) }
      function init() {
        system.config = {widgets: {systemMonitor: {refreshInterval: 30000, showGpu: false}}}
        temp.config = {widgets: {temperature: {refreshInterval: 30000, sensors: ["cpu"], showFan: false}}}
        system.samplingEnabled = true
        temp.samplingEnabled = true
        wait(300)
        system.cpuHistory = []; system.ramHistory = []; system.prevCpuStat = null
        system.cpuHistoryBreak = false; system.ramHistoryBreak = false
        temp.history = []; temp.historyBreak = false; temp.historyRecordedAt = 0; temp.historyTime = 0
      }
      function cleanup() {
        if (qtest_results.failed) {
          failures++
          console.error("HISTORY_RUNTIME_FAILED " + qtest_results.functionName)
        } else passes++
      }
      // Report the values that differ; QtTest's own message is not shown by qs.
      function eq(actual, expected, message) {
        if (JSON.stringify(actual) !== JSON.stringify(expected))
          console.error("HISTORY_MISMATCH " + (message || "") + ": " + JSON.stringify(actual) + " != " + JSON.stringify(expected))
        compare(actual, expected, message)
      }
      function ok(condition, message) {
        if (!condition) console.error("HISTORY_MISMATCH " + (message || "verify failed"))
        verify(condition, message)
      }
      function percentValues(history) { return history.map(function(p) { return p.gap ? null : Math.round(p.value) }) }

      function test_sparkline_geometry_and_description() {
        spark.label = "CPU"
        spark.valueText = "24%"
        eq(spark.Accessible.description, "CPU, last minute, no recent reading")
        spark.points = [{time: t0, value: 10, gap: false}, {time: t0 + 1000, value: 24, gap: false}]
        spark.now = t0 + 1000
        eq(spark.hasLatest, true)
        eq(spark.lineCount, 1)
        eq(spark.Accessible.description, "CPU, last minute, now 24%")
        ok(spark.Accessible.role === Accessible.Graphic)
        // newest point sits at the right of the plot, inside the item
        var tail = spark.lines[0][1]
        ok(Math.abs(tail.x - spark.plotWidth) < 0.5)
        ok(spark.plotWidth + spark.dotRadius * 2 <= spark.width + 0.5)
        spark.points = [{time: t0, value: 10, gap: false}, {time: t0 + 1000, value: null, gap: true}]
        eq(spark.hasLatest, false)
        eq(spark.Accessible.description, "CPU, last minute, no recent reading")
        spark.points = []
        eq(spark.lineCount, 0)
        spark.width = 0
        eq(spark.lines.length, 0)
        spark.width = 120
      }

      function test_samples_only_and_bounded() {
        system.updateMemInfo(meminfo(40), t0)
        system.updateMemInfo(meminfo(45), t0 + 2000)
        eq(percentValues(system.ramHistory), [40, 45])
        system.updateCpuStat(stat(0, 1000), t0)
        eq(system.cpuHistory.length, 0, "first CPU sample is only a baseline")
        system.updateCpuStat(stat(250, 1750), t0 + 2000)
        eq(percentValues(system.cpuHistory), [25])
        system.updateCpuStat("garbage", t0 + 4000)
        eq(system.cpuHistory[system.cpuHistory.length - 1].gap, true)
        for (var i = 0; i < 400; i++) system.updateMemInfo(meminfo(i % 100), t0 + 10000 + i * 100)
        ok(system.ramHistory.length <= 120)
        eq(system.ramHistory[system.ramHistory.length - 1].time, t0 + 10000 + 399 * 100)
      }

      function test_idle_cards_do_not_repaint() {
        var graph = findChild(system, "ramHistoryGraph")
        var temperature = findChild(temp, "temperatureHistoryGraph")
        system.updateMemInfo(meminfo(30), t0)
        tryVerify(function() { return graph.paintCount > 0 }, 1000)
        wait(100)
        var before = graph.paintCount
        var beforeTemp = temperature.paintCount
        wait(1500)
        eq(graph.paintCount, before, "no repaint without a sample")
        eq(temperature.paintCount, beforeTemp, "no repaint without a sample")
        system.updateMemInfo(meminfo(35), t0 + 2000)
        tryVerify(function() { return graph.paintCount === before + 1 }, 1000)
        wait(300)
        eq(graph.paintCount, before + 1, "one repaint per sample")
      }

      function test_pause_resume_is_a_gap_not_a_join() {
        var base = Date.now()
        system.updateMemInfo(meminfo(20), base - 30000)
        system.updateMemInfo(meminfo(22), base - 28000)
        var length = system.ramHistory.length
        system.samplingEnabled = false
        system.updateMemInfo(meminfo(99), base - 20000)
        eq(system.ramHistory.length, length, "paused card records nothing")
        eq(system.ramHistoryBreak, true)
        system.samplingEnabled = true
        tryVerify(function() { return system.ramHistory.length > length }, 2000)
        var points = system.ramHistory
        ok(points.some(function(p) { return p.gap }), "a gap marker sits between the readings")
        var graph = findChild(system, "ramHistoryGraph")
        eq(graph.lines.length, 2)
        eq(graph.lines[0].length, 2)
        eq(system.ramHistoryBreak, false)
      }

      function test_leaving_power_saver_keeps_the_slow_points_joined() {
        system.config = {widgets: {systemMonitor: {refreshInterval: 2000, showGpu: false}}}
        system.ramHistory = []
        system.historyWidestMs = 0
        system.samplingMultiplier = 3
        var base = Date.now() - 20000
        for (var i = 0; i < 4; i++) system.updateMemInfo(meminfo(30 + i), base + i * 6000)
        system.samplingMultiplier = 1
        var graph = findChild(system, "ramHistoryGraph")
        system.ramHistoryTime = base + 18000
        eq(graph.lines.length, 1, "slow points stay one line after power saver ends")
        eq(graph.lines[0].length, 4)
      }

      function test_layout_fit_and_hide_rules() {
        var cpu = findChild(system, "cpuHistoryGraph")
        var ram = findChild(system, "ramHistoryGraph")
        system.config = {widgets: {systemMonitor: {refreshInterval: 30000, showGpu: false, gaugeDiameter: 120}}}
        eq(cpu.visible, true)
        eq(ram.visible, true)
        var withGraphs = system.naturalCardHeight
        eq(system.height, withGraphs)
        var topLeft = system.mapFromItem(ram, 0, ram.height)
        ok(topLeft.y <= system.height - system.contentPadding + 0.5, "graph inside the padding")
        var ringBottom = system.mapFromItem(findChild(system, "ramHistoryGraph").parent, 0, 0).y
        ok(ram.y >= 120 + 20, "graph sits below the ring and its labels")
        var content = findChild(system, "widgetSizingContent")
        ok(content.height + 2 * system.contentPadding <= system.height + 1)
        system.config = {widgets: {systemMonitor: {refreshInterval: 30000, showGpu: false, gaugeDiameter: 120, showHistory: false}}}
        eq(cpu.visible, false)
        ok(system.naturalCardHeight < withGraphs)
        // Turning the graphs off restores the card's original height exactly.
        eq(system.naturalCardHeight, Math.max(80, system.baseGaugeDiameter + system.ringStackHeight + 40))
        ok(Math.abs(system.naturalCardHeight - (withGraphs - system.historyBlockHeight)) < 2, "graph block adds its own height only")
        // Compact heights hide the graphs and keep today's floor.
        system.config = {widgets: {systemMonitor: {refreshInterval: 30000, showGpu: false, gaugeDiameter: 120, cardHeight: 120}}}
        eq(system.compactLayout, true)
        eq(cpu.visible, false)
        eq(system.height, Math.max(120, system.minimumCardHeight))
        // Narrow cards give rings too small to carry a graph.
        system.config = {widgets: {systemMonitor: {refreshInterval: 30000, cardWidth: 200}}}
        eq(cpu.visible, false)
        // A manual height tall enough for graphs shows them without clipping.
        system.config = {widgets: {systemMonitor: {refreshInterval: 30000, showGpu: false, gaugeDiameter: 120, cardHeight: 400}}}
        eq(cpu.visible, true)
        ok(system.effectiveGaugeDiameter <= 120)
        var bottom = system.mapFromItem(cpu, 0, cpu.height).y
        ok(bottom <= system.height - system.contentPadding + 0.5)
        // GPU slot keeps the card height it had before graphs existed.
        system.config = {widgets: {systemMonitor: {refreshInterval: 30000, showGpu: true, gaugeDiameter: 120}}}
        eq(cpu.visible, true)
        eq(system.naturalCardHeight, system.baseGaugeDiameter + 78 + 40)
        var cpuBottom = system.mapFromItem(cpu, 0, cpu.height).y
        ok(cpuBottom <= system.mapFromItem(findChild(system, "gpuGauge"), 0, findChild(system, "gpuGauge").height).y + 0.5)
        // One gauge hidden hides only its graph.
        system.config = {widgets: {systemMonitor: {refreshInterval: 30000, showGpu: false, showRam: false}}}
        eq(cpu.visible, true)
        eq(ram.visible, false)
      }

      function test_temperature_history_and_labels() {
        eq(temp.samplingInterval, 30000)
        temp.updateCpuTemp("45000", t0)
        temp.updateCpuTemp("46000", t0 + 5000)
        eq(temp.history.length, 1, "readings inside one interval collapse to one point")
        temp.updateCpuTemp("47000", t0 + 30000)
        temp.updateCpuTemp("52000", t0 + 60000)
        eq(temp.history.map(function(p) { return Math.round(p.value) }), [45, 47, 52])
        eq(temp.historyRangeText, "45–52 °C")
        var span = findChild(temp, "temperatureHistorySpan")
        eq(span.text, "last 60 s")
        eq(findChild(temp, "temperatureHistoryRange").text, "45–52 °C")
        temp.config = {widgets: {temperature: {refreshInterval: 30000, sensors: ["cpu"], showFan: false, unit: "fahrenheit"}}}
        eq(temp.historyRangeText, "113–126 °F")
        var graph = findChild(temp, "temperatureHistoryGraph")
        eq(graph.Accessible.description.indexOf("Hottest sensor, last minute, now "), 0)
        ok(graph.maxValue - graph.minValue >= 10)
        eq(graph.lineCount, 1)
      }

      function test_temperature_unavailable_is_a_gap() {
        temp.updateCpuTemp("45000", t0)
        temp.updateCpuTemp("", t0 + 30000)
        eq(temp.history[temp.history.length - 1].gap, true)
        temp.updateCpuTemp("", t0 + 60000)
        eq(temp.history.filter(function(p) { return p.gap }).length, 1, "repeated outages collapse")
        eq(findChild(temp, "temperatureHistoryRange").text, "")
        temp.cpuChecked = true
      }

      function test_temperature_pause_resume() {
        var base = Date.now()
        temp.updateCpuTemp("45000", base - 100000)
        temp.samplingEnabled = false
        temp.updateCpuTemp("90000", base - 50000)
        eq(temp.history.length, 1, "paused card records nothing")
        eq(temp.historyBreak, true)
        temp.samplingEnabled = true
        temp.updateCpuTemp("46000", base)
        temp.updateCpuTemp("47000", base + 30000)
        ok(temp.history.length >= 2)
        eq(temp.history.filter(function(p) { return p.gap }).length <= 1, true)
        var graph = findChild(temp, "temperatureHistoryGraph")
        for (var i = 0; i < graph.lines.length; i++)
          for (var j = 1; j < graph.lines[i].length; j++)
            ok(graph.lines[i][j].x - graph.lines[i][j - 1].x < graph.plotWidth, "no false join across the pause")
      }

      function test_temperature_height_rules() {
        var graphBlock = findChild(temp, "temperatureHistory")
        var withHistory = temp.naturalCardHeight
        eq(temp.height, withHistory)
        eq(graphBlock.visible, true)
        var content = findChild(temp, "widgetSizingContent")
        ok(content.height + 2 * temp.contentPadding <= temp.height + 1)
        var point = temp.mapFromItem(graphBlock, 0, graphBlock.height)
        ok(point.y <= temp.height - temp.contentPadding + 0.5)
        temp.config = {widgets: {temperature: {refreshInterval: 30000, sensors: ["cpu"], showFan: false, cardHeight: 110}}}
        eq(graphBlock.visible, false)
        eq(temp.height, 110)
        temp.config = {widgets: {temperature: {refreshInterval: 30000, sensors: ["cpu"], showFan: false, cardHeight: 200}}}
        eq(graphBlock.visible, true)
        eq(temp.height, 200)
        temp.config = {widgets: {temperature: {refreshInterval: 30000, sensors: ["cpu"], showFan: false, showHistory: false}}}
        eq(graphBlock.visible, false)
        eq(temp.naturalCardHeight, 110)
        eq(temp.height, 110)
      }

      function cleanupTestCase() { console.log("HISTORY_RUNTIME_TOTAL " + passes + " passed, " + failures + " failed") }
    }
  }
}
`)
    const result = spawnSync('qs', ['--no-color', '-p', path.join(stage, 'shell.qml')], {
      env: { ...process.env, XDG_RUNTIME_DIR: path.join(stage, 'runtime'), QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'basic', QT_QUICK_BACKEND: 'software' },
      encoding: 'utf8', timeout: 60000
    })
    const output = result.stdout + result.stderr
    assert.equal(result.status, 0, output)
    assert.match(output, /HISTORY_RUNTIME_TOTAL 10 passed, 0 failed/)
    assert.doesNotMatch(output, /HISTORY_RUNTIME_FAILED|FAIL!|ReferenceError|TypeError|Failed to load configuration|Binding loop/)
  } finally {
    if (process.env.HISTORY_KEEP_STAGE) console.log('HISTORY_STAGE ' + stage)
    else fs.rmSync(stage, { recursive: true, force: true })
  }
})
