import QtQuick
import QtTest
import Quickshell
import "settings"

ShellRoot {
  id: root
  property bool ready: false
  property var saved: []
  property var current: []
  Timer { interval: 300; running: true; onTriggered: root.ready = true }
  FloatingWindow {
    visible: true
    implicitWidth: 520; implicitHeight: 200
    color: "#151821"
    WorkspaceControls {
      id: controls
      x: 20; y: 20; width: 460
      widgetId: "demo"
      workspaces: root.current
      activeWorkspace: 3
      onWorkspacesCommitted: function(list) { root.saved.push(list); root.current = list }
    }
    TestCase {
      name: "WorkspaceControls"
      when: root.ready
      property int passes: 0
      property int failures: 0
      function cleanup() {
        if (qtest_results.failed) { failures++; console.error("WORKSPACE_CONTROLS_FAILED " + qtest_results.functionName) }
        else passes++
      }
      function cleanupTestCase() { console.log("WORKSPACE_CONTROLS_TOTAL " + passes + " passed, " + failures + " failed") }
      function field() { return findChild(controls, "demoWorkspacesField") }
      function hint() { return findChild(controls, "demoWorkspacesHint") }
      function type(text) { field().text = text; field().textEdited(); }
      function test_a_empty_rule_says_every_workspace() {
        verify(field() !== null)
        compare(field().text, "")
        verify(hint().text.indexOf("every workspace") !== -1)
        verify(hint().text.indexOf("workspace 3") !== -1)
      }
      function test_b_valid_text_commits_a_sorted_list() {
        type("5, 1, 3-4")
        compare(controls.typedError, "")
        field().editingFinished()
        compare(JSON.stringify(root.saved[root.saved.length - 1]), "[1,3,4,5]")
        compare(field().text, "1, 3-5")
        verify(hint().text.indexOf("Hidden here") === -1)
      }
      function test_c_hint_says_when_the_card_is_hidden_here() {
        type("1, 5"); field().editingFinished()
        compare(JSON.stringify(root.current), "[1,5]")
        verify(hint().text.indexOf("Hidden here") !== -1)
      }
      function test_d_junk_shows_an_error_and_saves_nothing() {
        var count = root.saved.length
        type("2, abc, 0")
        verify(controls.typedError.indexOf("abc") !== -1)
        compare(hint().text, controls.typedError)
        field().editingFinished()
        compare(root.saved.length, count)
        compare(JSON.stringify(root.current), "[1,5]")
      }
      function test_e_fixing_the_text_clears_the_error() {
        type("2, 3"); compare(controls.typedError, "")
        field().editingFinished()
        compare(JSON.stringify(root.current), "[2,3]")
        verify(hint().text.indexOf("Showing now") !== -1)
      }
      function test_f_all_button_resets_the_rule() {
        controls.showAll()
        compare(JSON.stringify(root.current), "[]")
        compare(field().text, "")
        var count = root.saved.length
        controls.showAll()
        compare(root.saved.length, count, "no write when already All")
      }
      function test_h_long_valid_text_is_saved_whole() {
        var all = []
        for (var n = 1; n <= 99; n++) all.push(n)
        type(all.join(", "))
        compare(controls.typedError, "")
        field().editingFinished()
        compare(JSON.stringify(root.current), JSON.stringify(all))
        compare(field().text, "1-99")
      }
      function test_i_text_cut_by_the_limit_is_refused() {
        type("1, 3-5"); field().editingFinished()
        var count = root.saved.length
        var long = ""
        while (long.length < 600) long += "1, 2, "
        type(long)
        verify(field().text.length <= controls.inputLimit)
        verify(controls.typedError.indexOf("Too long") !== -1)
        field().editingFinished()
        compare(root.saved.length, count)
        compare(JSON.stringify(root.current), "[1,3,4,5]")
        type("1, 3-5")
        compare(controls.typedError, "")
      }
      function test_g_external_change_updates_the_field() {
        root.current = [7, 8, 9]
        compare(field().text, "7-9")
      }
    }
  }
}
