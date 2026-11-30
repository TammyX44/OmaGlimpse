import QtQuick
import QtTest
import Quickshell
import "." as Plugin
import "widgets"

// Runs the real Widgets root against an isolated config. A fake active
// workspace is injected through `workspaceOverride`, so Hyprland is not needed.
ShellRoot {
  id: harness
  property bool ready: false
  Timer { interval: 1500; running: true; onTriggered: harness.ready = true }

  Plugin.Widgets {
    id: desktop
    visible: false
    implicitWidth: 1536
    implicitHeight: 864
    configPath: Quickshell.env("WORKSPACE_TEST_CONFIG")
  }
  GpuMonitor {
    id: gpu
    config: ({widgets:{systemMonitor:{enabled:true,showGpu:true},temperature:{enabled:true,sensors:["gpu"]}}})
    samplingEnabled: true
  }

  TestCase {
    name: "WorkspaceVisibility"
    when: harness.ready
    property int passes: 0
    property int failures: 0
    function cleanup() {
      if (qtest_results.failed) { failures++; console.error("WORKSPACE_UI_FAILED " + qtest_results.functionName) }
      else passes++
    }
    function cleanupTestCase() { console.log("WORKSPACE_UI_TOTAL " + passes + " passed, " + failures + " failed") }

    function card(id) { return desktop.cardItemFor(id) }
    function setWorkspace(id) { desktop.workspaceOverride = id; wait(500) }
    function hidden(id) { var c = card(id); return c.workspaceShown === false && c.visible === false && c.opacity === 0 }
    function shown(id) { var c = card(id); return c.workspaceShown === true && c.visible === true && c.opacity > 0.9 }

    function test_a_cards_load_from_isolated_config() {
      compare(desktop.configLoaded, true)
      for (var id of ["systemMonitor", "media", "battery", "topProcesses"]) verify(card(id) !== null, id)
      compare(JSON.stringify(desktop.config.widgets.media.workspaces), "[4]")
    }
    function test_b_unknown_workspace_shows_everything() {
      setWorkspace(-1)
      for (var id of ["systemMonitor", "media", "battery", "topProcesses"]) verify(shown(id), id)
      compare(desktop.activeWorkspace, -1)
    }
    function test_c_rules_hide_and_show_as_the_workspace_changes() {
      setWorkspace(1)
      verify(shown("systemMonitor")); verify(hidden("media"))
      verify(shown("battery")); verify(shown("topProcesses"))
      setWorkspace(4)
      verify(hidden("systemMonitor")); verify(shown("media"))
      verify(shown("battery")); verify(hidden("topProcesses"))
      setWorkspace(2)
      verify(hidden("systemMonitor")); verify(hidden("media"))
      verify(shown("battery")); verify(shown("topProcesses"))
      setWorkspace(1)
      verify(shown("systemMonitor")); verify(hidden("media"))
    }
    function test_d_empty_rule_is_always_visible() {
      for (var ws of [1, 4, 7, 99, -1]) { setWorkspace(ws); verify(shown("battery"), "ws " + ws) }
    }
    function test_e_hidden_cards_stop_sampling_and_leave_the_input_mask() {
      setWorkspace(1)
      // The overlay window is not mapped in the test, so sampling is globally
      // off. Switch it on for these two cards to see visibility alone decide.
      card("media").widgetItem.samplingEnabled = true
      card("systemMonitor").widgetItem.samplingEnabled = true
      var media = card("media")
      compare(card("systemMonitor").widgetItem.samplingActive, true)
      compare(media.widgetItem.visible, false)
      compare(media.widgetItem.samplingActive, false)
      compare(desktop.interactiveCardItemFor("media"), null)
      verify(desktop.interactiveCardItemFor("systemMonitor") !== null)
      setWorkspace(4)
      verify(desktop.interactiveCardItemFor("media") !== null)
      compare(media.widgetItem.samplingActive, true)
      compare(card("systemMonitor").widgetItem.samplingActive, false)
      compare(desktop.interactiveCardItemFor("systemMonitor"), null)
    }
    function test_f_saved_positions_survive_hide_and_show() {
      setWorkspace(1)
      var before = desktop.config
      var top = card("topProcesses")
      var x = top.x, y = top.y
      var topSaved = JSON.stringify([before.widgets.topProcesses.x, before.widgets.topProcesses.y])
      var others = {}
      for (var id of ["systemMonitor", "media", "battery"]) others[id] = [card(id).x, card(id).y]
      setWorkspace(4); setWorkspace(2); setWorkspace(4); setWorkspace(1)
      compare(top.x, x); compare(top.y, y)
      for (var other in others) { compare(card(other).x, others[other][0], other); compare(card(other).y, others[other][1], other) }
      verify(desktop.config === before, "config object must not be replaced by a workspace change")
      compare(JSON.stringify([desktop.config.widgets.topProcesses.x, desktop.config.widgets.topProcesses.y]), topSaved)
      compare(desktop.pendingConfig, null)
    }
    function test_g_editing_a_rule_takes_effect() {
      setWorkspace(1)
      verify(shown("battery"))
      desktop.updateWidgetConfig("battery", "workspaces", [3])
      wait(500)
      verify(hidden("battery"))
      desktop.updateWidgetConfig("battery", "workspaces", [])
      wait(500)
      verify(shown("battery"))
    }
    function test_h_tracker_reports_the_injected_workspace() {
      setWorkspace(4)
      compare(desktop.activeWorkspace, 4)
      setWorkspace(-3)
      compare(desktop.activeWorkspace, -1)
      for (var id of ["systemMonitor", "media", "battery", "topProcesses"]) verify(shown(id), id)
    }
    function test_j_hidden_cards_do_not_block_or_snap_a_dragged_card() {
      setWorkspace(4) // topProcesses (rule 1, 2) is hidden here
      verify(hidden("topProcesses"))
      var top = card("topProcesses")
      var ids = function(list) { return list.map(function(r) { return r.widgetId }) }
      verify(ids(desktop.getAllCardRects("battery", true)).indexOf("topProcesses") === -1)
      verify(ids(desktop.getAllCardRects("battery")).indexOf("topProcesses") !== -1, "layout checks still see it")
      // Dropping a card right onto the hidden card's slot is not pushed away.
      var spot = desktop.resolveDragCollision("battery", top.x, top.y, 200, 120)
      compare(spot.x, top.x); compare(spot.y, top.y)
      setWorkspace(1)
      verify(shown("topProcesses"))
      spot = desktop.resolveDragCollision("battery", top.x, top.y, 200, 120)
      verify(spot.x !== top.x || spot.y !== top.y, "a visible card still pushes")
    }
    function test_i_gpu_collector_ignores_cards_hidden_by_a_rule() {
      gpu.systemShown = true; gpu.temperatureShown = true
      compare(gpu.pollingEnabled, true)
      gpu.systemShown = false
      compare(gpu.pollingEnabled, true)
      gpu.temperatureShown = false
      compare(gpu.pollingEnabled, false)
    }
  }
}
