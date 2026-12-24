import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/WidgetConfig.js" as Config
import "../lib/WidgetTheme.js" as Theme
import "../lib/ReadingAlert.js" as Alert
import "../components"

// Full settings panel for the desktop widgets plugin.
// Opens as an overlay PanelWindow docked to the right edge, with no dimming scrim.
// All changes write through signals back to Widgets.qml which persists them.
PanelWindow {
  id: panel

  property var config: ({})
  property var gpuDevices: []
  property var displayInventory: []
  property string selectedDisplay: ""
  property bool undoAvailable: false
  property string layoutStatus: ""
  property bool layoutBusy: false
  property var cardMetrics: ({})
  property int activeWorkspace: -1
  signal displaySelected(string name)
  signal editorChanged(string key, var value)
  signal undoRequested()
  signal namedLayoutRequested(string name, string action)
  property color accentColor: Commons.Color.accent
  property color textColor: Commons.Color.foreground
  property color cardColor: Commons.Color.popups.background
  property color borderColor: Commons.Color.popups.border

  signal widgetConfigChanged(string widgetId, string key, var value)
  signal globalConfigChanged(string key, var value)
  signal colorConfigChanged(string key, var value)
  signal resetRequested()
  signal resetPositionsRequested()
  signal editModeToggleRequested()
  signal presetRequested(string preset)
  signal closeRequested()

  property bool editMode: false
  property string configError: ""
  property string colorInputError: ""
  property string layoutWarning: ""
  property string saveStatus: ""
  property bool externalConflict: false
  property bool resetArmed: false
  signal retrySaveRequested()
  signal resolveConflictRequested(bool keepLocal)

  // Collapsible widget sections — map of widgetId → bool (expanded)
  property var expandedWidgets: ({})
  property int openRevision: 0
  property string scrollTargetWidget: ""
  property int menuRevision: 0
  function shallowClone(obj) {
    if (!obj || typeof obj !== "object") return obj
    var c = {}
    for (var k in obj) c[k] = obj[k]
    return c
  }

  function toggleExpand(wid) {
    var e = shallowClone(panel.expandedWidgets)
    e[wid] = !e[wid]
    panel.expandedWidgets = e
  }

  function isExpanded(wid) {
    return !!panel.expandedWidgets[wid]
  }
  function clampViewport() {
    var maxContentY = Math.max(0,
      settingsFlickable.contentHeight - settingsFlickable.height)
    settingsFlickable.contentY = Math.max(0,
      Math.min(settingsFlickable.contentY, maxContentY))
  }

  function scrollToRequestedWidget() {
    if (!panel.scrollTargetWidget) return
    var index = Config.allWidgetIds().indexOf(panel.scrollTargetWidget)
    var section = index >= 0 ? widgetRepeater.itemAt(index) : null
    if (!section) return
    var desired = section.y - 16
    var maxY = Math.max(0, settingsFlickable.contentHeight - settingsFlickable.height)
    settingsFlickable.contentY = Math.max(0, Math.min(desired, maxY))
  }

  function settleVisiblePanel(revision) {
    if (!panel.visible || (revision !== undefined && revision !== panel.openRevision)) return
    settingsFlickable.cancelFlick()
    settingsFlickable.contentY = 0
    settingsFlickable.returnToBounds()
    panel.clampViewport()
    panel.scrollToRequestedWidget()
    settingsCard.forceActiveFocus()
  }

  function finiteNumber(value, fallback) {
    if (value === null || value === undefined || value === "") return fallback
    var n = Number(value)
    return isFinite(n) ? n : fallback
  }

  function globalValue(key, fallback) {
    var global = panel.config ? panel.config.global : null
    return finiteNumber(global ? global[key] : undefined, fallback)
  }

  function colorValue(key, fallback) {
    var colors = panel.config ? panel.config.colors : null
    return finiteNumber(colors ? colors[key] : undefined, fallback)
  }

  function widgetNumber(widget, key, fallback) {
    return finiteNumber(widget ? widget[key] : undefined, fallback)
  }

  function gpuOptions(selectedId) {
    var options = [{ value: "", label: "Automatic (first GPU)" }]
    panel.gpuDevices.forEach(function(device) { options.push({ value: device.id, label: device.name }) })
    if (selectedId && !panel.gpuDevices.some(function(device) { return device.id === selectedId }))
      options.push({ value: selectedId, label: "Disconnected GPU (" + selectedId + ")" })
    return options
  }

  function setGpuAlias(deviceId, text) {
    var monitor = Config.widgetConfig(panel.config, "systemMonitor") || {}
    var aliases = panel.shallowClone(monitor.gpuAliases || {})
    var name = String(text || "").replace(/[\x00-\x1f\x7f]/g, "").trim().slice(0, 64)
    if (name) aliases[deviceId] = name
    else delete aliases[deviceId]
    panel.widgetConfigChanged("systemMonitor", "gpuAliases", aliases)
  }


  function globalBool(key, fallback) {
    var global = panel.config ? panel.config.global : null
    var value = global ? global[key] : undefined
    return typeof value === "boolean" ? value : fallback
  }

  function coordinateText(widgetId, key) {
    var value = key === "x"
      ? Config.widgetX(panel.config, widgetId)
      : Config.widgetY(panel.config, widgetId)
    return value >= 0 ? String(Math.round(value)) : ""
  }

  function commitCoordinate(field, widgetId, key) {
    var raw = String(field.text || "").trim()
    if (raw === "") {
      panel.widgetConfigChanged(widgetId, key, -1)
      return
    }

    var value = Number(raw)
    if (!isFinite(value) || value < 0) {
      field.text = panel.coordinateText(widgetId, key)
      return
    }

    panel.widgetConfigChanged(widgetId, key, Math.round(value))
  }

  function commitColorField(value, key, label) {
    var normalized = Theme.normalizeHex(value)
    if (!normalized) {
      panel.colorInputError = label + " must be #RRGGBB or #RRGGBBAA."
      return
    }
    panel.colorInputError = ""
    panel.colorConfigChanged(key, normalized)
  }


  function resetWidgetPosition(widgetId) {
    panel.widgetConfigChanged(widgetId, "x", -1)
    panel.widgetConfigChanged(widgetId, "y", -1)
  }

  visible: false
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "io.github.tammyx44.omaglimpse.settings"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: panel.visible
    ? WlrKeyboardFocus.Exclusive
    : WlrKeyboardFocus.None

  onVisibleChanged: {
    panel.resetArmed = false
    panel.openRevision += 1
    if (visible) {
      settingsFlickable.cancelFlick()
      settingsFlickable.contentY = 0
      var revision = panel.openRevision
      Qt.callLater(function() { panel.settleVisiblePanel(revision) })
    } else {
      panel.menuRevision += 1
      widgetScrollSettle.stop()
      panel.scrollTargetWidget = ""
      settingsFlickable.cancelFlick()
    }
  }

  anchors { top: true; bottom: true; left: true; right: true }

  function show() { visible = true }
  function hide() { visible = false }

  function showWidgetSettings(widgetId) {
    if (Config.allWidgetIds().indexOf(widgetId) === -1) return
    var e = {}
    e[widgetId] = true
    panel.menuRevision += 1
    panel.expandedWidgets = e
    panel.scrollTargetWidget = widgetId
    Qt.callLater(function() { panel.scrollToRequestedWidget() })
    widgetScrollSettle.restart()
  }

  Timer {
    id: widgetScrollSettle
    interval: 250
    repeat: false
    onTriggered: {
      panel.scrollToRequestedWidget()
      panel.scrollTargetWidget = ""
    }
  }

  // --- Click-away area ---
  // No dimming scrim: the cards stay fully visible while the settings are
  // open, so changes to card style, material strength, sizes and positions can
  // be judged live. A click outside the card still closes the panel.
  Rectangle {
    anchors.fill: parent
    color: "transparent"

    MouseArea {
      anchors.fill: parent
      onClicked: panel.closeRequested()
    }
  }

  // --- Settings card ---
  BorderSurface {
    id: settingsCard
    objectName: "widgetSettingsCard"
    // Docked to the right edge on normal screens, so it does not cover the
    // middle of the desktop where the cards usually sit; centred on narrow ones.
    readonly property bool dockRight: parent.width >= 1100
    anchors.verticalCenter: parent.verticalCenter
    x: dockRight ? parent.width - width - 24 : (parent.width - width) / 2
    width: Math.min(560, Math.max(320, parent.width - 40))
    height: Math.min(820, parent.height - 40)
    color: panel.cardColor
    borderSpec: Border.surfaceSpec("settings", "border", panel.borderColor, 1)
    radius: 16
    padding: 0

    // Close on Escape
    Keys.onEscapePressed: panel.closeRequested()
    Keys.onPressed: function(event) {
      var page = Math.max(80, settingsFlickable.height * 0.8)
      if (event.key === Qt.Key_PageDown) {
        settingsFlickable.contentY += page
      } else if (event.key === Qt.Key_PageUp) {
        settingsFlickable.contentY -= page
      } else if (event.key === Qt.Key_Home) {
        settingsFlickable.contentY = 0
      } else if (event.key === Qt.Key_End) {
        settingsFlickable.contentY = settingsFlickable.contentHeight - settingsFlickable.height
      } else {
        return
      }
      panel.clampViewport()
      event.accepted = true
    }
    focus: true

    Column {
      id: cardContent
      anchors.fill: parent
      anchors.margins: 0
      spacing: 0

      // --- Header ---
      Rectangle {
        width: parent.width
        height: 52
        color: "transparent"

        Text {
          anchors.left: parent.left
          anchors.leftMargin: 20
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "Desktop Widgets Settings"
          color: panel.textColor
          font.family: Style.font.family
          font.pixelSize: 16
          font.bold: true
        }

        Rectangle {
          id: closeButton
          anchors.right: parent.right
          anchors.rightMargin: 12
          anchors.verticalCenter: parent.verticalCenter
          width: 36
          height: 36
          radius: 8
          color: closeHover.containsMouse || activeFocus
            ? Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.08)
            : "transparent"
          border.width: activeFocus ? 1 : 0
          border.color: panel.accentColor
          activeFocusOnTab: true
          Accessible.role: Accessible.Button
          Accessible.name: "Close widget settings"
          Accessible.onPressAction: panel.closeRequested()
          Keys.onReturnPressed: panel.closeRequested()
          Keys.onEnterPressed: panel.closeRequested()
          Keys.onSpacePressed: panel.closeRequested()

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "✕"
            color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
            font.family: Style.font.family
            font.pixelSize: 18
          }

          MouseArea {
            id: closeHover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              closeButton.forceActiveFocus()
              panel.closeRequested()
            }
          }
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.08)
      }

      // --- Scrollable content ---
      Flickable {
        id: settingsFlickable
        width: parent.width
        height: parent.height - 52 - 1
        contentWidth: parent.width
        contentHeight: settingsColumn.implicitHeight + 60
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        onContentHeightChanged: Qt.callLater(function() {
          if (panel.scrollTargetWidget) panel.scrollToRequestedWidget()
          else panel.clampViewport()
        })
        onHeightChanged: Qt.callLater(function() { panel.clampViewport() })

        onMovementEnded: panel.clampViewport()
        Column {
          id: settingsColumn
          width: parent.width - 40
          x: 20
          spacing: 16
          topPadding: 20

          Text {
            width: parent.width
            visible: panel.configError !== "" || panel.saveStatus !== ""
            text: panel.configError || panel.saveStatus
            textFormat: Text.PlainText
            color: panel.configError ? Commons.Color.urgent : panel.textColor
            font.family: Style.font.family
            font.pixelSize: 12
            wrapMode: Text.WordWrap
          }
          Row {
            spacing: 8
            visible: panel.configError !== ""
            Button {
              text: panel.externalConflict ? "Reload disk settings" : "Retry"
              focusable: true
              onClicked: panel.externalConflict ? panel.resolveConflictRequested(false) : panel.retrySaveRequested()
            }
            Button {
              visible: panel.externalConflict
              text: "Keep local changes"
              focusable: true
              onClicked: panel.resolveConflictRequested(true)
            }
          }

          Text {
            width: parent.width
            visible: panel.layoutWarning !== ""
            text: panel.layoutWarning
            color: Commons.Color.urgent
            font.family: Style.font.family
            font.pixelSize: 12
            wrapMode: Text.WordWrap
          }

          // ===== GENERAL =====
          PanelSectionHeader {
            text: "GENERAL"
            width: parent.width
          }

          // Card radius
          Row {
            width: parent.width
            spacing: 12
            height: 36

            Text {
              textFormat: Text.PlainText
              text: "Card Radius"
              color: panel.textColor
              font.family: Style.font.family
              font.pixelSize: 13
              width: 120
              anchors.verticalCenter: parent.verticalCenter
            }

            PanelSlider {
              width: parent.width - 120 - 50 - 24
              height: 36
              value: panel.globalValue("cardRadius", 18)
              minimum: 0
              maximum: 30
              step: 1
              integer: true
              onMoved: panel.globalConfigChanged("cardRadius", Math.round(value))
            }

            Text {
              textFormat: Text.PlainText
              text: panel.globalValue("cardRadius", 18) + "px"
              width: 50
              color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: 12
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          // Card spacing
          Row {
            width: parent.width
            spacing: 12
            height: 36

            Text {
              textFormat: Text.PlainText
              text: "Card Spacing"
              color: panel.textColor
              font.family: Style.font.family
              font.pixelSize: 13
              width: 120
              anchors.verticalCenter: parent.verticalCenter
            }

            PanelSlider {
              width: parent.width - 120 - 50 - 24
              height: 36
              value: panel.globalValue("cardSpacing", 12)
              minimum: 4
              maximum: 24
              step: 1
              integer: true
              onMoved: panel.globalConfigChanged("cardSpacing", Math.round(value))
            }

            Text {
              textFormat: Text.PlainText
              text: panel.globalValue("cardSpacing", 12) + "px"
              width: 50
              color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: 12
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          // Card style
          Row {
            width: parent.width
            spacing: 12
            height: 36

            Text {
              textFormat: Text.PlainText
              text: "Card Style"
              color: panel.textColor
              font.family: Style.font.family
              font.pixelSize: 13
              width: 120
              anchors.verticalCenter: parent.verticalCenter
            }

            WidgetDropdown {
              width: parent.width - 120 - 12
              height: 36
              label: "Card style"
              showLabel: false
              value: (panel.config.global && panel.config.global.cardStyle) || "frosted"
              hostActive: panel.visible
              dismissRevision: panel.menuRevision
              options: [
                { value: "flat", label: "Flat" },
                { value: "frosted", label: "Frosted" },
                { value: "liquid", label: "Liquid" }
              ]
              onChanged: function(value) { panel.globalConfigChanged("cardStyle", value) }
            }
          }

          Text {
            width: parent.width
            text: "0 is clear glass and 100 is a heavy frost. On a still wallpaper the card blurs that image itself, from none to about 48 px, and deepens the tint, edge and shadow. Hyprland's blur is separate and is not changed here. A video wallpaper cannot be sampled, so the slider only changes tint, edge and shadow."
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
            font.family: Style.font.family
            font.pixelSize: 11
            bottomPadding: 4
          }

          // Material strength slider
          Column {
            width: parent.width
            spacing: 4
            height: 58
            visible: ((panel.config.global && panel.config.global.cardStyle) || "frosted") !== "flat"

            Text {
              textFormat: Text.PlainText
              text: "Material strength"
              color: panel.textColor
              font.family: Style.font.family
              font.pixelSize: 12
              width: parent.width
              height: 18
              verticalAlignment: Text.AlignVCenter
            }

            Row {
              width: parent.width
              height: 36
              spacing: 12

              PanelSlider {
                width: parent.width - 50 - 12
                height: 36
                value: panel.globalValue("materialStrength", 55)
                minimum: 0
                maximum: 100
                step: 5
                integer: true
                onMoved: panel.globalConfigChanged("materialStrength", Math.round(value))
              }

              Text {
                textFormat: Text.PlainText
                text: panel.globalValue("materialStrength", 55) + "%"
                width: 50
                color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                font.family: Style.font.family
                font.pixelSize: 12
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }

          // Christmas decorations
          Row {
            width: parent.width
            spacing: 12
            height: 36

            Text {
              textFormat: Text.PlainText
              text: "Christmas"
              color: panel.textColor
              font.family: Style.font.family
              font.pixelSize: 13
              width: 120
              anchors.verticalCenter: parent.verticalCenter
            }

            WidgetDropdown {
              objectName: "christmasMode"
              width: parent.width - 120 - 12
              height: 36
              label: "Christmas decorations"
              showLabel: false
              value: (panel.config.global && panel.config.global.christmas) || "auto"
              hostActive: panel.visible
              dismissRevision: panel.menuRevision
              options: [
                { value: "auto", label: "Auto" },
                { value: "on", label: "On" },
                { value: "off", label: "Off" }
              ]
              onChanged: function(value) { panel.globalConfigChanged("christmas", value) }
            }
          }

          Text {
            width: parent.width
            text: "Snowy garlands and an ornament for each card. Auto shows them from 1 December to 6 January."
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
            font.family: Style.font.family
            font.pixelSize: 11
            bottomPadding: 4
          }

          // Sustained-reading highlight, all cards (each card can opt out)
          Toggle {
            objectName: "readingAlertsToggle"
            width: parent.width
            label: "Warn on sustained high readings"
            description: "A subtle card tint and status dot turn amber, then red, when CPU, memory, temperature or disk use stays high, or the battery stays low, for 5 seconds. Brief spikes stay quiet."
            checked: panel.globalBool("readingAlerts", true)
            onClicked: panel.globalConfigChanged("readingAlerts", !panel.globalBool("readingAlerts", true))
          }

          // Gauge color mode — global default
          Row {
            width: parent.width
            spacing: 12
            height: 36

            Text {
              textFormat: Text.PlainText
              text: "Gauge Colors"
              color: panel.textColor
              font.family: Style.font.family
              font.pixelSize: 13
              width: 120
              anchors.verticalCenter: parent.verticalCenter
            }

            // Segmented control: Semantic / Theme
            Row {
              id: globalGaugeOptions
              height: 30
              spacing: 0
              anchors.verticalCenter: parent.verticalCenter

              function choose(mode) {
                panel.globalConfigChanged("gaugeColorMode", mode)
              }
              function focusMode(mode) {
                if (mode === "semantic") globalSemanticOption.forceActiveFocus()
                else globalThemeOption.forceActiveFocus()
              }
              property string currentMode: (panel.config.global && panel.config.global.gaugeColorMode) || "semantic"

              Rectangle {
                id: globalSemanticOption
                activeFocusOnTab: true
                Accessible.role: Accessible.RadioButton
                Accessible.name: "Semantic gauge colors"
                Accessible.checkable: true
                Accessible.checked: globalGaugeOptions.currentMode === "semantic"
                width: 80; height: 30
                radius: 6
                color: parent.currentMode === "semantic"
                  ? Qt.rgba(panel.accentColor.r, panel.accentColor.g, panel.accentColor.b, 0.25)
                  : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.05)
                border.color: parent.currentMode === "semantic" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.08)
                border.width: 1
                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                    globalGaugeOptions.choose("accent")
                    globalGaugeOptions.focusMode("accent")
                  } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                    globalGaugeOptions.choose("semantic")
                    globalGaugeOptions.focusMode("semantic")
                  } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    globalGaugeOptions.choose("semantic")
                  } else return
                  event.accepted = true
                }
                Accessible.onPressAction: globalGaugeOptions.choose("semantic")

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "Semantic"
                  color: parent.parent.currentMode === "semantic" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                  font.family: Style.font.family
                  font.pixelSize: 11
                  font.bold: parent.parent.currentMode === "semantic"
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: panel.globalConfigChanged("gaugeColorMode", "semantic")
                }
              }

              Rectangle {
                id: globalThemeOption
                activeFocusOnTab: true
                Accessible.role: Accessible.RadioButton
                Accessible.name: "Theme gauge colors"
                Accessible.checkable: true
                Accessible.checked: globalGaugeOptions.currentMode === "accent"
                width: 80; height: 30
                radius: 6
                color: parent.currentMode === "accent"
                  ? Qt.rgba(panel.accentColor.r, panel.accentColor.g, panel.accentColor.b, 0.25)
                  : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.05)
                border.color: parent.currentMode === "accent" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.08)
                border.width: 1
                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                    globalGaugeOptions.choose("semantic")
                    globalGaugeOptions.focusMode("semantic")
                  } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                    globalGaugeOptions.choose("accent")
                    globalGaugeOptions.focusMode("accent")
                  } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    globalGaugeOptions.choose("accent")
                  } else return
                  event.accepted = true
                }
                Accessible.onPressAction: globalGaugeOptions.choose("accent")

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "Theme"
                  color: parent.parent.currentMode === "accent" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                  font.family: Style.font.family
                  font.pixelSize: 11
                  font.bold: parent.parent.currentMode === "accent"
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: panel.globalConfigChanged("gaugeColorMode", "accent")
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              text: {
                var m = (panel.config.global && panel.config.global.gaugeColorMode) || "semantic"
                return m === "semantic" ? "Green→Red by load" : "Follow theme accent"
              }
              color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
              font.family: Style.font.family
              font.pixelSize: 11
              width: parent.width - 120 - 180 - 24
              elide: Text.ElideRight
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          // Edit mode toggle
          Toggle {
            width: parent.width
            label: "Edit mode"
            description: "When ON: cards show a border and can be dragged. When OFF: cards are locked in place."
            checked: panel.editMode
            onClicked: panel.editModeToggleRequested()
          }

          // Position presets
          LayoutEditorControls {
            enabled: !panel.layoutBusy
            width: parent.width
            config: panel.config
            displayInventory: panel.displayInventory
            selectedDisplay: panel.selectedDisplay
            undoAvailable: panel.undoAvailable
            statusText: panel.layoutStatus
            hostActive: panel.visible
            dismissRevision: panel.menuRevision
            onDisplaySelected: function(name) { panel.displaySelected(name) }
            onEditorChanged: function(key, value) { panel.editorChanged(key, value) }
            onUndoRequested: panel.undoRequested()
            onNamedLayoutRequested: function(name, action) { panel.namedLayoutRequested(name, action) }
          }

          Text {
            textFormat: Text.PlainText
            text: "Position presets"
            color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
            font.family: Style.font.family
            font.pixelSize: 12
            width: parent.width
            topPadding: 4
          }

          Row {
            width: parent.width
            spacing: 8
            height: 32
            readonly property real cellWidth: (width - spacing * 2) / 3

            Button {
              width: parent.cellWidth
              height: parent.height
              text: "Left"
              bordered: true
              onClicked: panel.presetRequested("left")
            }
            Button {
              width: parent.cellWidth
              height: parent.height
              text: "Right"
              bordered: true
              onClicked: panel.presetRequested("right")
            }
            Button {
              width: parent.cellWidth
              height: parent.height
              text: "Top"
              bordered: true
              onClicked: panel.presetRequested("top")
            }
          }

          Row {
            width: parent.width
            spacing: 8
            height: 32
            readonly property real cellWidth: (width - spacing * 2) / 3

            Button {
              width: parent.cellWidth
              height: parent.height
              text: "Bottom"
              bordered: true
              onClicked: panel.presetRequested("bottom")
            }
            Button {
              width: parent.cellWidth
              height: parent.height
              text: "Center"
              bordered: true
              onClicked: panel.presetRequested("center")
            }
            Button {
              width: parent.cellWidth
              height: parent.height
              text: "Spread"
              bordered: true
              onClicked: panel.presetRequested("spread")
            }
          }

          // Reset all positions
          Button {
            width: parent.width
            height: 36
            bordered: true
            leftAlign: true
            text: "Reset all positions to auto"
            iconText: "↺"
            onClicked: panel.resetPositionsRequested()
          }

          PanelSeparator { width: parent.width }

          // ===== APPEARANCE =====
          PanelSectionHeader {
            text: "APPEARANCE"
            width: parent.width
          }

          // Theme mode toggle
          Toggle {
            width: parent.width
            label: "Use custom colors"
            description: "When off, widgets follow the active Omarchy theme"
            checked: panel.config.themeMode === "custom"
            onClicked: panel.globalConfigChanged("themeMode", !checked ? "custom" : "theme")
          }

          // Custom color fields (visible only in custom mode)
          Column {
            width: parent.width
            spacing: 8

            // Accent color
            Row {
              width: parent.width
              spacing: 12
              height: 36
              visible: panel.config.themeMode === "custom"

              Text {
                textFormat: Text.PlainText
                text: "Accent"
                color: panel.textColor
                font.family: Style.font.family
                font.pixelSize: 13
                width: 120
                anchors.verticalCenter: parent.verticalCenter
              }

              Rectangle {
                width: 36
                height: 36
                radius: 6
                color: Theme.hexToColor(panel.config.colors && panel.config.colors.accent) || panel.accentColor
                border.color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.2)
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
              }

              SafeTextField {
                width: 160
                height: 36
                maximumLength: 9
                text: (panel.config.colors && panel.config.colors.accent) || ""
                placeholderText: "#7aa2f7"
                Accessible.name: "Accent color"
                onEditingFinished: panel.commitColorField(text, "accent", "Accent")
              }
            }

            // Card background
            Row {
              width: parent.width
              spacing: 12
              height: 36
              visible: panel.config.themeMode === "custom"

              Text {
                textFormat: Text.PlainText
                text: "Card BG"
                color: panel.textColor
                font.family: Style.font.family
                font.pixelSize: 13
                width: 120
                anchors.verticalCenter: parent.verticalCenter
              }

              Rectangle {
                width: 36
                height: 36
                radius: 6
                color: Theme.hexToColor(panel.config.colors && panel.config.colors.cardBackground) || panel.cardColor
                border.color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.2)
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
              }

              SafeTextField {
                width: 160
                height: 36
                text: (panel.config.colors && panel.config.colors.cardBackground) || ""
                maximumLength: 9
                placeholderText: "#1a1b26"
                Accessible.name: "Card background color"
                onEditingFinished: panel.commitColorField(text, "cardBackground", "Card background")
              }
            }

            // Text color
            Row {
              width: parent.width
              spacing: 12
              height: 36
              visible: panel.config.themeMode === "custom"

              Text {
                textFormat: Text.PlainText
                text: "Text"
                color: panel.textColor
                font.family: Style.font.family
                font.pixelSize: 13
                width: 120
                anchors.verticalCenter: parent.verticalCenter
              }

              Rectangle {
                width: 36
                height: 36
                radius: 6
                color: Theme.hexToColor(panel.config.colors && panel.config.colors.textColor) || panel.textColor
                border.color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.2)
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
              }

              SafeTextField {
                width: 160
                height: 36
                text: (panel.config.colors && panel.config.colors.textColor) || ""
                maximumLength: 9
                placeholderText: "#a9b1d6"
                Accessible.name: "Widget text color"
                onEditingFinished: panel.commitColorField(text, "textColor", "Text color")
              }
            }

            // Border color
            Row {
              width: parent.width
              spacing: 12
              height: 36
              visible: panel.config.themeMode === "custom"

              Text {
                textFormat: Text.PlainText
                text: "Border"
                color: panel.textColor
                font.family: Style.font.family
                font.pixelSize: 13
                width: 120
                anchors.verticalCenter: parent.verticalCenter
              }

              Rectangle {
                width: 36
                height: 36

                radius: 6
                color: Theme.hexToColor(panel.config.colors && panel.config.colors.borderColor) || panel.borderColor
                border.color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.2)
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
              }

              SafeTextField {
                width: 160
                height: 36
                text: (panel.config.colors && panel.config.colors.borderColor) || ""
                maximumLength: 9
                placeholderText: "#ffffff"
                Accessible.name: "Widget border color"
                onEditingFinished: panel.commitColorField(text, "borderColor", "Border color")
              }

            }

            Text {
              width: parent.width
              visible: panel.config.themeMode === "custom" && panel.colorInputError !== ""
              text: panel.colorInputError
              color: Commons.Color.urgent
              font.family: Style.font.family
              font.pixelSize: 11
              wrapMode: Text.WordWrap
            }

            // Card opacity
            Row {
              width: parent.width
              spacing: 12
              height: 36

              Text {
                textFormat: Text.PlainText
                text: "Card Opacity"
                color: panel.textColor
                font.family: Style.font.family
                font.pixelSize: 13
                width: 120
                anchors.verticalCenter: parent.verticalCenter
              }

              PanelSlider {
                width: parent.width - 120 - 50 - 24
                height: 36
                value: panel.colorValue("cardOpacity", 0.55)
                minimum: 0.3
                maximum: 1.0
                step: 0.02
                onMoved: panel.colorConfigChanged("cardOpacity", Math.round(value * 100) / 100)
              }

              Text {
                textFormat: Text.PlainText
                text: Math.round(panel.colorValue("cardOpacity", 0.55) * 100) + "%"
                width: 50
                color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                font.family: Style.font.family
                font.pixelSize: 12
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            // Border opacity
            Row {
              width: parent.width
              spacing: 12
              height: 36

              Text {
                textFormat: Text.PlainText
                text: "Border Opacity"
                color: panel.textColor
                font.family: Style.font.family
                font.pixelSize: 13
                width: 120
                anchors.verticalCenter: parent.verticalCenter
              }

              PanelSlider {
                width: parent.width - 120 - 50 - 24
                height: 36
                value: panel.colorValue("borderOpacity", 0.12)
                minimum: 0
                maximum: 1.0
                step: 0.02
                onMoved: panel.colorConfigChanged("borderOpacity", Math.round(value * 100) / 100)
              }

              Text {
                textFormat: Text.PlainText
                text: Math.round(panel.colorValue("borderOpacity", 0.12) * 100) + "%"
                width: 50
                color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                font.family: Style.font.family
                font.pixelSize: 12
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }

          PanelSeparator { width: parent.width }

          // ===== WIDGETS =====
          PanelSectionHeader {
            text: "WIDGETS"
            width: parent.width
          }

          Repeater {
            id: widgetRepeater
            model: Config.allWidgetIds()

            Column {
              id: widgetSection
              required property var modelData
              required property int index

              width: parent.width
              spacing: 4

              readonly property string wid: modelData
              readonly property var wcfg: Config.widgetConfig(panel.config, wid) || {}
              readonly property bool expanded: panel.isExpanded(wid)

              // Widget header row: expand chevron + name + enable toggle
              Rectangle {
                width: parent.width
                height: 32
                color: "transparent"
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: (widgetSection.expanded ? "Collapse " : "Expand ")
                  + Config.widgetDisplayName(widgetSection.wid)
                Keys.onReturnPressed: panel.toggleExpand(widgetSection.wid)
                Keys.onEnterPressed: panel.toggleExpand(widgetSection.wid)
                Keys.onSpacePressed: panel.toggleExpand(widgetSection.wid)

                MouseArea {
                  anchors.fill: parent
                  onClicked: panel.toggleExpand(widgetSection.wid)
                  cursorShape: Qt.PointingHandCursor
                }

                Row {
                  anchors.fill: parent
                  spacing: 8

                  Text {
                    textFormat: Text.PlainText
                    text: widgetSection.expanded ? "▼" : "▶"
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.58)
                    font.family: Style.font.family
                    font.pixelSize: 9
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: Config.widgetDisplayName(widgetSection.wid)
                    color: widgetSection.wcfg.enabled !== false
                      ? panel.textColor
                      : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.58)
                    font.family: Style.font.family
                    font.pixelSize: 13
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 12 - 40 - 8
                    elide: Text.ElideRight
                  }
                }

                // Enable toggle (compact, always visible on the right)
                CompactToggle {
                  checked: widgetSection.wcfg.enabled !== false
                  textColor: panel.textColor
                  accentColor: panel.accentColor
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  width: 100

                  onToggled: panel.widgetConfigChanged(widgetSection.wid, "enabled", value)
                }
              }

              // Expanded settings (collapsible)
              Column {
                id: expandedSettings
                width: parent.width
                spacing: 4
                leftPadding: 20
                readonly property real rowWidth: Math.max(0, width - leftPadding - rightPadding)
                readonly property real labelWidth: 100
                visible: widgetSection.expanded

                // Position controls — X/Y fields + reset
                Row {
                  id: positionRow
                  width: expandedSettings.rowWidth
                  spacing: 8
                  height: 28

                  readonly property bool hasManualPosition:
                    Config.widgetX(panel.config, widgetSection.wid) >= 0
                    || Config.widgetY(panel.config, widgetSection.wid) >= 0

                  Text {
                    textFormat: Text.PlainText
                    text: "Position"
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    width: expandedSettings.labelWidth
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Row {
                    id: positionControls
                    width: Math.max(0, parent.width - expandedSettings.labelWidth - parent.spacing)
                    height: parent.height
                    spacing: 8

                    Row {
                      width: 98
                      height: parent.height
                      spacing: 8

                      Text {
                        textFormat: Text.PlainText
                        text: "X"
                        width: 12
                        color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                        font.family: Style.font.family
                        font.pixelSize: 10
                        anchors.verticalCenter: parent.verticalCenter
                      }

                      SafeTextField {
                        objectName: widgetSection.wid + "PositionX"
                        width: 78
                        height: 28
                        font.pixelSize: 11
                        verticalAlignment: TextInput.AlignVCenter
                        text: panel.coordinateText(widgetSection.wid, "x")
                        placeholderText: "Auto"
                        Accessible.name: Config.widgetDisplayName(widgetSection.wid) + " X position"
                        horizontalAlignment: Text.AlignHCenter
                        anchors.verticalCenter: parent.verticalCenter
                        selectByMouse: true
                        maximumLength: 5
                        allowedPattern: /^[0-9]*$/
                        onEditingFinished: panel.commitCoordinate(this, widgetSection.wid, "x")
                      }
                    }

                    Row {
                      width: 98
                      height: parent.height
                      spacing: 8

                      Text {
                        textFormat: Text.PlainText
                        text: "Y"
                        width: 12
                        color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                        font.family: Style.font.family
                        font.pixelSize: 10
                        anchors.verticalCenter: parent.verticalCenter
                      }

                      SafeTextField {
                        objectName: widgetSection.wid + "PositionY"
                        width: 78
                        height: 28
                        font.pixelSize: 11
                        verticalAlignment: TextInput.AlignVCenter
                        text: panel.coordinateText(widgetSection.wid, "y")
                        placeholderText: "Auto"
                        Accessible.name: Config.widgetDisplayName(widgetSection.wid) + " Y position"
                        horizontalAlignment: Text.AlignHCenter
                        anchors.verticalCenter: parent.verticalCenter
                        selectByMouse: true
                        maximumLength: 5
                        allowedPattern: /^[0-9]*$/
                        onEditingFinished: panel.commitCoordinate(this, widgetSection.wid, "y")
                      }
                    }


                    Button {
                      width: 78
                      height: 28
                      text: "Auto"
                      tooltipText: "Reset position to automatic"
                      fontSize: 11
                      horizontalPadding: 6
                      verticalPadding: 0
                      bordered: true
                      focusable: true
                      enabled: positionRow.hasManualPosition
                      opacity: enabled ? 1 : 0.35
                      anchors.verticalCenter: parent.verticalCenter
                      onClicked: panel.resetWidgetPosition(widgetSection.wid)
                    }
                  }
                }

                Text {
                  width: expandedSettings.rowWidth
                  visible: widgetSection.wid === "battery" || widgetSection.wid === "media"
                  text: "Updates automatically from " + (widgetSection.wid === "battery" ? "UPower" : "MPRIS")
                  color: panel.textColor
                  font.family: Style.font.family
                  font.pixelSize: 11
                  wrapMode: Text.WordWrap
                }

                // Refresh interval
                Row {
                  visible: widgetSection.wid !== "battery" && widgetSection.wid !== "media"
                  width: expandedSettings.rowWidth
                  spacing: 8
                  height: 28

                  Text {
                    textFormat: Text.PlainText
                    text: "Refresh"
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    width: expandedSettings.labelWidth
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  PanelSlider {
                    width: parent.width - expandedSettings.labelWidth - 50 - 16
                    height: 28
                    value: Config.widgetRefreshInterval(panel.config, widgetSection.wid)
                    minimum: 500
                    maximum: 30000
                    step: 500
                    integer: true
                    onMoved: panel.widgetConfigChanged(widgetSection.wid, "refreshInterval", Math.round(value))
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: (Config.widgetRefreshInterval(panel.config, widgetSection.wid) / 1000).toFixed(1) + "s"
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    width: 50
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Independent width/height with a natural-size reset for every card.
                WidgetSizeControls {
                  width: expandedSettings.rowWidth
                  widgetId: widgetSection.wid
                  widgetCfg: widgetSection.wcfg
                  labelWidth: expandedSettings.labelWidth
                  minimumHeight: widgetSection.wcfg.enabled !== false && panel.cardMetrics[widgetSection.wid]
                    ? panel.cardMetrics[widgetSection.wid].minimumHeight : 56
                  minimumWidth: widgetSection.wcfg.enabled !== false && panel.cardMetrics[widgetSection.wid]
                    && panel.cardMetrics[widgetSection.wid].minimumWidth ? panel.cardMetrics[widgetSection.wid].minimumWidth : 120
                  maximumWidth: panel.screen ? Math.max(120, panel.screen.width - 48) : 3840
                  maximumHeight: panel.screen ? Math.max(56, panel.screen.height - 48) : 2160
                  actualHeight: panel.cardMetrics[widgetSection.wid] ? panel.cardMetrics[widgetSection.wid].height : 0
                  enabled: !panel.layoutBusy
                  textColor: panel.textColor
                  accentColor: panel.accentColor
                  onDimensionChanged: function(key, value) { panel.widgetConfigChanged(widgetSection.wid, key, value) }
                }

                // Card opacity — available for ALL widgets
                Row {
                  width: expandedSettings.rowWidth
                  spacing: 8
                  height: 28

                  Text {
                    textFormat: Text.PlainText
                    text: "Widget fade"
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    width: expandedSettings.labelWidth
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  PanelSlider {
                    width: parent.width - expandedSettings.labelWidth - 50 - 16
                    height: 28
                    value: {
                      return panel.widgetNumber(widgetSection.wcfg, "cardOpacity", 1) * 100
                    }
                    minimum: 10
                    maximum: 100
                    step: 5
                    integer: true
                    onMoved: panel.widgetConfigChanged(widgetSection.wid, "cardOpacity", Math.round(value) / 100)
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: {
                      return Math.round(panel.widgetNumber(widgetSection.wcfg, "cardOpacity", 1) * 100) + "%"
                    }
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    width: 50
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Click-through toggle — available for ALL widgets
                CompactToggle {
                  width: expandedSettings.rowWidth
                  label: "Click-through (ignore all mouse input)"
                  checked: widgetSection.wcfg.clickThrough === true
                  onToggled: panel.widgetConfigChanged(widgetSection.wid, "clickThrough", value)
                }

                // Sustained-reading highlight for this card
                CompactToggle {
                  objectName: widgetSection.wid + "ReadingAlertToggle"
                  width: expandedSettings.rowWidth
                  visible: Alert.supports(widgetSection.wid)
                  enabled: panel.globalBool("readingAlerts", true)
                  opacity: enabled ? 1 : 0.5
                  label: widgetSection.wid === "battery" ? "Warn when the battery stays low"
                    : widgetSection.wid === "diskUsage" ? "Warn when a disk stays nearly full"
                    : "Warn on sustained high readings"
                  checked: widgetSection.wcfg.readingAlert !== false
                  onToggled: panel.widgetConfigChanged(widgetSection.wid, "readingAlert", value)
                }

                // Which workspaces this card shows on (empty = all)
                WorkspaceControls {
                  width: expandedSettings.rowWidth
                  widgetId: widgetSection.wid
                  workspaces: widgetSection.wcfg.workspaces
                  activeWorkspace: panel.activeWorkspace
                  labelWidth: expandedSettings.labelWidth
                  textColor: panel.textColor
                  accentColor: panel.accentColor
                  onWorkspacesCommitted: function(list) { panel.widgetConfigChanged(widgetSection.wid, "workspaces", list) }
                }

                // Per-widget gauge size (for widgets that use gauges)
                Row {
                  width: expandedSettings.rowWidth
                  spacing: 8
                  height: 28
                  visible: widgetSection.wid === "systemMonitor"
                    || widgetSection.wid === "battery"
                    || widgetSection.wid === "networkSpeed"

                  Text {
                    textFormat: Text.PlainText
                    text: "Gauge Size"
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    width: expandedSettings.labelWidth
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  PanelSlider {
                    width: parent.width - expandedSettings.labelWidth - 60 - 16
                    height: 28
                    value: panel.widgetNumber(widgetSection.wcfg, "gaugeDiameter", widgetSection.wid === "battery" ? 94 : 110)
                    minimum: 60
                    maximum: widgetSection.wid === "battery" ? 100 : 160
                    step: 5
                    integer: true
                    onMoved: panel.widgetConfigChanged(widgetSection.wid, "gaugeDiameter", Math.round(value))
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: panel.widgetNumber(widgetSection.wcfg, "gaugeDiameter", widgetSection.wid === "battery" ? 94 : 110) + "px"
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    width: 60
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Per-widget gauge color mode (overrides global)
                Row {
                  width: expandedSettings.rowWidth
                  spacing: 8
                  height: 30
                  visible: widgetSection.wid === "systemMonitor"
                    || widgetSection.wid === "battery"
                    || widgetSection.wid === "networkSpeed"
                    || widgetSection.wid === "temperature"

                  Text {
                    textFormat: Text.PlainText
                    text: "Gauge Color"
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    width: expandedSettings.labelWidth
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  // Segmented: Auto / Semantic / Theme
                  Row {
                    id: perGaugeOptions
                    height: 28
                    spacing: 3
                    anchors.verticalCenter: parent.verticalCenter

                    property string perMode: widgetSection.wcfg.gaugeColorMode || "auto"
                    function choose(mode) {
                      panel.widgetConfigChanged(widgetSection.wid, "gaugeColorMode", mode)
                    }
                    function move(mode) {
                      choose(mode)
                      if (mode === "auto") perGlobalOption.forceActiveFocus()
                      else if (mode === "semantic") perSemanticOption.forceActiveFocus()
                      else perThemeOption.forceActiveFocus()
                    }

                    Rectangle {
                      id: perGlobalOption
                      width: 56; height: 28; radius: 6
                      activeFocusOnTab: true
                      Accessible.role: Accessible.RadioButton
                      Accessible.name: "Use global gauge colors"
                      Accessible.checkable: true
                      Accessible.checked: perGaugeOptions.perMode === "auto"
                      Accessible.onPressAction: perGaugeOptions.choose("auto")
                      color: parent.perMode === "auto"
                        ? Qt.rgba(panel.accentColor.r, panel.accentColor.g, panel.accentColor.b, 0.2)
                        : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.04)
                      border.color: parent.perMode === "auto" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.06)
                      border.width: activeFocus ? 2 : 1
                      Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                          perGaugeOptions.move("semantic")
                        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                          perGaugeOptions.move("accent")
                        } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                          perGaugeOptions.choose("auto")
                        } else return
                        event.accepted = true
                      }
                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "Global"
                        color: parent.parent.perMode === "auto" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                        font.family: Style.font.family; font.pixelSize: 10; font.bold: parent.parent.perMode === "auto"
                      }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          perGaugeOptions.choose("auto")
                          perGlobalOption.forceActiveFocus()
                        } }
                    }

                    Rectangle {
                      id: perSemanticOption
                      width: 70; height: 28; radius: 6
                      activeFocusOnTab: true
                      Accessible.role: Accessible.RadioButton
                      Accessible.name: "Use semantic gauge colors"
                      Accessible.checkable: true
                      Accessible.checked: perGaugeOptions.perMode === "semantic"
                      Accessible.onPressAction: perGaugeOptions.choose("semantic")
                      color: parent.perMode === "semantic"
                        ? Qt.rgba(panel.accentColor.r, panel.accentColor.g, panel.accentColor.b, 0.2)
                        : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.04)
                      border.color: parent.perMode === "semantic" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.06)
                      border.width: activeFocus ? 2 : 1
                      Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                          perGaugeOptions.move("accent")
                        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                          perGaugeOptions.move("auto")
                        } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                          perGaugeOptions.choose("semantic")
                        } else return
                        event.accepted = true
                      }
                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "Semantic"
                        color: parent.parent.perMode === "semantic" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                        font.family: Style.font.family; font.pixelSize: 10; font.bold: parent.parent.perMode === "semantic"
                      }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          perGaugeOptions.choose("semantic")
                          perSemanticOption.forceActiveFocus()
                        } }
                    }

                    Rectangle {
                      id: perThemeOption
                      width: 60; height: 28; radius: 6
                      activeFocusOnTab: true
                      Accessible.role: Accessible.RadioButton
                      Accessible.name: "Use theme accent for gauge colors"
                      Accessible.checkable: true
                      Accessible.checked: perGaugeOptions.perMode === "accent"
                      Accessible.onPressAction: perGaugeOptions.choose("accent")
                      color: parent.perMode === "accent"
                        ? Qt.rgba(panel.accentColor.r, panel.accentColor.g, panel.accentColor.b, 0.2)
                        : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.04)
                      border.color: parent.perMode === "accent" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.06)
                      border.width: activeFocus ? 2 : 1
                      Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                          perGaugeOptions.move("auto")
                        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                          perGaugeOptions.move("semantic")
                        } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                          perGaugeOptions.choose("accent")
                        } else return
                        event.accepted = true
                      }
                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "Theme"
                        color: parent.parent.perMode === "accent" ? panel.accentColor : Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                        font.family: Style.font.family; font.pixelSize: 10; font.bold: parent.parent.perMode === "accent"
                      }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          perGaugeOptions.choose("accent")
                          perThemeOption.forceActiveFocus()
                        } }
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: {
                      var m = widgetSection.wcfg.gaugeColorMode || "auto"
                      if (m === "auto") return "Uses global setting"
                      if (m === "semantic") return "Green→Red"
                      return "Theme accent"
                    }
                    color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.58)
                    font.family: Style.font.family
                    font.pixelSize: 10
                    width: parent.width - expandedSettings.labelWidth - 200 - 16
                    elide: Text.ElideRight
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                // Widget-specific options (compact toggles)
                Column {
                  width: expandedSettings.rowWidth
                  spacing: 2
                  visible: widgetSection.wid === "systemMonitor"

                  CompactToggle {
                    label: "Show CPU gauge"
                    checked: widgetSection.wcfg.showCpu !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showCpu", value)
                  }
                  CompactToggle {
                    label: "Show RAM gauge"
                    checked: widgetSection.wcfg.showRam !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showRam", value)
                  }
                  CompactToggle {
                    label: "Show GPU gauge"
                    checked: widgetSection.wcfg.showGpu !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showGpu", value)
                  }
                  CompactToggle {
                    label: "Show CPU and RAM trend"
                    checked: widgetSection.wcfg.showHistory !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showHistory", value)
                  }

                  Row {
                    width: parent.width
                    spacing: 8
                    height: 28
                    Text {
                      text: "Selected GPU"
                      textFormat: Text.PlainText
                      width: expandedSettings.labelWidth
                      color: panel.textColor
                      font.family: Style.font.family
                      font.pixelSize: 11
                      anchors.verticalCenter: parent.verticalCenter
                    }
                    WidgetDropdown {
                      objectName: "gpuSelectedDropdown"
                      width: Math.max(140, parent.width - expandedSettings.labelWidth - 8)
                      height: 28
                      label: "Selected GPU"
                      showLabel: false
                      value: widgetSection.wcfg.gpuDevice || ""
                      hostActive: panel.visible && widgetSection.expanded
                      dismissRevision: panel.menuRevision
                      options: panel.gpuOptions(value)
                      onChanged: function(value) { panel.widgetConfigChanged("systemMonitor", "gpuDevice", value) }
                    }
                  }
                  Text {
                    width: parent.width
                    text: "Scroll over the GPU gauge or drag horizontally to switch. Your selection is remembered."
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Theme.resolveMutedColor(panel.textColor)
                    font.family: Style.font.family
                    font.pixelSize: 11
                    topPadding: 6
                    bottomPadding: 6
                  }
                  Repeater {
                    model: panel.gpuDevices
                    delegate: Column {
                      required property var modelData
                      width: expandedSettings.rowWidth
                      spacing: 4
                      Text {
                        width: parent.width
                        text: modelData.name + " · " + modelData.kind
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.resolveMutedColor(panel.textColor)
                        font.family: Style.font.family
                        font.pixelSize: 10
                        topPadding: 6
                      }
                      SafeTextField {
                        objectName: "gpuAlias-" + modelData.id
                        width: parent.width
                        height: 30
                        text: (widgetSection.wcfg.gpuAliases || {})[modelData.id] || ""
                        placeholderText: "Custom name (optional)"
                        maximumLength: 64
                        selectByMouse: true
                        font.pixelSize: 11
                        Accessible.name: "Custom name for " + modelData.name
                        onEditingFinished: panel.setGpuAlias(modelData.id, text)
                      }
                    }
                  }
                }

                Column {
                  width: expandedSettings.rowWidth
                  spacing: 2
                  visible: widgetSection.wid === "battery"

                  CompactToggle {
                    label: "Show battery power (W)"
                    checked: widgetSection.wcfg.showPower !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showPower", value)
                  }
                  Text {
                    width: parent.width
                    text: "Power entering or leaving the battery, not charger or wall power."
                    color: panel.textColor
                    font.family: Style.font.family
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                  }
                  CompactToggle {
                    label: "Show power profiles"
                    checked: widgetSection.wcfg.showProfiles !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showProfiles", value)
                  }
                }

                Column {
                  width: expandedSettings.rowWidth
                  spacing: 2
                  visible: widgetSection.wid === "media"

                  CompactToggle {
                    label: "Show album art"
                    checked: widgetSection.wcfg.showAlbumArt !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showAlbumArt", value)
                  }
                  CompactToggle {
                    label: "Show playback controls"
                    checked: widgetSection.wcfg.showControls !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showControls", value)
                  }
                }

                // Top processes: process count + sort
                Column {
                  width: expandedSettings.rowWidth
                  spacing: 4
                  visible: widgetSection.wid === "topProcesses"

                  Row {
                    width: parent.width
                    spacing: 8
                    height: 28

                    Text {
                      textFormat: Text.PlainText
                      text: "Process count"
                      color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                      font.family: Style.font.family
                      font.pixelSize: 11
                      width: expandedSettings.labelWidth
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    PanelSlider {
                      width: parent.width - expandedSettings.labelWidth - 30 - 24
                      height: 28
                      value: panel.widgetNumber(widgetSection.wcfg, "processCount", 5)
                      minimum: 1
                      maximum: 15
                      step: 1
                      integer: true
                      onMoved: panel.widgetConfigChanged(widgetSection.wid, "processCount", Math.round(value))
                    }

                    Text {
                      textFormat: Text.PlainText
                      text: panel.widgetNumber(widgetSection.wcfg, "processCount", 5)
                      width: 30
                      color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.65)
                      font.family: Style.font.family
                      font.pixelSize: 11
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }

                  Row {
                    width: parent.width
                    spacing: 8
                    height: 28

                    Text {
                      textFormat: Text.PlainText
                      text: "Sort by"
                      color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                      font.family: Style.font.family
                      font.pixelSize: 11
                      width: expandedSettings.labelWidth
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    WidgetDropdown {
                      width: 140
                      height: 28
                      value: widgetSection.wcfg.sortBy || "cpu"
                      hostActive: panel.visible && widgetSection.expanded
                      dismissRevision: panel.menuRevision
                      options: [
                        { value: "cpu", label: "CPU usage" },
                        { value: "mem", label: "Memory usage" }
                      ]
                      onChanged: function(value) { panel.widgetConfigChanged(widgetSection.wid, "sortBy", value) }
                    }
                  }
                }

                // Network speed: interface picker
                // Interfaces are discovered dynamically from /proc/net/dev
                Column {
                  width: expandedSettings.rowWidth
                  spacing: 4
                  visible: widgetSection.wid === "networkSpeed"

                  // Read /proc/net/dev once to discover available interfaces
                  FileView {
                    id: netDevDiscovery
                    path: "/proc/net/dev"
                    watchChanges: false
                    printErrors: false
                    onLoaded: {
                      var lines = String(text() || "").split("\n")
                      var opts = [{ value: "auto", label: "Auto-detect" }]
                      for (var i = 2; i < lines.length; i++) {
                        var line = lines[i].trim()
                        if (!line) continue
                        var match = line.match(/^(\S+):/)
                        if (!match) continue
                        var iface = match[1]
                        if (iface === "lo") continue
                        var label = iface
                        if (iface.indexOf("wl") === 0) label = iface + " (WiFi)"
                        else if (iface.indexOf("en") === 0) label = iface + " (Ethernet)"
                        opts.push({ value: iface, label: label })
                      }
                      ifaceDropdown.options = opts
                    }
                  }

                  Row {
                    width: parent.width
                    spacing: 8
                    height: 28

                    Text {
                      textFormat: Text.PlainText
                      text: "Interface"
                      color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                      font.family: Style.font.family
                      font.pixelSize: 11
                      width: expandedSettings.labelWidth
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    WidgetDropdown {
                      id: ifaceDropdown
                      width: 160
                      height: 28
                      value: widgetSection.wcfg.interface || "auto"
                      hostActive: panel.visible && widgetSection.expanded
                      dismissRevision: panel.menuRevision
                      options: [{ value: "auto", label: "Auto-detect" }]
                      onChanged: function(value) { panel.widgetConfigChanged(widgetSection.wid, "interface", value) }
                    }
                  }
                }

                // Network gauge reference and bounded traffic history.
                Column {
                  width: expandedSettings.rowWidth; spacing: 8
                  visible: widgetSection.wid === "networkSpeed"
                  Text { text: "Gauge scale"; color: panel.textColor; font.family: Style.font.family; font.pixelSize: 12 }
                  WidgetDropdown {
                    objectName: widgetSection.wid === "networkSpeed" ? "networkScaleDropdown" : ""
                    width: parent.width; height: 32
                    value: widgetSection.wcfg.scaleMode || "auto"
                    hostActive: panel.visible && widgetSection.expanded
                    dismissRevision: panel.menuRevision
                    options: [{value: "auto", label: "Automatic"}, {value: "fixed", label: "Fixed limit"}]
                    onChanged: function(value) { panel.widgetConfigChanged(widgetSection.wid, "scaleMode", value) }
                  }
                  Text { width: parent.width; visible: widgetSection.wcfg.scaleMode === "fixed"; text: "Scale limit (MB/s)"; color: panel.textColor; font.family: Style.font.family; font.pixelSize: 12 }
                  Rectangle {
                    width: parent.width; height: 34; radius: 6
                    visible: widgetSection.wcfg.scaleMode === "fixed"
                    color: panel.cardColor; border.width: 1; border.color: scaleInput.activeFocus ? panel.accentColor : panel.borderColor
                    SafeTextField {
                      id: scaleInput
                      anchors.fill: parent; anchors.margins: 8
                      text: String(widgetSection.wcfg.scaleLimitMbps || 5)
                      color: panel.textColor; font.family: Style.font.family; font.pixelSize: 12
                      selectByMouse: true; clip: true; maximumLength: 10; framed: false
                      Accessible.name: "Network gauge limit in megabytes per second"
                      allowedPattern: /^[0-9]{0,6}(\.[0-9]{0,2})?$/
                      onEditingFinished: {
                        var n = Number(text)
                        if (isFinite(n) && n >= 0.01 && n <= 100000) panel.widgetConfigChanged(widgetSection.wid, "scaleLimitMbps", n)
                        else text = String(widgetSection.wcfg.scaleLimitMbps || 5)
                      }
                    }
                  }
                  Toggle {
                    width: parent.width; label: "Traffic history"
                    description: "Show recent upload and download activity."
                    checked: widgetSection.wcfg.showHistory !== false
                    onClicked: panel.widgetConfigChanged(widgetSection.wid, "showHistory", !checked)
                  }
                }

                // Disk usage: info text
                Text {
                  textFormat: Text.PlainText
                  text: "Shows all real filesystems. Pseudo-filesystems are filtered automatically."
                  color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.58)
                  font.family: Style.font.family
                  font.pixelSize: 11
                  width: expandedSettings.rowWidth
                  wrapMode: Text.WordWrap
                  visible: widgetSection.wid === "diskUsage"
                }

                // Temperature: sensor toggles
                Column {
                  width: expandedSettings.rowWidth
                  spacing: 2
                  visible: widgetSection.wid === "temperature"

                  Row {
                    width: parent.width
                    height: 28
                    spacing: 8

                    Text {
                      textFormat: Text.PlainText
                      text: "Temperature unit"
                      color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.72)
                      font.family: Style.font.family
                      font.pixelSize: 11
                      width: expandedSettings.labelWidth
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    WidgetDropdown {
                      width: 160
                      height: 28
                      value: widgetSection.wcfg.unit === "fahrenheit" ? "fahrenheit" : "celsius"
                      hostActive: panel.visible && widgetSection.expanded
                      dismissRevision: panel.menuRevision
                      options: [
                        { value: "celsius", label: "Celsius (°C)" },
                        { value: "fahrenheit", label: "Fahrenheit (°F)" }
                      ]
                      onChanged: function(value) { panel.widgetConfigChanged(widgetSection.wid, "unit", value) }
                    }
                  }

                  CompactToggle {
                    label: "Show CPU temperature"
                    checked: widgetSection.wcfg.sensors
                      ? widgetSection.wcfg.sensors.indexOf("cpu") !== -1 : true
                    onToggled: {
                      var s = widgetSection.wcfg.sensors ? widgetSection.wcfg.sensors.slice() : ["cpu", "gpu"]
                      if (value) { if (s.indexOf("cpu") === -1) s.push("cpu") }
                      else { s = s.filter(function(x) { return x !== "cpu" }) }
                      panel.widgetConfigChanged(widgetSection.wid, "sensors", s)
                    }
                  }
                  CompactToggle {
                    label: "Show GPU temperature"
                    checked: widgetSection.wcfg.sensors
                      ? widgetSection.wcfg.sensors.indexOf("gpu") !== -1 : true
                    onToggled: {
                      var s = widgetSection.wcfg.sensors ? widgetSection.wcfg.sensors.slice() : ["cpu", "gpu"]
                      if (value) { if (s.indexOf("gpu") === -1) s.push("gpu") }
                      else { s = s.filter(function(x) { return x !== "gpu" }) }
                      panel.widgetConfigChanged(widgetSection.wid, "sensors", s)
                    }
                  }
                  CompactToggle {
                    label: "Show fan speed"
                    checked: widgetSection.wcfg.showFan !== false
                    onToggled: {
                      panel.widgetConfigChanged(widgetSection.wid, "showFan", value)
                    }
                  }
                  CompactToggle {
                    label: "Show temperature trend"
                    checked: widgetSection.wcfg.showHistory !== false
                    onToggled: panel.widgetConfigChanged(widgetSection.wid, "showHistory", value)
                  }
                }
              }

              Rectangle {
                width: parent.width
                height: 1
                color: Qt.rgba(panel.textColor.r, panel.textColor.g, panel.textColor.b, 0.06)
                visible: widgetSection.index < Config.allWidgetIds().length - 1
              }
            }
          }

          // Reset button
          Button {
            text: panel.resetArmed ? "Confirm reset to defaults" : "Reset to defaults"
            iconText: "↺"
            focusable: true
            onClicked: {
              if (panel.resetArmed) {
                panel.resetRequested()
                panel.resetArmed = false
              } else panel.resetArmed = true
            }
            anchors.horizontalCenter: parent.horizontalCenter
          }

          bottomPadding: 20
        }
      }
    }
  }
}
