import QtQuick
import QtTest
import Quickshell
import qs.Commons as Commons
import "." as Plugin

// The sustained-reading highlight on the real Widgets root with an isolated
// config. Readings are simulated by writing the cards' sample properties, and
// the hold/release times are shortened, so it runs in seconds.
ShellRoot {
  id: harness
  property bool ready: false
  Timer { interval: 1500; running: true; onTriggered: harness.ready = true }

  Plugin.Widgets {
    id: desktop
    visible: false
    implicitWidth: 1536
    implicitHeight: 864
    configPath: Quickshell.env("ALERT_TEST_CONFIG")
    workspaceOverride: 1
  }

  TestCase {
    name: "ReadingAlert"
    when: harness.ready
    property int passes: 0
    property int failures: 0
    readonly property var fast: ({ holdMs: 400, releaseMs: 300 })
    function cleanup() {
      if (qtest_results.failed) { failures++; console.error("ALERT_UI_FAILED " + qtest_results.functionName) }
      else passes++
    }
    function cleanupTestCase() { console.log("ALERT_UI_TOTAL " + passes + " passed, " + failures + " failed") }

    function card(id) { return desktop.cardItemFor(id) }
    function item(id) { return card(id).widgetItem }
    function rim(id) { return findChild(card(id), "alertRim") }
    function alert(id, name) { return findChild(item(id), name) }
    function same(a, b) { return Math.abs(a.r - b.r) < 0.01 && Math.abs(a.g - b.g) < 0.01 && Math.abs(a.b - b.b) < 0.01 }
    // Holds the CPU reading at `v` for `ms`, re-writing it like a sampler would.
    function holdCpu(v, ms) {
      var sm = item("systemMonitor")
      var end = Date.now() + ms
      while (Date.now() < end) { sm.cpuReady = true; sm.cpuValue = v + (Math.random() - 0.5) * 0.2; wait(100) }
    }

    // The overlay window is not mapped here, so sampling is globally off;
    // switch it on per card (a config change re-binds it, so before every
    // test). Long refresh intervals keep real /proc reads from overwriting
    // the simulated values for the length of the test.
    function sampleOn() {
      // The policy (not each card) is switched on, so config changes, which
      // re-bind every card to the policy, keep sampling on as in real use.
      findChild(desktop, "samplingPolicy").enabled = true
      for (var id of ["systemMonitor", "temperature", "diskUsage", "battery"]) verify(item(id).samplingEnabled, id)
    }
    function init() { sampleOn() }
    function initTestCase() {
      sampleOn()
      for (var name of ["cpuAlert", "ramAlert"]) alert("systemMonitor", name).timing = fast
      alert("temperature", "tempAlert").timing = fast
      alert("diskUsage", "diskAlert").timing = fast
      alert("battery", "batteryAlert").timing = fast
      wait(700)
      var sm = item("systemMonitor")
      sm.memReady = true; sm.memValue = 40
      holdCpu(10, 600)
    }

    function test_a_calm_cards_show_no_rim() {
      for (var id of ["systemMonitor", "temperature", "diskUsage"]) {
        compare(card(id).alertLevel, 0, id)
        compare(rim(id).visible, false, id)
      }
    }
    function test_b_a_brief_spike_stays_quiet() {
      holdCpu(99, 250)
      holdCpu(20, 300)
      holdCpu(99, 250)
      holdCpu(20, 300)
      compare(card("systemMonitor").alertLevel, 0)
      compare(rim("systemMonitor").visible, false)
    }
    function test_c_sustained_cpu_turns_red_without_moving_anything() {
      var c = card("systemMonitor")
      var sm = item("systemMonitor")
      var w = c.width, h = c.height, x = c.x, y = c.y, iw = sm.width, ih = sm.height
      holdCpu(97, 900)
      compare(c.alertLevel, 2)
      tryVerify(function() { return rim("systemMonitor").opacity > 0.99 }, 2000)
      verify(same(rim("systemMonitor").border.color, Commons.Color.urgent), "red is the theme's urgent colour, from the first frame")
      compare(rim("systemMonitor").width, c.width)
      compare(rim("systemMonitor").height, c.height)
      compare([c.x, c.y, c.width, c.height, sm.width, sm.height].join(), [x, y, w, h, iw, ih].join(), "layout unchanged")
      // Recovers, with the release delay, and fades out still red.
      holdCpu(30, 150)
      compare(c.alertLevel, 2, "not released at once")
      holdCpu(30, 500)
      compare(c.alertLevel, 0)
      verify(same(rim("systemMonitor").tone, Commons.Color.urgent), "fades out in the colour it had")
      tryVerify(function() { return !rim("systemMonitor").visible }, 2000)
    }
    function test_d_sustained_ram_is_amber_and_hysteresis_holds_it() {
      var sm = item("systemMonitor")
      sm.memValue = 93
      wait(600)
      compare(card("systemMonitor").alertLevel, 1)
      verify(same(rim("systemMonitor").tone, Commons.Color.warning), "amber is the theme's warning colour")
      sm.memValue = 89 // inside the 2-point margin under 90
      wait(500)
      compare(card("systemMonitor").alertLevel, 1)
      sm.memValue = 60
      wait(500)
      compare(card("systemMonitor").alertLevel, 0)
    }
    function test_e_temperature_disk_and_switches() {
      var t = item("temperature")
      var d = item("diskUsage")
      // Re-enabling sampling runs a real df once; let it land first.
      tryVerify(function() { return !findChild(d, "diskSamplingProcess").running }, 3000)
      wait(100)
      t.hottestTemp = 88; t.tempSampleReady = true
      d.disks = [{ mount: "/", percent: 40, used: "4G", size: "10G", avail: "6G" },
                 { mount: "/home", percent: 92, used: "92G", size: "100G", avail: "8G" }]
      wait(600)
      compare(card("temperature").alertLevel, 2, "88 °C is past the card's Critical")
      compare(card("diskUsage").alertLevel, 1, "the fullest disk counts")
      d.disks = [{ mount: "/", percent: 40, used: "4G", size: "10G", avail: "6G" }]
      wait(500)
      compare(card("diskUsage").alertLevel, 0)
      desktop.updateWidgetConfig("temperature", "readingAlert", false)
      wait(50)
      compare(card("temperature").alertLevel, 0, "per-card switch")
      desktop.updateWidgetConfig("temperature", "readingAlert", true)
      sampleOn()
      t.hottestTemp = 88; t.tempSampleReady = true
      wait(600)
      compare(card("temperature").alertLevel, 2)
      desktop.updateGlobalConfig("readingAlerts", false)
      wait(50)
      compare(card("temperature").alertLevel, 0, "global switch")
      desktop.updateGlobalConfig("readingAlerts", true)
      sampleOn()
      t.hottestTemp = 50
      wait(400)
      compare(card("temperature").alertLevel, 0)
    }
    function test_f_battery_warns_only_when_discharging() {
      var b = item("battery")
      var a = alert("battery", "batteryAlert")
      if (b.batteryState === "discharging") compare(a.value, b.batteryFraction * 100)
      else verify(isNaN(a.value), "no warning while charging, full or without a battery: " + b.batteryState)
      compare(card("battery").alertLevel, b.batteryState === "discharging" && b.batteryFraction <= 0.2 ? card("battery").alertLevel : 0)
    }
    function test_g_hidden_by_a_workspace_rule_resets_and_starts_calm() {
      holdCpu(97, 900)
      compare(card("systemMonitor").alertLevel, 2)
      desktop.workspaceOverride = 2 // System Monitor's rule is [1]
      wait(500)
      compare(card("systemMonitor").visible, false)
      compare(card("systemMonitor").alertLevel, 0)
      desktop.workspaceOverride = 1
      wait(400)
      item("systemMonitor").samplingEnabled = true
      holdCpu(97, 150)
      compare(card("systemMonitor").alertLevel, 0, "needs the hold time again")
      holdCpu(97, 700)
      compare(card("systemMonitor").alertLevel, 2)
      holdCpu(10, 600)
      compare(card("systemMonitor").alertLevel, 0)
    }
    function test_h_rim_follows_any_card_size_and_edit_mode() {
      var c = card("systemMonitor")
      for (var size of [[120, 56], [300, 200], [900, 600]]) {
        desktop.updateWidgetConfig("systemMonitor", "cardWidth", size[0])
        desktop.updateWidgetConfig("systemMonitor", "cardHeight", size[1])
        sampleOn()
        wait(300)
        holdCpu(97, 700)
        compare(c.alertLevel, 2, size.join("x"))
        compare(Math.round(c.width), size[0])
        compare(Math.round(c.height), size[1])
        compare(rim("systemMonitor").width, c.width)
        compare(rim("systemMonitor").height, c.height)
        holdCpu(10, 600)
      }
      holdCpu(97, 700)
      compare(c.alertLevel, 2)
      // Resizing (a config change) and edit mode keep a shown rim.
      desktop.updateWidgetConfig("systemMonitor", "cardWidth", 0)
      desktop.updateWidgetConfig("systemMonitor", "cardHeight", 0)
      sampleOn()
      wait(50)
      compare(c.alertLevel, 2, "kept across a resize")
      desktop.editMode = true
      wait(50)
      compare(c.alertLevel, 2, "kept when edit mode turns on")
      holdCpu(97, 300)
      compare(c.alertLevel, 2, "still shown in edit mode")
      verify(rim("systemMonitor").z < 2, "below the edit-mode border")
      desktop.editMode = false
      holdCpu(10, 600)
    }
  }
}
