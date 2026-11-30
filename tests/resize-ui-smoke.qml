import QtQuick
import QtTest
import Quickshell
import "." as Plugin
import "components"
import "settings"

// Resize handles: the real overlay is driven through the card's own gesture
// functions (a hidden PanelWindow cannot take pointer events), and the handle
// component is driven with real synthesized pointer events inside a toplevel.
ShellRoot {
  id: root
  property bool ready: false
  Timer { interval: 1500; running: true; onTriggered: root.ready = true }
  Plugin.Widgets {
    id: desktop
    visible: false
    configPath: Quickshell.env("RESIZE_TEST_CONFIG")
  }
  FloatingWindow {
    visible: true
    implicitWidth: 520; implicitHeight: 420
    color: "#151821"
    Item {
      width: 520; height: 420
      Item {
        id: host
        x: 50; y: 50; width: 300; height: 200
        property int dragTaps: 0
        property int rightTaps: 0
        DragHandler { id: hostDrag; target: null }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: host.rightTaps++ }
        Rectangle { anchors.fill: parent; radius: 18; color: "#202636" }
        ResizeHandles {
          id: handles
          anchors.fill: parent
          badgeText: "320 × 180"
        }
      }
      WidgetSizeControls {
        id: sizeControls
        objectName: "sizeControls"
        x: 20; y: 290; width: 460
        widgetId: "battery"
        widgetCfg: desktop.config.widgets ? desktop.config.widgets.battery : ({})
        minimumHeight: 80
        actualHeight: 200
      }
    }
    TestCase {
      id: tc
      name: "ResizeHandles"
      when: root.ready
      property int passes: 0
      property int failures: 0
      SignalSpy { id: movedSpy; target: handles; signalName: "resizeMoved" }
      SignalSpy { id: startedSpy; target: handles; signalName: "resizeStarted" }
      SignalSpy { id: finishedSpy; target: handles; signalName: "resizeFinished" }
      SignalSpy { id: resetSpy; target: handles; signalName: "resetRequested" }

      function cleanup() {
        if (qtest_results.failed) { failures++; console.error("RESIZE_UI_FAILED " + qtest_results.functionName) }
        else passes++
      }
      function cleanupTestCase() { console.log("RESIZE_UI_TOTAL " + passes + " passed, " + failures + " failed") }

      function settle() { tryCompare(desktop, "dragInProgress", false); wait(30) }
      function boundsFor(card) {
        // The hidden overlay is 100x100, so give the gesture a realistic screen.
        card.resizeSession.limits.bounds = { left: 0, top: 31, right: 1920, bottom: 1020 }
        // The usable size is derived from the screen, which is 100 x 100 here.
        card.resizeSession.limits.maxWidth = 1872
        card.resizeSession.limits.maxHeight = 940
      }
      function place(card, x, y) { card.x = x; card.y = y }

      function test_a_handles_exist_only_in_edit_mode() {
        desktop.editMode = false
        var card = desktop.cardItemFor("battery")
        verify(card !== null)
        compare(findChild(card, "resizeHandles"), null)
        desktop.editMode = true
        tryVerify(function() { return findChild(card, "resizeHandles") !== null })
        var group = findChild(card, "resizeHandles")
        var names = ["nw", "n", "ne", "e", "se", "s", "sw", "w"]
        for (var i = 0; i < names.length; i++) {
          var grip = findChild(group, "resizeHandle-" + names[i])
          verify(grip !== null, names[i])
          verify(grip.x >= 0 && grip.y >= 0 && grip.x + grip.width <= group.width + 0.5
            && grip.y + grip.height <= group.height + 0.5, names[i] + " lies inside the card")
          verify(grip.width >= 12 && grip.height >= 12 || names[i].length === 1, names[i])
        }
        desktop.editMode = false
        tryCompare(card, "resizing", false)
        tryVerify(function() { return findChild(card, "resizeHandles") === null })
      }

      function test_b_pointer_path_reports_deltas_without_dragging_the_card() {
        var grip = findChild(handles, "resizeHandle-se")
        verify(grip !== null)
        movedSpy.clear(); startedSpy.clear(); finishedSpy.clear()
        mouseDrag(grip, 12, 12, 40, 25, Qt.LeftButton, Qt.NoModifier, 20)
        compare(startedSpy.count, 1)
        compare(finishedSpy.count, 1)
        compare(finishedSpy.signalArguments[0][1], false)
        verify(movedSpy.count >= 1)
        var last = movedSpy.signalArguments[movedSpy.count - 1]
        compare(last[0], "se")
        compare(last[1], 40)
        compare(last[2], 25)
        compare(last[3], false)
        compare(hostDrag.active, false)
        compare(host.x, 50)
        compare(host.y, 50)
        movedSpy.clear()
        mouseDrag(findChild(handles, "resizeHandle-w"), 5, 40, -30, 0, Qt.LeftButton, Qt.AltModifier, 20)
        compare(movedSpy.signalArguments[movedSpy.count - 1][3], true)
      }

      function test_c_double_click_and_right_click() {
        resetSpy.clear()
        var edge = findChild(handles, "resizeHandle-e")
        mouseDoubleClickSequence(edge, 5, 40)
        compare(resetSpy.count, 1)
        compare(resetSpy.signalArguments[0][0], "e")
        host.rightTaps = 0
        mouseClick(edge, 5, 40, Qt.RightButton)
        compare(host.rightTaps, 1)
        startedSpy.clear()
        mouseClick(edge, 5, 40, Qt.LeftButton)
        compare(startedSpy.count, 0)
      }

      function test_d_live_preview_then_one_commit_and_one_undo_step() {
        desktop.editMode = true
        var card = desktop.cardItemFor("battery")
        tryVerify(function() { return card.contentReady })
        card.x = 300; card.y = 200
        desktop.undoStack = []
        desktop.lastHistoryGroup = ""
        var startW = card.width, startH = card.height
        compare(desktop.config.widgets.battery.cardWidth, 0)
        card.beginResize()
        verify(card.resizing)
        boundsFor(card)
        card.updateResize("se", 47, 33, true)
        compare(card.width, Math.round(startW + 47))
        compare(card.height, Math.round(startH + 33))
        compare(card.resizeBadge, Math.round(startW + 47) + " × " + Math.round(startH + 33))
        card.updateResize("se", 60, 40, true)
        compare(card.width, Math.round(startW + 60))
        // Live in memory only: no config change, no history, nothing queued to save.
        compare(desktop.config.widgets.battery.cardWidth, 0)
        compare(desktop.config.widgets.battery.cardHeight, 0)
        compare(desktop.undoStack.length, 0)
        compare(desktop.pendingConfig, null)
        card.finishResize(false)
        settle()
        card = desktop.cardItemFor("battery")
        compare(desktop.config.widgets.battery.cardWidth, Math.round(startW + 60))
        compare(desktop.config.widgets.battery.cardHeight, Math.round(startH + 40))
        compare(desktop.config.widgets.battery.x, 300)
        compare(desktop.undoStack.length, 1)
        compare(card.width, Math.round(startW + 60))
        // The settings controls follow the new values.
        compare(findChild(sizeControls, "batteryWidthValue").text, Math.round(startW + 60) + "px")
        compare(findChild(sizeControls, "batteryHeightValue").text, Math.round(startH + 40) + "px")
        desktop.undoLayout()
        compare(desktop.config.widgets.battery.cardWidth, 0)
        compare(desktop.config.widgets.battery.cardHeight, 0)
        compare(desktop.undoStack.length, 0)
        compare(findChild(sizeControls, "batteryWidthValue").text, "Auto")
      }

      function test_e_left_and_top_handles_keep_the_far_edge() {
        desktop.undoStack = []
        var card = desktop.cardItemFor("battery")
        // Undo restores what was saved, not where the test happened to park the card.
        var savedX = desktop.config.widgets.battery.x, savedY = desktop.config.widgets.battery.y
        card.x = 400; card.y = 300
        var right = card.x + card.width, bottom = card.y + card.height
        card.beginResize()
        boundsFor(card)
        card.updateResize("nw", -30, -20, true)
        compare(Math.round(card.x + card.width), Math.round(right))
        compare(Math.round(card.y + card.height), Math.round(bottom))
        card.finishResize(false)
        settle()
        compare(desktop.config.widgets.battery.x, Math.round(right) - desktop.config.widgets.battery.cardWidth)
        compare(desktop.config.widgets.battery.y, Math.round(bottom) - desktop.config.widgets.battery.cardHeight)
        compare(desktop.undoStack.length, 1)
        desktop.undoLayout()
        compare(desktop.config.widgets.battery.cardWidth, 0)
        compare(desktop.config.widgets.battery.x, savedX)
        compare(desktop.config.widgets.battery.y, savedY)
      }

      function test_f_limits_neighbours_and_feedback() {
        desktop.undoStack = []
        var card = desktop.cardItemFor("battery"), other = desktop.cardItemFor("diskUsage")
        card.x = 300; card.y = 200
        other.x = 700; other.y = 200
        card.beginResize()
        boundsFor(card)
        // A neighbour never stops the drag: the card grows over it, up to the screen.
        card.updateResize("e", 2000, 0, true)
        verify(card.x + card.width > 700 + other.width, "grows over the neighbour")
        compare(card.x + card.width, 1920)
        compare(card.resizeLimit, "Maximum width")
        compare(card.resizeLimitW, true)
        verify(card.z >= 100, "the card being resized is above the others")
        card.updateResize("e", 400, 0, true)
        compare(card.resizeLimit, "")
        compare(card.resizeLimitW, false)
        // Cards much narrower than the old 200 px floor are allowed down to 120.
        card.updateResize("e", -2000, 0, true)
        compare(card.width, 120)
        compare(card.resizeLimit, "Minimum width")
        compare(card.resizeBadge.indexOf("120 × "), 0)
        card.updateResize("e", -2000, 0, false)
        compare(card.resizeHint, "")
        card.finishResize(true)
        settle()
        compare(desktop.undoStack.length, 0)
        compare(desktop.config.widgets.battery.cardWidth, 0)
        compare(desktop.cardItemFor("battery").width, desktop.cardItemFor("battery").widgetItem.width)
      }

      function test_f2_large_and_overlapping_sizes_are_saved_and_stay_on_top() {
        desktop.undoStack = []
        var card = desktop.cardItemFor("battery"), other = desktop.cardItemFor("diskUsage")
        card.x = 300; card.y = 200
        other.x = 700; other.y = 200
        card.beginResize()
        boundsFor(card)
        card.updateResize("se", 900, 500, true)
        card.finishResize(false)
        settle()
        card = desktop.cardItemFor("battery")
        verify(desktop.config.widgets.battery.cardWidth > 1000, "no 500 px cap")
        verify(desktop.config.widgets.battery.cardHeight > 600, "no 1000 px cap on the way up")
        compare(desktop.undoStack.length, 1)
        verify(card.z > desktop.cardItemFor("diskUsage").z, "the resized card stays above the one it covers")
        desktop.undoLayout()
        compare(desktop.config.widgets.battery.cardWidth, 0)
      }

      function test_g_auto_card_becomes_manual_in_a_single_step() {
        desktop.undoStack = []
        var card = desktop.cardItemFor("topProcesses")
        verify(!card.isManual)
        compare(desktop.config.widgets.topProcesses.x, -1)
        card.beginResize()
        verify(card.isManual)
        boundsFor(card)
        card.updateResize("e", 40, 0, true)
        card.finishResize(false)
        settle()
        verify(desktop.config.widgets.topProcesses.x >= 0)
        verify(desktop.config.widgets.topProcesses.y >= 0)
        verify(desktop.config.widgets.topProcesses.cardWidth > 0)
        compare(desktop.config.widgets.topProcesses.cardHeight, 0)
        compare(desktop.undoStack.length, 1)
        desktop.undoLayout()
        compare(desktop.config.widgets.topProcesses.x, -1)
        compare(desktop.config.widgets.topProcesses.cardWidth, 0)
      }

      function test_h_reset_to_auto_and_cancel() {
        desktop.undoStack = []
        desktop.updateWidgetConfig("battery", "cardWidth", 330)
        desktop.updateWidgetConfig("battery", "cardHeight", 260)
        desktop.undoStack = []
        desktop.lastHistoryGroup = ""
        var card = desktop.cardItemFor("battery")
        card.resetSize("e")
        compare(desktop.config.widgets.battery.cardWidth, 0)
        compare(desktop.config.widgets.battery.cardHeight, 260)
        card.resetSize("se")
        compare(desktop.config.widgets.battery.cardHeight, 0)
        compare(desktop.undoStack.length, 2)
        // Leaving edit mode mid-gesture cancels it without writing anything.
        desktop.editMode = true
        card = desktop.cardItemFor("battery")
        card.beginResize()
        boundsFor(card)
        card.updateResize("se", 50, 50, true)
        desktop.editMode = false
        verify(!card.resizing)
        settle()
        compare(desktop.config.widgets.battery.cardWidth, 0)
        compare(desktop.undoStack.length, 2)
      }

      // Presets (Center, Left, ...) lay cards out by the size they are SHOWN at:
      // a resized card must not be measured by its natural (Auto) size.
      function test_i_presets_measure_a_resized_card_by_its_shown_size() {
        desktop.undoStack = []
        // A card with a saved position (what a preset leaves behind), then resized.
        desktop.updateWidgetConfig("battery", "x", 120)
        desktop.updateWidgetConfig("battery", "y", 90)
        settle()
        desktop.updateWidgetConfig("battery", "cardWidth", 330)
        desktop.updateWidgetConfig("battery", "cardHeight", 300)
        settle()
        tryVerify(function() { return Math.abs(desktop.cardWidthFor("battery") - 330) < 1.5 }, 2000,
          "cardWidthFor reports the resized width, got " + desktop.cardWidthFor("battery"))
        tryVerify(function() { return Math.abs(desktop.cardHeightFor("battery") - 300) < 1.5 }, 2000,
          "cardHeightFor reports the resized height, got " + desktop.cardHeightFor("battery"))
        desktop.updateWidgetConfig("battery", "cardWidth", 0)
        desktop.updateWidgetConfig("battery", "cardHeight", 0)
        desktop.updateWidgetConfig("battery", "x", -1)
        desktop.updateWidgetConfig("battery", "y", -1)
        desktop.undoStack = []
        settle()
      }
    }
  }
}
