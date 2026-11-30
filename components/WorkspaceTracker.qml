import QtQuick
import Quickshell
import Quickshell.Hyprland

// The active workspace of the monitor the overlay lives on, not the focused
// one: a second monitor has its own. Instantiate once in Widgets.
//
// Quickshell's Hyprland integration is event driven, so nothing polls here.
// `activeId` is -1 whenever the answer is unknown (Hyprland not running, the
// monitor not listed yet, or the screen not set), and callers treat -1 as
// "show everything".
QtObject {
  id: root

  // The ShellScreen the overlay is on.
  property var screen: null
  // Stands in for Hyprland when set to a workspace id. Tests and demos only.
  property var override: null

  // Found by name in the monitor list (as OverlayWindow does), which re-runs
  // when the list fills in. monitorFor() would change the list mid-binding.
  readonly property var monitor: {
    var name = root.screen ? String(root.screen.name) : ""
    var list = Hyprland.monitors.values
    for (var i = 0; name !== "" && i < list.length; i++) if (list[i].name === name) return list[i]
    return null
  }
  readonly property int hyprlandId: {
    var workspace = root.monitor ? root.monitor.activeWorkspace : null
    return workspace && workspace.id > 0 ? workspace.id : -1
  }
  readonly property bool overridden: root.override !== null && root.override !== undefined
  readonly property int activeId: root.overridden ? (Number(root.override) > 0 ? Math.floor(Number(root.override)) : -1)
    : root.hyprlandId
  readonly property string source: root.overridden ? "override" : (root.monitor ? "hyprland" : "none")
}
