import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Bar widget: gear icon that opens the desktop widgets settings panel.
// Uses BarIconButton for consistent Omarchy bar styling.
BarWidget {
  id: root
  moduleName: "io.github.tammyx44.omaglimpse"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Process {
    id: ipcCall
    command: ["omarchy-shell", "io.github.tammyx44.omaglimpse", "openSettings"]
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf0e4"
    tooltipText: "Widget Settings"
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) return
      if (root.bar && root.bar.shell && typeof root.bar.shell.toggle === "function") {
        root.bar.shell.toggle(root.moduleName, '{"action":"openSettings"}')
        return
      }
      ipcCall.running = false
      ipcCall.running = true
    }
  }
}
