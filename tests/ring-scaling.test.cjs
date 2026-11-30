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

test('rings fill a manual card, grow with a wider Auto-height card, and leave Auto footprints alone', {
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
        verify(Math.abs(system.effectiveGaugeDiameter - (330 - 72) / 3) <= 1, "narrow Auto-height ring " + system.effectiveGaugeDiameter)
        configure(battery, {gaugeDiameter: 100, cardWidth: 260})
        compare(battery.naturalCardHeight, ${AUTO_HEIGHTS.battery})
        configure(network, {gaugeDiameter: 110, cardWidth: 300})
        compare(network.naturalCardHeight, ${AUTO_HEIGHTS.network})
        // A manual height makes a manual box: the rings fill it, inside the card.
        configure(system, {gaugeDiameter: 110, showGpu: false, cardHeight: 600})
        verify(system.effectiveGaugeDiameter > 110 && system.effectiveGaugeDiameter <= system.width, "fills a tall box")
        fits(system)
      }

      function test_system_ring_grows_with_width() {
        var previous = 0
        for (var width of [402, 420, 450, 480, 500]) {
          configure(system, system3(width, 0, 110, true))
          var expected = Math.min(220, Math.max(110, 110 + (width - 402) / 3))
          verify(Math.abs(system.effectiveGaugeDiameter - expected) <= 1, "width " + width + " ring " + system.effectiveGaugeDiameter)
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
          if (previous > 0 && ring > previous + 0.5) sawGrowth = true
          previous = ring
          fits(system)
        }
        verify(sawGrowth, "ring grows as the card gets taller")
        verify(previous >= wide - 1, "a tall manual card is at least as roomy as Auto height")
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

      function test_rings_fill_a_large_card() {
        // One ring in a large card fills it (no fixed cap); it stays inside.
        for (var diameter of [60, 100, 110, 150, 160]) {
          configure(system, {cardWidth: 500, cardHeight: 1000, gaugeDiameter: diameter,
            showCpu: true, showRam: false, showGpu: false})
          verify(system.effectiveGaugeDiameter >= 400, "single ring " + diameter + " fills: " + system.effectiveGaugeDiameter)
          verify(system.effectiveGaugeDiameter <= 500 - 2 * system.padX, "inside the card")
          fits(system)
        }
        configure(battery, {cardWidth: 500, cardHeight: 1000, gaugeDiameter: 100})
        verify(battery.effectiveGaugeDiameter >= 300, "battery fills: " + battery.effectiveGaugeDiameter)
        fits(battery)
        configure(network, {cardWidth: 500, cardHeight: 1000, gaugeDiameter: 160})
        verify(network.effectiveGaugeDiameter >= 220, "network fills: " + network.effectiveGaugeDiameter)
        fits(network)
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
        near(graph.logicalWidth, network.ringRowWidth, "network graph")
        verify(network.ringRowWidth >= 2 * network.effectiveGaugeDiameter + 8 - 0.01)
        configure(network, {cardWidth: 500, cardHeight: 330, gaugeDiameter: 110})
        near(graph.logicalWidth, network.ringRowWidth, "network graph, taller")
        verify(network.effectiveGaugeDiameter > 110)
        // Auto width keeps the graph at the full content width, as before.
        configure(network, {gaugeDiameter: 110})
        near(graph.logicalWidth, network.width - 2 * network.padX, "auto network graph")
        // Numbers-only heights have no rings, so the graph keeps the content width.
        configure(network, {cardWidth: 500, cardHeight: 100, gaugeDiameter: 110})
        compare(network.compactNumbers, true)
        near(graph.logicalWidth, network.width - 2 * network.padX, "numbers graph")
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
        verify(battery.effectiveGaugeDiameter >= 200, "battery at least its Auto-height ring")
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

      function test_short_cards_and_the_floor() {
        // At one height a wider card never has a smaller ring.
        for (var height of [110, 130, 150, 170, 200]) {
          configure(system, system3(402, height, 110, true))
          var ringAtAuto = system.effectiveGaugeDiameter
          configure(system, system3(500, height, 110, true))
          verify(system.effectiveGaugeDiameter + 0.01 >= ringAtAuto, "wider card shrank its ring at " + height)
          fits(system)
        }
        configure(system, system3(500, 150, 110, true))
        compare(system.compactLayout, true)
        configure(battery, {cardWidth: 500, cardHeight: 100, gaugeDiameter: 100})
        compare(battery.compactLayout, true)
        fits(battery)
        configure(network, {cardWidth: 500, cardHeight: 100, gaugeDiameter: 110})
        compare(network.compactNumbers, true)
        fits(network)
        configure(network, {cardWidth: 500, cardHeight: 180, gaugeDiameter: 110})
        compare(network.compactNumbers, false)
        fits(network)
        // Any height down to the 56-px floor is honoured exactly.
        configure(system, system3(500, 80, 110, true))
        compare(system.height, 80)
        configure(system, system3(500, 56, 110, true))
        compare(system.height, 56)
        compare(system.minimumCardHeight, 56)
      }

      function test_temperature_graph_takes_the_surplus_height() {
        configure(temperature, {cardWidth: 480})
        var graph = findChild(temperature, "temperatureHistoryGraph")
        compare(graph.height, 24, "Auto height keeps the normal graph")
        var natural = temperature.naturalCardHeight
        // A taller manual card gives the graph more height, never less.
        var previous = 0
        for (var h of [natural, natural + 20, natural + 60, 300, 400]) {
          configure(temperature, {cardWidth: 480, cardHeight: Math.round(h)})
          verify(temperature.historyVisible, "graph at " + h)
          verify(graph.height + 0.01 >= previous, "graph shrank at " + h)
          previous = graph.height
          fits(temperature)
        }
        verify(previous > 60, "a tall card has a tall graph")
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
