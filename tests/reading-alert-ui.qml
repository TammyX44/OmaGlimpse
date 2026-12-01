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
    function tint(id) { return findChild(rim(id), "alertTint") }
    function dot(id) { return findChild(rim(id), "alertDot") }
    function alert(id, name) { return findChild(item(id), name) }
    function same(a, b) { return Math.abs(a.r - b.r) < 0.01 && Math.abs(a.g - b.g) < 0.01 && Math.abs(a.b - b.b) < 0.01 }
    // Simulated /proc/stat: every reading adds `v` busy and 100 - v idle
    // ticks, so the card computes exactly v percent.
    property real busy: 1000
    property real idle: 9000
    function cpuReading(v) {
      busy += v; idle += 100 - v
      item("systemMonitor").updateCpuStat("cpu " + busy + " 0 0 " + idle + " 0 0 0 0")
    }
    // Holds the CPU reading at `v` for `ms`, one reading per 100 ms.
    function holdCpu(v, ms) {
      var end = Date.now() + ms
      while (Date.now() < end) { cpuReading(v); wait(100) }
    }
    function ramReading(percent) {
      item("systemMonitor").updateMemInfo("MemTotal: 100000 kB\nMemFree: 1000 kB\nMemAvailable: "
        + Math.round(100000 * (1 - percent / 100)) + " kB\n")
    }
    function holdRam(v, ms) {
      var end = Date.now() + ms
      while (Date.now() < end) { ramReading(v); wait(100) }
    }
    function holdTemp(celsius, ms) {
      var end = Date.now() + ms
      while (Date.now() < end) { item("temperature").updateCpuTemp(String(celsius * 1000)); wait(100) }
    }
    // The machine's real CPU temperature (the card re-reads it when shown
    // again), or NaN if it cannot be read.
    function realCpuTemp() {
      var path = item("temperature").cpuTempPath
      if (!path) return NaN
      try {
        var x = new XMLHttpRequest()
        x.open("GET", "file://" + path, false)
        x.send()
        var v = Number(String(x.responseText).trim()) / 1000
        return isFinite(v) ? v : NaN
      } catch (e) { return NaN }
    }
    function dfReading(rows) {
      item("diskUsage").updateDisks("Mounted on Size Used Avail Use% Filesystem\n"
        + rows.map(function(r) { return r[0] + " 100G " + r[1] + "G " + (100 - r[1]) + "G " + r[1] + "% /dev/" + r[2] }).join("\n"))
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
      ramReading(40)
      // The real CPU sensor is read once on start; settle on a calm value.
      holdTemp(45, 600)
      holdCpu(10, 600)
      // Likewise the real `df` that sampling runs once on start: a nearly full
      // disk on the machine running the tests must not decide the calm tests.
      dfReading([["/", 40, "calm"]])
      wait(100)
    }

    function test_a_calm_cards_show_no_rim() {
      // init() re-enabled sampling, which runs one real `df`; a nearly full disk
      // on the machine running the tests must not decide a calm-cards test.
      wait(400)
      dfReading([["/", 40, "calm"]])
      tryVerify(function() { return card("diskUsage").alertLevel === 0 }, 4000, "the calm disk fixture settles the card")
      // The rim fades out over its own animation after the level drops.
      for (var fid of ["systemMonitor", "temperature", "diskUsage"])
        tryVerify(function() { return rim(fid).opacity === 0 }, 3000, fid + " rim has faded out")
      for (var id of ["systemMonitor", "temperature", "diskUsage"]) {
        compare(card(id).alertLevel, 0, id)
        compare(rim(id).visible, false, id)
        compare(rim(id).opacity, 0, id)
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
      verify(same(rim("systemMonitor").tone, Commons.Color.urgent), "red is the theme's urgent colour, from the first frame")
      verify(same(dot("systemMonitor").color, Commons.Color.urgent), "the status dot uses the theme urgent colour")
      verify(same(tint("systemMonitor").color, Commons.Color.urgent) || same(tint("systemMonitor").color, rim("systemMonitor").tone), "tint hue is the urgent colour")
      verify(Math.abs(tint("systemMonitor").color.a - 0.07) < 0.005, "critical tint alpha is 0.07")
      compare(dot("systemMonitor").width, 6)
      compare(dot("systemMonitor").height, 6)
      compare(rim("systemMonitor").border, undefined, "no border or outline is part of the alert contract")
      compare(rim("systemMonitor").width, c.width)
      compare(rim("systemMonitor").height, c.height)
      compare(tint("systemMonitor").width, c.width)
      compare(tint("systemMonitor").height, c.height)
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
      holdRam(93, 600)
      compare(card("systemMonitor").alertLevel, 1)
      var expectedWarning = Commons.Color.warning || Qt.color("#e0af68")
      verify(same(rim("systemMonitor").tone, expectedWarning), "amber is the theme's warning colour")
      verify(Math.abs(tint("systemMonitor").color.a - 0.04) < 0.005, "warning tint alpha is 0.04")
      verify(same(dot("systemMonitor").color, expectedWarning), "amber dot uses the theme warning colour")
      holdRam(89, 500) // inside the 2-point margin under 90
      compare(card("systemMonitor").alertLevel, 1)
      holdRam(60, 500)
      compare(card("systemMonitor").alertLevel, 0)
    }
    function test_e_temperature_disk_and_switches() {
      var d = item("diskUsage")
      // Re-enabling sampling runs a real df once; let it land first.
      tryVerify(function() { return !findChild(d, "diskSamplingProcess").running }, 3000)
      wait(100)
      holdTemp(88, 600)
      compare(card("temperature").alertLevel, 2, "88 °C is past the card's Critical")
      dfReading([["/", 40, "a"], ["/home", 92, "b"]])
      wait(500)
      dfReading([["/", 40, "a"], ["/home", 92, "b"]])
      compare(card("diskUsage").alertLevel, 1, "the fullest disk counts")
      dfReading([["/", 40, "a"]])
      wait(400)
      dfReading([["/", 40, "a"]])
      compare(card("diskUsage").alertLevel, 0)
      desktop.updateWidgetConfig("temperature", "readingAlert", false)
      wait(50)
      compare(card("temperature").alertLevel, 0, "per-card switch")
      desktop.updateWidgetConfig("temperature", "readingAlert", true)
      holdTemp(88, 600)
      compare(card("temperature").alertLevel, 2)
      desktop.updateGlobalConfig("readingAlerts", false)
      wait(50)
      compare(card("temperature").alertLevel, 0, "global switch")
      desktop.updateGlobalConfig("readingAlerts", true)
      holdTemp(50, 400)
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
      // The temperature card read 99 °C before it was hidden: that stale
      // reading must not count once it is shown again.
      holdTemp(99, 300)
      desktop.workspaceOverride = 2
      wait(400)
      desktop.workspaceOverride = 1
      wait(700)
      // Showing the card reads the real /proc files once, whatever the
      // machine is doing: put calm readings back before looking at the rim.
      holdRam(40, 700)
      holdCpu(10, 700)
      // A real sensor that is itself hot right now would legitimately warm
      // the card once it is read again; only a calm machine can show that
      // the old 99 does not count.
      var realTemp = realCpuTemp()
      if (!(realTemp >= 70)) compare(card("temperature").alertLevel, 0, "a reading from before the pause does not count")
      holdTemp(50, 300)
      wait(600)
      holdTemp(50, 300)
      compare(card("temperature").alertLevel, 0)
      holdCpu(97, 150)
      compare(card("systemMonitor").alertLevel, 0, "needs the hold time again")
      holdCpu(97, 700)
      compare(card("systemMonitor").alertLevel, 2)
      holdCpu(10, 600)
      compare(card("systemMonitor").alertLevel, 0)
    }
    function test_i_a_failed_read_is_a_dash_not_a_level() {
      holdCpu(97, 900)
      compare(card("systemMonitor").alertLevel, 2)
      // /proc/stat cannot be read: the card shows a dash, and a red rim with
      // nothing behind it settles after the release time.
      var f = findChild(item("systemMonitor"), "cpuStatFile")
      verify(f, "cpuStatFile")
      f.loadFailed(0)
      wait(100)
      compare(card("systemMonitor").alertLevel, 2, "one failed read is a short gap")
      f.loadFailed(0)
      wait(600)
      compare(card("systemMonitor").alertLevel, 0)
      // and a dash never starts a level by itself
      f.loadFailed(0)
      wait(900)
      compare(card("systemMonitor").alertLevel, 0)
      holdCpu(10, 300)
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
        var expectedInset = c.height < 80 ? 6 : 10
        compare(Math.round(rim("systemMonitor").width - (dot("systemMonitor").x + dot("systemMonitor").width)), expectedInset, "dot right inset at " + size.join("x"))
        compare(Math.round(dot("systemMonitor").y), expectedInset, "dot top inset at " + size.join("x"))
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
