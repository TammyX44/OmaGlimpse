const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { spawnSync } = require('node:child_process')

// Run with RING_QML_TESTS=1; real Qt geometry, no image capture. Judge the run
// by its RING_SCALING_QML_COMPLETE line: the Color stub in the plain test shell
// logs "Unable to assign" noise that is unrelated to these checks.
//
// AUTO_HEIGHTS were measured on the card code before rings could grow (System
// Monitor at 110 with and without the GPU slot, Battery at 100, Network at 110):
// cards with Auto width and height must keep exactly these footprints.
const AUTO_HEIGHTS = { systemGpu: 228, systemNoGpu: 222, battery: 177, network: 257 }

test('rings grow into a larger manual card, stay capped, and leave Auto and compact layouts alone', {
  skip: !process.env.RING_QML_TESTS,
}, () => {
  const repo = path.resolve(__dirname, '..')
  const shell = process.env.OMARCHY_SHELL_DIR || '/usr/share/omarchy/shell'
  const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'omawidgets-ring-scaling-'))
  try {
    fs.mkdirSync(path.join(stage, 'runtime'), { mode: 0o700 })
    for (const dir of ['Commons', 'Ui']) fs.symlinkSync(path.join(shell, dir), path.join(stage, dir))
    for (const dir of ['widgets', 'components', 'lib', 'scripts'])
      fs.symlinkSync(path.join(repo, dir), path.join(stage, dir))
    fs.writeFileSync(path.join(stage, 'shell.qml'), `
import QtQuick
import QtTest
import Quickshell
import "widgets"
ShellRoot {
  id: root
  property bool ready: false
  Timer { interval: 200; running: true; onTriggered: root.ready = true }
  FloatingWindow {
    visible: true
    implicitWidth: 1100; implicitHeight: 1000
    SystemMonitor { id: system; samplingEnabled: false }
    BatteryWidget { id: battery; x: 560; samplingEnabled: false }
    NetworkSpeed { id: network; x: 560; y: 460; samplingEnabled: false }
    Temperature { id: temperature; x: 20; y: 620; samplingEnabled: false }
    TestCase {
      name: "RingScaling"
      when: root.ready
      property int passes: 0
      property int failures: 0
      function cleanup() {
        if (qtest_results.failed) failures++
        else passes++
      }
      // Quickshell does not print QtTest's normal assertion log.
      function verify(condition, message) {
        if (!condition) { console.error("FAIL! " + message); fail(message || "verification failed") }
      }
      function compare(actual, expected, message) {
        if (actual !== expected) {
          console.error("FAIL! " + (message || "") + " actual=" + actual + " expected=" + expected)
          fail("comparison failed")
        }
      }
      function near(actual, expected, message) {
        verify(Math.abs(actual - expected) < 0.01, (message || "") + " actual=" + actual + " expected=" + expected)
      }
      function layout(item) {
        for (var child of item.children) layout(child)
        if (typeof item.forceLayout === "function") item.forceLayout()
      }
      function configure(card, settings) {
        var widgets = {}
        widgets[card.widgetId] = settings
        card.config = {widgets: widgets}
        layout(card)
      }
      function fits(card) {
        var content = findChild(card, "widgetSizingContent")
        var p = card.mapFromItem(content, 0, 0)
        verify(p.x >= -0.01 && p.x + content.width <= card.width + 0.01, card.widgetId + " content width")
        verify(p.y >= -0.01 && p.y + content.height <= card.height + 0.01,
          card.widgetId + " content=" + content.height + " card=" + card.height)
      }
      function system3(width, height, diameter, gpu) {
        return {cardWidth: width, cardHeight: height, gaugeDiameter: diameter, showGpu: gpu}
      }

      function test_auto_footprints_are_unchanged() {
        configure(system, {gaugeDiameter: 110, showGpu: true})
        compare(system.width, 402)
        compare(system.naturalCardHeight, ${AUTO_HEIGHTS.systemGpu})
        compare(system.height, system.naturalCardHeight)
        compare(system.effectiveGaugeDiameter, 110)
        configure(system, {gaugeDiameter: 110, showGpu: false})
        compare(system.naturalCardHeight, ${AUTO_HEIGHTS.systemNoGpu})
        compare(system.effectiveGaugeDiameter, 110)
        configure(battery, {gaugeDiameter: 100})
        compare(battery.width, 260)
        compare(battery.naturalCardHeight, ${AUTO_HEIGHTS.battery})
        compare(battery.effectiveGaugeDiameter, 100)
        configure(network, {gaugeDiameter: 110})
        compare(network.width, 300)
        compare(network.naturalCardHeight, ${AUTO_HEIGHTS.network})
        compare(network.effectiveGaugeDiameter, 110)
        // A manual width at or below the Auto width changes nothing either.
        configure(system, system3(402, 0, 110, true))
        compare(system.naturalCardHeight, ${AUTO_HEIGHTS.systemGpu})
        configure(system, system3(330, 0, 110, true))
        near(system.effectiveGaugeDiameter, (330 - 72) / 3)
        configure(battery, {gaugeDiameter: 100, cardWidth: 260})
        compare(battery.naturalCardHeight, ${AUTO_HEIGHTS.battery})
        configure(network, {gaugeDiameter: 110, cardWidth: 300})
        compare(network.naturalCardHeight, ${AUTO_HEIGHTS.network})
        // An Auto ring (no manual width) ignores manual height growth room.
        configure(system, {gaugeDiameter: 110, showGpu: false, cardHeight: 600})
        compare(system.effectiveGaugeDiameter, 110)
      }

      function test_system_ring_grows_with_width() {
        var previous = 0
        for (var width of [402, 420, 450, 480, 500]) {
          configure(system, system3(width, 0, 110, true))
          var expected = Math.min(220, Math.max(110, 110 + (width - 402) / 3))
          near(system.effectiveGaugeDiameter, expected, "width " + width)
          verify(system.effectiveGaugeDiameter >= previous)
          previous = system.effectiveGaugeDiameter
          compare(system.height, system.naturalCardHeight)
          fits(system)
        }
        verify(previous > 110 + 30, "a 500px card has clearly bigger rings")
        // Auto height tracks the bigger ring: no clipping, nothing floating.
        configure(system, system3(500, 0, 110, true))
        configure(system, system3(402, 0, 110, true))
        compare(system.naturalCardHeight, ${AUTO_HEIGHTS.systemGpu})
      }

      function test_system_ring_grows_with_height() {
        configure(system, system3(500, 0, 110, true))
        var wide = system.effectiveGaugeDiameter
        var previous = 0
        var sawGrowth = false
        for (var height of [227, 250, 270, 300, 330, 400]) {
          configure(system, system3(500, height, 110, true))
          compare(system.height, height)
          var ring = system.effectiveGaugeDiameter
          verify(ring + 0.01 >= previous, "rings shrank at height " + height)
          verify(ring <= wide + 0.01, "height never pushes a ring past what the width allows")
          if (previous > 0 && ring > previous + 0.5) sawGrowth = true
          previous = ring
          fits(system)
        }
        verify(sawGrowth, "ring grows as the card gets taller")
        compare(previous, wide)
        // The owner's case: 399x227 to 480x270 must visibly grow the rings.
        configure(system, system3(399, 227, 109, true))
        var before = system.effectiveGaugeDiameter
        configure(system, system3(480, 270, 109, true))
        verify(system.effectiveGaugeDiameter > before + 20, "480x270 ring " + system.effectiveGaugeDiameter + " vs " + before)
        compare(system.compactLayout, false)
        fits(system)
        // Without the GPU slot a short wide card is height limited.
        configure(system, system3(500, 260, 110, false))
        var short = system.effectiveGaugeDiameter
        configure(system, system3(500, 340, 110, false))
        verify(system.effectiveGaugeDiameter > short + 10)
        fits(system)
      }

      function test_cap_is_respected() {
        // One ring in a wide card: room allows far more than twice the setting.
        for (var diameter of [60, 100, 110, 150, 160]) {
          configure(system, {cardWidth: 500, cardHeight: 1000, gaugeDiameter: diameter,
            showCpu: true, showRam: false, showGpu: false})
          var cap = Math.max(diameter, Math.min(320, diameter * 2))
          near(system.effectiveGaugeDiameter, cap, "single ring " + diameter)
          verify(system.effectiveGaugeDiameter <= Math.max(400, diameter), "hard ceiling")
          fits(system)
        }
        configure(system, {cardWidth: 500, cardHeight: 1000, gaugeDiameter: 160,
          showCpu: true, showRam: false, showGpu: false})
        compare(system.effectiveGaugeDiameter, 320)
        configure(battery, {cardWidth: 500, cardHeight: 1000, gaugeDiameter: 100})
        compare(battery.effectiveGaugeDiameter, 200)
        configure(network, {cardWidth: 500, cardHeight: 1000, gaugeDiameter: 160})
        // Network rooms (500 - 48) / 2 = 226 px per ring: the room, not the cap, limits it.
        near(network.effectiveGaugeDiameter, 226, 'network ring room')
      }

      function test_graph_width_follows_the_rings() {
        configure(system, system3(500, 0, 110, false))
        var cpu = findChild(system, "cpuHistoryGraph")
        var ram = findChild(system, "ramHistoryGraph")
        verify(cpu.visible && ram.visible)
        near(cpu.width, system.effectiveGaugeDiameter, "cpu graph")
        near(ram.width, system.effectiveGaugeDiameter, "ram graph")
        verify(cpu.width > 140)
        configure(system, system3(500, 330, 110, false))
        near(cpu.width, system.effectiveGaugeDiameter, "cpu graph at 330")
        // Network: the graph spans exactly the two rings on a manual card.
        configure(network, {cardWidth: 500, cardHeight: 0, gaugeDiameter: 110})
        var graph = findChild(network, "networkHistoryGraph")
        near(graph.width, 2 * network.effectiveGaugeDiameter + 8, "network graph")
        configure(network, {cardWidth: 500, cardHeight: 330, gaugeDiameter: 110})
        near(graph.width, 2 * network.effectiveGaugeDiameter + 8, "network graph, taller")
        verify(network.effectiveGaugeDiameter > 110)
        // Auto width keeps the graph at the full content width, as before.
        configure(network, {gaugeDiameter: 110})
        near(graph.width, network.width - 2 * network.contentPadding, "auto network graph")
        // Numbers-only heights have no rings, so the graph keeps the content width.
        configure(network, {cardWidth: 500, cardHeight: 120, gaugeDiameter: 110})
        compare(network.compactNumbers, true)
        near(graph.width, network.width - 2 * network.contentPadding, "numbers graph")
      }

      function test_battery_and_network_grow_and_fit() {
        for (var width of [260, 330, 400, 500]) {
          configure(battery, {cardWidth: width, cardHeight: 0, gaugeDiameter: 100})
          near(battery.effectiveGaugeDiameter, Math.min(200, 100 + Math.max(0, width - 260)), "battery " + width)
          compare(battery.height, battery.naturalCardHeight)
          fits(battery)
          configure(network, {cardWidth: width, cardHeight: 0, gaugeDiameter: 110})
          near(network.effectiveGaugeDiameter, Math.min(220, Math.min(110, (width - 48) / 2) + Math.max(0, (width - 300) / 2)), "network " + width)
          compare(network.height, network.naturalCardHeight)
          fits(network)
        }
        // Height limits the ring once the card is shorter than its width allows.
        configure(battery, {cardWidth: 500, cardHeight: 0, gaugeDiameter: 100})
        var natural = battery.naturalCardHeight
        var previous = 0
        for (var height of [natural - 120, natural - 60, natural - 30, natural, natural + 40]) {
          configure(battery, {cardWidth: 500, cardHeight: Math.round(height), gaugeDiameter: 100})
          verify(battery.effectiveGaugeDiameter + 0.01 >= previous, "battery ring shrank at " + height)
          previous = battery.effectiveGaugeDiameter
          fits(battery)
        }
        near(battery.effectiveGaugeDiameter, 200)
        configure(network, {cardWidth: 500, cardHeight: 0, gaugeDiameter: 110})
        natural = network.naturalCardHeight
        previous = 0
        for (var height of [natural - 120, natural - 60, natural - 30, natural, natural + 40]) {
          configure(network, {cardWidth: 500, cardHeight: Math.round(height), gaugeDiameter: 110})
          verify(network.effectiveGaugeDiameter + 0.01 >= previous, "network ring shrank at " + height)
          previous = network.effectiveGaugeDiameter
          fits(network)
        }
      }

      function test_compact_layouts_behave_as_before() {
        // A wider card never tips a height into (or out of) the compact layout,
        // and compact rings keep today's ceiling.
        for (var height of [110, 130, 150, 170, 200]) {
          configure(system, system3(402, height, 110, true))
          var compactAtAuto = system.compactLayout
          var ringAtAuto = system.effectiveGaugeDiameter
          configure(system, system3(500, height, 110, true))
          compare(system.compactLayout, compactAtAuto, "compact at height " + height)
          if (compactAtAuto) near(system.effectiveGaugeDiameter, ringAtAuto, "compact ring at " + height)
          fits(system)
        }
        configure(system, system3(500, 150, 110, true))
        compare(system.compactLayout, true)
        verify(system.effectiveGaugeDiameter <= 110)
        configure(battery, {cardWidth: 500, cardHeight: 100, gaugeDiameter: 100})
        compare(battery.compactLayout, true)
        verify(battery.effectiveGaugeDiameter <= 100)
        fits(battery)
        configure(network, {cardWidth: 500, cardHeight: 140, gaugeDiameter: 110})
        compare(network.compactNumbers, true)
        fits(network)
        configure(network, {cardWidth: 500, cardHeight: 180, gaugeDiameter: 110})
        compare(network.compactSizing, true)
        verify(network.effectiveGaugeDiameter <= 110)
        fits(network)
        // The minimum height is untouched by growth.
        configure(system, system3(500, 80, 110, true))
        compare(system.height, 110)
        compare(system.minimumCardHeight, 110)
      }

      function test_temperature_graph_takes_the_surplus_height() {
        configure(temperature, {cardWidth: 480})
        var graph = findChild(temperature, "temperatureHistoryGraph")
        compare(graph.height, 24, "Auto height keeps the normal graph")
        var natural = temperature.naturalCardHeight
        configure(temperature, {cardWidth: 480, cardHeight: natural})
        compare(graph.height, 24)
        configure(temperature, {cardWidth: 480, cardHeight: natural + 20})
        compare(graph.height, 44)
        fits(temperature)
        configure(temperature, {cardWidth: 480, cardHeight: 400})
        compare(graph.height, 72, "graph stops at three times its height")
        fits(temperature)
        configure(temperature, {cardWidth: 480, cardHeight: 90})
        compare(temperature.historyVisible, false)
        fits(temperature)
      }

      function cleanupTestCase() {
        console.log("RING_SCALING_QML_COMPLETE " + passes + " passed, " + failures + " failed")
        Qt.callLater(function() { Qt.quit() })
      }
    }
  }
}
`)
    const result = spawnSync('qs', ['--no-color', '-p', path.join(stage, 'shell.qml')], {
      encoding: 'utf8', timeout: 60000,
      env: { ...process.env, XDG_RUNTIME_DIR: path.join(stage, 'runtime'),
        QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'basic', QT_QUICK_BACKEND: 'software' },
    })
    const output = result.stdout + result.stderr
    for (const line of output.split('\n').filter(line => /RING_|FAIL!/.test(line))) console.log(line)
    assert.match(output, /RING_SCALING_QML_COMPLETE 8 passed, 0 failed/, output)
    assert.doesNotMatch(output, /FAIL!|ReferenceError|Failed to load configuration|Binding loop/, output)
  } finally {
    fs.rmSync(stage, { recursive: true, force: true })
  }
})
