import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/WidgetConfig.js" as Config
import "lib/Christmas.js" as Christmas
import "lib/WidgetTheme.js" as Theme
import "lib/WidgetLayout.js" as Layout
import "lib/WidgetResize.js" as Resize
import "lib/SizeTier.js" as Tier
import "lib/WidgetSizing.js" as Sizing
import "lib/LayoutProfiles.js" as Profiles
import "lib/WorkspaceRules.js" as Workspaces
import "lib/GlassTokens.js" as Glass
import "widgets"
import "components"
import "settings"

// Desktop Widgets — floating overlay cards on the desktop.
//
// Architecture:
//   - One full-screen PanelWindow (WlrLayer.Bottom, no exclusion)
//   - Every card is freely positioned via its own x/y in config
//   - Cards are draggable only when edit mode is ON
//   - Edit mode toggles a visual highlight border + enables dragging
//   - Input mask expands to full screen during drag so DragHandler stays active
//   - Right-click a card for context menu (via TapHandler, no overlay MouseArea)
//   - Config persisted to ~/.config/omarchy/tammy-widgets.json
//   - File watcher is suppressed during saves to avoid feedback loops

PanelWindow {
  id: root

  property var shell: null
  property var manifest: null

  property var config: Config.defaultConfig()

  readonly property var displayInventory: {
    var result = []
    for (var i = 0; i < Quickshell.screens.length; i++) {
      var s = Quickshell.screens[i]
      if (s.width > 0 && s.height > 0) result.push({ name: s.name, width: s.width,
        height: s.height, scale: s.devicePixelRatio, x: s.x, y: s.y })
    }
    return result
  }
  readonly property string setupKey: Profiles.topologyKey(root.displayInventory)
  readonly property string selectedDisplay: {
    var preferred = (root.config.monitorDisplays || {})[root.setupKey]
    for (var i = 0; i < root.displayInventory.length; i++)
      if (root.displayInventory[i].name === preferred) return preferred
    return root.displayInventory.length ? root.displayInventory[0].name : ""
  }
  screen: {
    for (var i = 0; i < Quickshell.screens.length; i++)
      if (Quickshell.screens[i].name === root.selectedDisplay) return Quickshell.screens[i]
    return null
  }
  readonly property string currentLayoutKey: root.selectedDisplay
    ? Profiles.profileKey(root.displayInventory, root.selectedDisplay) : ""
  property string activeLayoutKey: ""
  property var outgoingLayoutSnapshot: null
  readonly property bool layoutSwitchPending: root.configLoaded && root.currentLayoutKey !== ""
    && root.activeLayoutKey !== root.currentLayoutKey
  property bool fitMonitorLayoutPending: false
  property string layoutStatus: ""
  property var undoStack: []
  property string lastHistoryGroup: ""
  property real lastHistoryAt: 0
  property real guideX: -1
  property real guideY: -1
  // Resize in progress: the card is previewed through a private copy of the
  // config, so nothing is written or saved until the pointer is released.
  property string resizingId: ""
  property var resizePreviewConfig: null
  property var resizeMatches: []

  function beginMonitorSwitch() {
    if (!root.configLoaded || !root.currentLayoutKey) return
    if (root.activeLayoutKey !== root.currentLayoutKey) {
      if (root.outgoingLayoutSnapshot === null) root.outgoingLayoutSnapshot = Profiles.snapshot(root.config)
      root.layoutStatus = "Switching display layout…"
    } else {
      root.outgoingLayoutSnapshot = null
      root.widgetConfigRefresh()
      root.layoutStatus = "Layout ready for " + root.selectedDisplay + "."
    }
    monitorSwitchTimer.restart()
  }
  onCurrentLayoutKeyChanged: root.beginMonitorSwitch()
  onConfigLoadedChanged: if (configLoaded) root.beginMonitorSwitch()
  Timer {
    id: monitorSwitchTimer
    interval: 600
    onTriggered: {
      if (!root.configLoaded || !root.currentLayoutKey) return
      if (root.activeLayoutKey === root.currentLayoutKey) {
        root.outgoingLayoutSnapshot = null
        root.widgetConfigRefresh()
        relayoutTimer.restart()
        return
      }
      if (root.dragInProgress || root.pendingConfig || root.inFlightText || root.persistenceBlocked || root.externalConflict) {
        restart(); return
      }
      var oldKey = root.activeLayoutKey || root.config.activeMonitorLayout || ""
      var base = root.outgoingLayoutSnapshot !== null
        ? Profiles.apply(root.config, root.outgoingLayoutSnapshot) : root.config
      var next = Profiles.switchProfile(base, oldKey, root.currentLayoutKey)
      root.activeLayoutKey = root.currentLayoutKey
      root.outgoingLayoutSnapshot = null
      root.fitMonitorLayoutPending = true
      next.activeMonitorLayout = root.activeLayoutKey
      root.config = next
      root.undoStack = []
      root.lastHistoryGroup = ""
      root.layoutStatus = "Layout saved for " + root.selectedDisplay + " in this monitor setup."
      root.updateLayoutIds()
      root.widgetConfigRefresh()
      root.saveConfig()
      relayoutTimer.restart()
    }
  }

  function selectDisplay(name) {
    if (!root.displayInventory.some(function(s) { return s.name === name })) return
    var next = root.shallowClone(root.config)
    next.monitorDisplays = root.shallowClone(next.monitorDisplays || {})
    next.monitorDisplays[root.setupKey] = name
    root.config = next
    root.saveConfig()
  }
  function recordLayoutChange(group) {
    var now = Date.now()
    if (group && root.lastHistoryGroup === group && now - root.lastHistoryAt < 500) {
      root.lastHistoryAt = now; return
    }
    var stack = root.undoStack.slice(-19)
    var snap = Profiles.snapshot(root.config)
    if (!stack.length || JSON.stringify(stack[stack.length - 1]) !== JSON.stringify(snap)) stack.push(snap)
    root.undoStack = stack
    root.lastHistoryGroup = group || ""
    root.lastHistoryAt = now
  }
  function undoLayout() {
    if (!root.undoStack.length || root.dragInProgress || root.layoutSwitchPending) return
    var stack = root.undoStack.slice(), saved = stack.pop()
    root.undoStack = stack
    root.lastHistoryGroup = ""
    root.config = Profiles.apply(root.config, saved)
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
    relayoutTimer.restart()
    root.layoutStatus = "Layout change undone."
  }
  function namedLayout(name, action) {
    if (root.layoutSwitchPending) return
    var clean = Profiles.safeName(name)
    if (!clean || ["__proto__", "constructor", "prototype"].indexOf(clean) !== -1
        || ["save", "load", "delete"].indexOf(action) === -1) return
    if (action === "load") root.recordLayoutChange("")
    root.config = Profiles.named(root.config, clean, action)
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
    relayoutTimer.restart()
    root.layoutStatus = (action === "load" ? "Loaded " : action === "delete" ? "Deleted " : "Saved ") + clean + "."
  }
  function updateEditor(key, value) {
    if (["snapToGrid", "snapToCards", "gridSize"].indexOf(key) === -1) return
    var next = root.shallowClone(root.config)
    next.editor = root.shallowClone(next.editor || {})
    next.editor[key] = key === "gridSize" ? Math.max(4, Math.min(64, Number(value) || 8)) : !!value
    root.config = next
    root.saveConfig()
  }

  // Active workspace of this overlay's monitor. A card whose rule excludes it
  // fades out and stops sampling; see `cardShownOnWorkspace`.
  property var workspaceOverride: null
  WorkspaceTracker {
    id: workspaceTracker
    screen: root.screen
    override: root.workspaceOverride
  }
  readonly property int activeWorkspace: workspaceTracker.activeId

  function cardShownOnWorkspace(widgetId) {
    return Workspaces.visibleOn(Config.widgetWorkspaces(root.config, widgetId), workspaceTracker.activeId)
  }
  readonly property bool anyCardShown: {
    var ids = root.allEnabledIds
    for (var i = 0; i < ids.length; i++) if (root.cardShownOnWorkspace(ids[i])) return true
    return false
  }

  SamplingPolicy {
    id: samplingPolicy
    objectName: "samplingPolicy"
    screenName: root.selectedDisplay
    enabled: root.visible && root.allEnabledIds.length > 0
    monitoringEnabled: root.visible && root.anyCardShown
  }

  GpuMonitor {
    id: gpuMonitor
    config: root.config
    systemShown: root.cardShownOnWorkspace("systemMonitor")
    temperatureShown: root.cardShownOnWorkspace("temperature")
    samplingEnabled: samplingPolicy.samplingEnabled
    samplingMultiplier: samplingPolicy.samplingMultiplier
  }

  // Emitted whenever config changes in-place. Widgets connect to this
  // to re-read their specific config values — avoids the expensive
  // Qt.binding cascade where ALL widgets re-evaluate on ANY change.
  // Named widgetConfigRefresh to avoid clashing with the built-in
  // configChanged signal generated by the `config` property.
  signal widgetConfigRefresh()

  property string configPath: Config.CONFIG_PATH

  // Suppress file watcher during saves to prevent the feedback loop:
  // save → file changes → reload → parse → set config → triggers bindings
  property bool suppressFileWatch: false

  // Context menu state
  property string contextMenuWidgetId: ""
  property real contextMenuX: 0
  property real contextMenuY: 0
  property bool contextMenuVisible: false

  // Settings panel state
  property bool settingsVisible: false
  readonly property bool opened: root.settingsVisible
  property var settingsPanel: null
  property var settingsExpandedWidgets: ({})
  property string pendingSettingsWidgetId: ""
  onSettingsVisibleChanged: root.syncSettingsPanel()

  function open(payloadJson) {
    var payload = {}
    if (payloadJson) {
      try {
        var parsed = JSON.parse(String(payloadJson))
        if (parsed && typeof parsed === "object") payload = parsed
      } catch (_) {}
    }
    if (payload.action === "toggleEdit") {
      root.toggleEditMode()
      return
    }
    if (payload.widgetId) {
      root.pendingSettingsWidgetId = String(payload.widgetId)
      root.settingsVisible = true
      root.syncSettingsPanel()
      return
    }
    root.showSettings()
  }

  function close() {
    root.hideSettings()
  }

  // Edit mode: when true, cards show a highlight border.
  // Dragging works regardless of edit mode.
  property bool editMode: false

  // True while any card is being dragged. Suppresses relayout so
  // other auto-positioned cards don't jitter during drag.
  property bool dragInProgress: false

  // Counter that increments every time a card loads/unloads. The mask
  // binding reads this so it re-evaluates and picks up the loaded card
  // items. Without this, cardItemFor() returns null at startup (before
  // Repeaters have loaded anything) and the mask stays empty forever.
  property int cardLoadCounter: 0

  readonly property real barOffset: Style.bar.sizeHorizontal + Style.gapsOut
  readonly property real edgeMargin: 24
  // Reserve space at the bottom for the dock (autohide dock still needs margin)
  readonly property real dockOffset: 60
  readonly property real cardSpacing: {
    var v = root.config && root.config.global ? Number(root.config.global.cardSpacing) : NaN
    return isFinite(v) ? Math.max(0, v) : 12
  }
  readonly property real cardWidth: 300

  function cardItemFor(widgetId) {
    for (var i = 0; i < autoRepeater.count; i++) {
      var l = autoRepeater.itemAt(i)
      if (l && l.item && l.item.widgetId === widgetId) return l.item
    }
    for (var j = 0; j < manualRepeater.count; j++) {
      var ml = manualRepeater.itemAt(j)
      if (ml && ml.item && ml.item.widgetId === widgetId) return ml.item
    }
    return null
  }

  function interactiveCardItemFor(widgetId) {
    var card = root.cardItemFor(widgetId)
    if (!card || !card.workspaceShown || (!root.editMode && Config.widgetClickThrough(root.config, widgetId))) return null
    return card
  }

  function widgetSourceUrl(widgetId) {
    var map = {
      systemMonitor: "widgets/SystemMonitor.qml",
      battery: "widgets/BatteryWidget.qml",
      media: "widgets/MediaWidget.qml",
      topProcesses: "widgets/TopProcesses.qml",
      networkSpeed: "widgets/NetworkSpeed.qml",
      diskUsage: "widgets/DiskUsage.qml",
      temperature: "widgets/Temperature.qml"
    }
    return map[widgetId] || ""
  }

  // All enabled widgets — re-evaluates when config changes.
  readonly property var allEnabledIds: root.config ? Config.enabledWidgetIds(root.config) : []

  // Split into auto-positioned (no saved x/y) and manually positioned.
  // These are cached and only updated when the actual widget IDs change,
  // NOT on every config change. This prevents the Repeaters from
  // destroying and recreating all cards when an unrelated setting changes.
  property var cachedAutoIds: []
  property var cachedManualIds: []

  function autoIds() {
    var out = []
    var ids = root.allEnabledIds
    for (var i = 0; i < ids.length; i++) {
      var x = Config.widgetX(root.config, ids[i])
      var y = Config.widgetY(root.config, ids[i])
      if (x < 0 || y < 0) out.push(ids[i])
    }
    return out
  }

  function manualIds() {
    var out = []
    var ids = root.allEnabledIds
    for (var i = 0; i < ids.length; i++) {
      var x = Config.widgetX(root.config, ids[i])
      var y = Config.widgetY(root.config, ids[i])
      if (x >= 0 && y >= 0) out.push(ids[i])
    }
    return out
  }

  function arraysEqual(a, b) {
    if (a.length !== b.length) return false
    for (var i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) return false
    }
    return true
  }

  // Update cached layout IDs only if they actually changed.
  // Returns true if the IDs changed (and Repeaters will update).
  function updateLayoutIds() {
    var newAuto = root.config ? autoIds() : []
    var newManual = root.config ? manualIds() : []
    var changed = false
    if (!arraysEqual(newAuto, root.cachedAutoIds)) {
      root.cachedAutoIds = newAuto
      changed = true
    }
    if (!arraysEqual(newManual, root.cachedManualIds)) {
      root.cachedManualIds = newManual
      changed = true
    }
    return changed
  }

  readonly property var autoLayoutIds: root.cachedAutoIds
  readonly property var manualLayoutIds: root.cachedManualIds

  readonly property color resolvedAccent: Theme.resolveAccent(root.config)
  readonly property color resolvedText: Theme.resolveTextColor(root.config)
  readonly property color resolvedCardBg: Theme.resolveCardColor(root.config)
  readonly property color resolvedBorder: Theme.resolveBorderColor(root.config)

  // Omarchy theme swaps mutate Commons.Color.foreground/background/accent. The
  // resolved* bindings above re-evaluate automatically, but the per-card
  // color props are pushed imperatively through applyWidgetProps(), which
  // only runs on widgetConfigRefresh. Re-emit that signal whenever the
  // foundational palette changes so cards recolor live without needing an
  // edit-mode toggle.
  Connections {
    target: Commons.Color
    function onForegroundChanged() { root.widgetConfigRefresh() }
    function onBackgroundChanged() { root.widgetConfigRefresh() }
    function onAccentChanged() { root.widgetConfigRefresh() }
    function onUrgentChanged() { root.widgetConfigRefresh() }
    function onMutedChanged() { root.widgetConfigRefresh() }
    function onShellValuesChanged() { root.widgetConfigRefresh() }
  }
  readonly property real cardRadius: {
    var v = root.config && root.config.global ? Number(root.config.global.cardRadius) : NaN
    return isFinite(v) ? v : 18
  }
  readonly property real gaugeDiameter: {
    var v = root.config && root.config.global ? Number(root.config.global.gaugeDiameter) : NaN
    return isFinite(v) && v > 0 ? v : 110
  }

  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "io.github.tammyx44.omaglimpse"
  WlrLayershell.layer: WlrLayer.Bottom
  // Clicked list and media controls may take keyboard focus, without grabbing
  // it exclusively. Empty areas and click-through cards retain their input mask.
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

  anchors { top: true; bottom: true; left: true; right: true }

  Rectangle {
    x: root.guideX; y: root.barOffset
    width: 1; height: Math.max(0, root.height - root.barOffset - root.dockOffset)
    color: root.resolvedAccent; z: 101
    visible: root.editMode && root.dragInProgress && root.guideX >= 0
  }
  Rectangle {
    x: 0; y: root.guideY; width: root.width; height: 1
    color: root.resolvedAccent; z: 101
    visible: root.editMode && root.dragInProgress && root.guideY >= 0
  }
  // Outline the card whose size a resize has snapped to.
  Repeater {
    model: root.resizeMatches
    Rectangle {
      required property var modelData
      x: modelData.x - 3; y: modelData.y - 3
      width: modelData.width + 6; height: modelData.height + 6
      radius: root.cardRadius + 3
      color: "transparent"
      border.width: 2
      border.color: root.resolvedAccent
      opacity: 0.55
      z: 101
    }
  }

  // Input mask: union of Regions, one per possible widget card.
  // Each Region uses `item:` to read a card's geometry directly.
  // Empty desktop areas are click-through. During drag, the dragged
  // card's Region follows it automatically because `item:` is live.
  // The cardLoadCounter dependency forces re-evaluation after cards load.
  // Context menu and settings panel are separate PanelWindow surfaces
  // on the Overlay layer — they handle their own input, not in this mask.
  mask: Region {
    Region { item: root.cardLoadCounter >= 0 ? root.interactiveCardItemFor("systemMonitor") : null }
    Region { item: root.cardLoadCounter >= 0 ? root.interactiveCardItemFor("battery") : null }
    Region { item: root.cardLoadCounter >= 0 ? root.interactiveCardItemFor("media") : null }
    Region { item: root.cardLoadCounter >= 0 ? root.interactiveCardItemFor("topProcesses") : null }
    Region { item: root.cardLoadCounter >= 0 ? root.interactiveCardItemFor("networkSpeed") : null }
    Region { item: root.cardLoadCounter >= 0 ? root.interactiveCardItemFor("diskUsage") : null }
    Region { item: root.cardLoadCounter >= 0 ? root.interactiveCardItemFor("temperature") : null }
  }

  // Frosted/liquid cards ask the compositor to blur only their own rounded
  // rectangles, never the whole fullscreen layer. Region does not inspect
  // child Items, so these are nested Region objects rather than Rectangles in
  // a container. `item:` is live: moving, resizing, scaling and removing a
  // card updates or removes its region. Hidden workspace cards contribute no
  // region; click-through but visible cards still do.
  readonly property string cardStyle: Glass.normalizeStyle(root.config && root.config.global
    ? root.config.global.cardStyle : Glass.DEFAULT_STYLE)
  readonly property real materialStrength: Glass.normalizeStrength(root.config && root.config.global
    ? root.config.global.materialStrength : Glass.DEFAULT_STRENGTH)
  readonly property bool glassEnabled: root.cardStyle !== Glass.STYLE_FLAT

  // Christmas decorations. Auto follows the calendar, checked once an hour.
  property date today: new Date()
  readonly property string christmasMode: Christmas.normalizeMode(root.config && root.config.global
    ? root.config.global.christmas : Christmas.DEFAULT_MODE)
  readonly property bool christmasActive: Christmas.isActive(root.christmasMode, root.today)
  Timer {
    interval: 3600000
    repeat: true
    running: root.christmasMode === "auto"
    triggeredOnStart: true
    onTriggered: root.today = new Date()
  }

  // One wallpaper texture for every liquid card. Flat and frosted never load it.
  Loader {
    id: wallpaperLoader
    anchors.fill: parent
    active: root.cardStyle === Glass.STYLE_LIQUID
    z: -5
    sourceComponent: wallpaperPlateComponent
  }
  Component {
    id: wallpaperPlateComponent
    WallpaperPlate { anchors.fill: parent }
  }

  function blurCardItemFor(widgetId) {
    var card = root.cardItemFor(widgetId)
    if (!card || !root.glassEnabled || !card.visible || !card.workspaceShown) return null
    return card
  }

  BackgroundEffect.blurRegion: Region {
    Region { item: root.cardLoadCounter >= 0 ? root.blurCardItemFor("systemMonitor") : null; radius: root.cardRadius }
    Region { item: root.cardLoadCounter >= 0 ? root.blurCardItemFor("battery") : null; radius: root.cardRadius }
    Region { item: root.cardLoadCounter >= 0 ? root.blurCardItemFor("media") : null; radius: root.cardRadius }
    Region { item: root.cardLoadCounter >= 0 ? root.blurCardItemFor("topProcesses") : null; radius: root.cardRadius }
    Region { item: root.cardLoadCounter >= 0 ? root.blurCardItemFor("networkSpeed") : null; radius: root.cardRadius }
    Region { item: root.cardLoadCounter >= 0 ? root.blurCardItemFor("diskUsage") : null; radius: root.cardRadius }
    Region { item: root.cardLoadCounter >= 0 ? root.blurCardItemFor("temperature") : null; radius: root.cardRadius }
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    atomicWrites: true
    // Normal saves remain asynchronous; only teardown waits for durability.
    blockWrites: root.finalizing
    onLoaded: root.loadConfig(text())
    onFileChanged: reload()
    onLoadFailed: function(error) {
      if (error === FileViewError.FileNotFound && !root.configLoaded) root.loadConfig("")
      else {
        root.configError = "Could not read widget settings. Reload or explicitly reset to defaults."
        root.persistenceBlocked = true
      }
    }
    onSaved: {
      root.lastSavedText = root.inFlightText
      root.inFlightText = ""
      root.suppressFileWatch = false
      if (!root.persistenceBlocked && !root.externalConflict) root.configError = ""
      root.saveStatus = "Saved"
      if (root.pendingConfig) saveDebounceTimer.restart()
      saveWatchTimer.restart()
    }
    onSaveFailed: {
      root.inFlightText = ""
      root.suppressFileWatch = false
      root.pendingConfig = root.config
      root.configError = "Could not save settings. Your changes are still in memory."
      root.saveStatus = "Not saved"
    }
  }

  property bool configLoaded: false
  property bool persistenceBlocked: false
  property bool externalConflict: false
  property string configError: ""
  property string saveStatus: ""
  property string lastSavedText: ""
  property string inFlightText: ""
  property string externalText: ""

  function loadConfig(raw) {
    var text = String(raw || "")
    if (root.configLoaded && (text === root.lastSavedText || (root.inFlightText && text === root.inFlightText))) return
    if (root.configLoaded && (root.pendingConfig || root.inFlightText)) {
      root.externalText = text
      root.externalConflict = true
      root.configError = "Settings changed on disk. Reload them or keep your local changes."
      return
    }
    var parsed = Config.parseConfigResult(text)
    if (!parsed.ok) {
      root.configError = parsed.error
      root.persistenceBlocked = true
      return
    }
    root.undoStack = []
    root.lastHistoryGroup = ""
    root.lastHistoryAt = 0
    root.outgoingLayoutSnapshot = null
    root.activeLayoutKey = ""
    root.config = parsed.config
    root.configLoaded = true
    root.lastSavedText = text
    root.persistenceBlocked = false
    root.configError = ""
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.beginMonitorSwitch()
  }

  function resolveConfigConflict(keepLocal) {
    var incoming = root.externalText
    root.externalConflict = false
    root.externalText = ""
    if (keepLocal) {
      root.persistenceBlocked = false
      root.saveConfig()
    } else {
      saveDebounceTimer.stop()
      root.pendingConfig = null
      root.lastSavedText = ""
      root.loadConfig(incoming)
    }
  }

  function retryConfigSave() {
    if (root.persistenceBlocked) configFile.reload()
    else root.saveConfig()
  }

  // Debounced save: updates the in-memory pending config immediately,
  // but only writes to disk after 500ms of no changes. This prevents
  // excessive disk I/O when dragging sliders in the settings panel.
  property var pendingConfig: null
  property bool finalizing: false
  function saveConfig() {
    if (root.activeLayoutKey && root.currentLayoutKey === root.activeLayoutKey) {
      root.config = Profiles.remember(root.config, root.activeLayoutKey)
      root.config.activeMonitorLayout = root.activeLayoutKey
    }
    root.pendingConfig = root.config
    if (root.persistenceBlocked || root.externalConflict) return
    root.saveStatus = "Saving…"
    saveDebounceTimer.restart()
  }

  Timer {
    id: saveDebounceTimer
    interval: 500
    repeat: false
    onTriggered: root.flushConfig()
  }

  function flushConfig() {
    if (!root.configLoaded || root.persistenceBlocked || root.externalConflict || root.inFlightText
        || !root.pendingConfig) return
    var encoded = JSON.stringify(root.pendingConfig, null, 2) + "\n"
    root.pendingConfig = null
    // FileView skips identical content without emitting saved(). Never mark
    // that no-op in flight: otherwise every subsequent edit stays in memory.
    if (encoded === root.lastSavedText) {
      root.suppressFileWatch = false
      root.saveStatus = "Saved"
      return
    }
    root.inFlightText = encoded
    root.suppressFileWatch = true
    configFile.setText(encoded)
    saveWatchTimer.restart()
  }

  function finishPendingSave() {
    root.finalizing = true
    saveDebounceTimer.stop()
    // Finish an older asynchronous write before writing the newest snapshot.
    if (root.inFlightText) configFile.waitForJob()
    root.flushConfig()
    if (root.inFlightText) configFile.waitForJob()
  }

  Timer {
    id: saveWatchTimer
    interval: 150
    repeat: false
    onTriggered: if (!root.inFlightText) configFile.reload()
  }

  // --- Config mutation functions ---
  // Each creates a new object reference (shallow clone) so QML's
  // property var change signal fires and bindings re-evaluate.
  // Shallow clone is O(n) for one level — much faster than JSON deep-clone.
  function shallowClone(obj) {
    if (!obj || typeof obj !== "object") return obj
    var c = {}
    for (var k in obj) c[k] = obj[k]
    return c
  }

  function updateWidgetConfig(widgetId, key, value) {
    if (!root.config.widgets || !root.config.widgets[widgetId]) return
    if (root.layoutSwitchPending && ["enabled", "x", "y", "cardWidth", "cardHeight", "gaugeDiameter"].indexOf(key) !== -1) return
    if (["enabled", "x", "y", "cardWidth", "cardHeight", "gaugeDiameter"].indexOf(key) !== -1
        && root.config.widgets[widgetId][key] !== value) root.recordLayoutChange(widgetId + ":" + (key === "x" || key === "y" ? "position" : key))
    var c = shallowClone(root.config)
    c.widgets = shallowClone(c.widgets)
    c.widgets[widgetId] = shallowClone(c.widgets[widgetId])
    c.widgets[widgetId][key] = value
    root.config = c
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
  }

  // Private config for the card being resized: the real config with only the
  // dragged axes replaced. Widgets read their size from it as they would from
  // the saved config, so cards reflow live without touching disk.
  function resizePreviewFor(widgetId, width, height) {
    var entry = root.config.widgets && root.config.widgets[widgetId]
    if (!entry) return root.config
    var c = shallowClone(root.config)
    c.widgets = shallowClone(c.widgets)
    c.widgets[widgetId] = shallowClone(entry)
    if (width !== undefined) c.widgets[widgetId].cardWidth = width
    if (height !== undefined) c.widgets[widgetId].cardHeight = height
    root.resizePreviewConfig = c
    return c
  }

  // Commit a whole resize (position and sizes) as one undo step and one save.
  function commitCardGeometry(widgetId, values) {
    var entry = root.config.widgets && root.config.widgets[widgetId]
    var changed = entry && !root.layoutSwitchPending ? Object.keys(values).filter(function(key) {
      return entry[key] !== values[key] }) : []
    if (!changed.length) { root.widgetConfigRefresh(); return }
    root.recordLayoutChange("")
    var c = shallowClone(root.config)
    c.widgets = shallowClone(c.widgets)
    c.widgets[widgetId] = shallowClone(entry)
    changed.forEach(function(key) { c.widgets[widgetId][key] = values[key] })
    root.config = c
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
  }

  function updateWidgetPosition(widgetId, x, y) {
    if (root.layoutSwitchPending) return
    if (!root.config.widgets || !root.config.widgets[widgetId]) return
    root.recordLayoutChange("")
    var c = shallowClone(root.config)
    c.widgets = shallowClone(c.widgets)
    c.widgets[widgetId] = shallowClone(c.widgets[widgetId])
    c.widgets[widgetId].x = Math.round(x)
    c.widgets[widgetId].y = Math.round(y)
    root.config = c
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
  }

  // Handles flat global keys (cardRadius, gaugeDiameter, cardSpacing,
  // cardStyle, materialStrength) by writing into config.global, and
  // top-level keys (layout, themeMode) by writing directly on config.
  function updateGlobalConfig(key, value) {
    if (root.layoutSwitchPending && key === "cardSpacing") return
    if (key === "cardSpacing") root.recordLayoutChange("cardSpacing")
    var c = shallowClone(root.config)
    if (key === "cardRadius" || key === "gaugeDiameter" || key === "cardSpacing"
        || key === "cardStyle" || key === "materialStrength"
        || key === "gaugeColorMode" || key === "readingAlerts" || key === "christmas") {
      c.global = shallowClone(c.global || {})
      c.global[key] = value
    } else if (key === "global" && typeof value === "object") {
      c.global = shallowClone(value)
    } else {
      c[key] = value
    }
    root.config = c
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
  }

  function updateColorConfig(key, value) {
    var c = shallowClone(root.config)
    c.colors = shallowClone(c.colors || {})
    c.colors[key] = value
    root.config = c
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
  }

  function resetConfig() {
    root.persistenceBlocked = false
    root.externalConflict = false
    root.configError = ""
    root.undoStack = []
    root.lastHistoryGroup = ""
    root.activeLayoutKey = ""
    root.outgoingLayoutSnapshot = null
    root.config = Config.defaultConfig()
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
    root.beginMonitorSwitch()
  }

  function showContextMenu(widgetId, x, y) {
    root.contextMenuWidgetId = widgetId
    var safeX = Number(x)
    var safeY = Number(y)
    root.contextMenuX = isFinite(safeX) ? safeX : root.width / 2
    root.contextMenuY = isFinite(safeY) ? safeY : root.height / 2
    root.contextMenuVisible = true
  }

  function hideContextMenu() {
    root.contextMenuVisible = false
  }

  function showSettings() {
    root.settingsVisible = true
  }

  function syncSettingsPanel() {
    if (root.settingsVisible) {
      if (!root.settingsPanel) {
        root.settingsPanel = settingsPanelComponent.createObject(root,
          {expandedWidgets: root.shallowClone(root.settingsExpandedWidgets)})
      }
      if (!root.settingsPanel) {
        root.settingsVisible = false
        console.error("Could not create widget settings panel")
        return
      }
      if (root.pendingSettingsWidgetId) {
        root.settingsPanel.showWidgetSettings(root.pendingSettingsWidgetId)
        root.pendingSettingsWidgetId = ""
      }
    } else if (root.settingsPanel) {
      var panel = root.settingsPanel
      root.settingsExpandedWidgets = root.shallowClone(panel.expandedWidgets)
      root.settingsPanel = null
      panel.visible = false
      panel.destroy()
    }
  }

  function hideSettings() {
    root.settingsVisible = false
  }

  function toggleEditMode() {
    root.editMode = !root.editMode
    root.widgetConfigRefresh()
  }

  function resetAllPositions() {
    if (root.layoutSwitchPending) return
    if (!root.config.widgets) return
    root.recordLayoutChange("")
    var c = shallowClone(root.config)
    c.widgets = shallowClone(c.widgets)
    var ids = Config.allWidgetIds()
    for (var i = 0; i < ids.length; i++) {
      if (c.widgets[ids[i]]) {
        c.widgets[ids[i]] = shallowClone(c.widgets[ids[i]])
        c.widgets[ids[i]].x = -1
        c.widgets[ids[i]].y = -1
      }
    }
    root.config = c
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
  }

  // Get the actual height of a loaded card by widget ID.
  // Searches both the auto and manual repeaters.
  function cardHeightFor(widgetId) {
    // Search auto repeater
    var autoIds = root.autoLayoutIds
    for (var i = 0; i < autoIds.length; i++) {
      if (autoIds[i] === widgetId) {
        var loader = autoRepeater.itemAt(i)
        if (loader && loader.item && loader.item.height > 0)
          return loader.item.height
      }
    }
    // Search manual repeater
    var manualIds = root.manualLayoutIds
    for (var j = 0; j < manualIds.length; j++) {
      if (manualIds[j] === widgetId) {
        var mloader = manualRepeater.itemAt(j)
        if (mloader && mloader.item && mloader.item.height > 0)
          return mloader.item.height
      }
    }
    return cachedCardHeight(widgetId) // fallback to cached size
  }

  // Get the actual width of a loaded card by widget ID.
  function cardWidthFor(widgetId) {
    var autoIds = root.autoLayoutIds
    for (var i = 0; i < autoIds.length; i++) {
      if (autoIds[i] === widgetId) {
        var loader = autoRepeater.itemAt(i)
        if (loader && loader.item && loader.item.width > 0)
          return loader.item.width
      }
    }
    var manualIds = root.manualLayoutIds
    for (var j = 0; j < manualIds.length; j++) {
      if (manualIds[j] === widgetId) {
        var mloader = manualRepeater.itemAt(j)
        if (mloader && mloader.item && mloader.item.width > 0)
          return mloader.item.width
      }
    }
    return cachedCardWidth(widgetId) // fallback to cached size
  }

  // Collect all card rectangles (x, y, width, height) except the one being dragged.
  // Searches both auto and manual repeaters.
  // Rects of the other cards. `shownOnly` leaves out cards hidden by their
  // workspace rule: dragging and resizing must not bump into or snap to a
  // card the user cannot see. Layout checks still count every card, since a
  // hidden card keeps its place for the workspaces it shows on.
  function getAllCardRects(excludeWidgetId, shownOnly) {
    var rects = []
    var autoIds = root.autoLayoutIds
    for (var i = 0; i < autoIds.length; i++) {
      if (autoIds[i] === excludeWidgetId) continue
      var loader = autoRepeater.itemAt(i)
      if (loader && loader.item && !(shownOnly && !loader.item.workspaceShown)) {
        rects.push({
          widgetId: autoIds[i],
          x: loader.item.x, y: loader.item.y,
          width: loader.item.width, height: loader.item.height
        })
      }
    }
    var manualIds = root.manualLayoutIds
    for (var j = 0; j < manualIds.length; j++) {
      if (manualIds[j] === excludeWidgetId) continue
      var mloader = manualRepeater.itemAt(j)
      if (mloader && mloader.item && !(shownOnly && !mloader.item.workspaceShown)) {
        rects.push({
          widgetId: manualIds[j],
          x: mloader.item.x, y: mloader.item.y,
          width: mloader.item.width, height: mloader.item.height
        })
      }
    }
    return rects
  }

  // Check if two rectangles overlap (with a small padding gap).
  // Returns true if they overlap.
  function rectsOverlap(r1, r2, padding) {
    var p = padding || 0
    return !(r1.x + r1.width + p <= r2.x ||
             r2.x + r2.width + p <= r1.x ||
             r1.y + r1.height + p <= r2.y ||
             r2.y + r2.height + p <= r1.y)
  }

  // Given a desired position for the dragged card, resolve collisions
  // by pushing the card to the nearest non-overlapping position.
  // Tries: original position, then shifted in each direction, then clamped.
  // Optimized to avoid creating temporary objects in the inner loop.
  function resolveDragCollision(widgetId, desiredX, desiredY, cardW, cardH) {
    var others = getAllCardRects(widgetId, true)
    if (others.length === 0) return { x: desiredX, y: desiredY }

    var gap = root.cardSpacing

    // Check if the desired position is already collision-free
    // (inline rectsOverlap to avoid function call overhead)
    var collision = false
    for (var i = 0; i < others.length; i++) {
      var o = others[i]
      if (!(desiredX + cardW + gap <= o.x ||
            o.x + o.width + gap <= desiredX ||
            desiredY + cardH + gap <= o.y ||
            o.y + o.height + gap <= desiredY)) {
        collision = true
        break
      }
    }
    if (!collision) return { x: desiredX, y: desiredY }

    // Try shifting in 4 directions to find the nearest non-overlapping spot
    var bestX = desiredX
    var bestY = desiredY
    var bestDist = Infinity
    var step = 8
    var maxSteps = 80 // search up to 640px away
    var maxW = Math.max(0, root.width - cardW)
    var maxH = Math.max(root.barOffset, root.height - root.dockOffset - cardH)

    for (var dir = 0; dir < 4; dir++) {
      for (var s = 1; s <= maxSteps; s++) {
        var testX = desiredX
        var testY = desiredY
        if (dir === 0) testY = desiredY - s * step // up
        else if (dir === 1) testY = desiredY + s * step // down
        else if (dir === 2) testX = desiredX - s * step // left
        else testX = desiredX + s * step // right

        // Clamp to screen
        if (testX < 0) testX = 0
        else if (testX > maxW) testX = maxW
        if (testY < root.barOffset) testY = root.barOffset
        else if (testY > maxH) testY = maxH

        // Inline overlap check — no temp object allocation
        var hasCollision = false
        for (var j = 0; j < others.length; j++) {
          var o2 = others[j]
          if (!(testX + cardW + gap <= o2.x ||
                o2.x + o2.width + gap <= testX ||
                testY + cardH + gap <= o2.y ||
                o2.y + o2.height + gap <= testY)) {
            hasCollision = true
            break
          }
        }
        if (!hasCollision) {
          var dist = Math.abs(testX - desiredX) + Math.abs(testY - desiredY)
          if (dist < bestDist) {
            bestDist = dist
            bestX = testX
            bestY = testY
          }
          break // found nearest in this direction
        }
      }
    }

    return { x: bestX, y: bestY }
  }

  // Apply a position preset to all enabled widgets.
  // Uses actual card heights for accurate stacking.
  function applyPreset(preset) {
    if (["spread", "left", "right", "top", "bottom", "center"].indexOf(preset) === -1) return
    if (root.layoutSwitchPending) return
    if (!root.config.widgets) return
    var ids = root.allEnabledIds
    if (ids.length === 0) return
    root.recordLayoutChange("")
    var c = shallowClone(root.config)
    c.widgets = shallowClone(c.widgets)

    var screenW = root.width
    var screenH = root.height
    var bar = root.barOffset + root.edgeMargin
    var margin = root.edgeMargin
    var gap = root.cardSpacing
    var bottomLimit = screenH - root.dockOffset - margin
    var usableW = screenW - 2 * margin

    // For Top/Bottom presets, use a tighter gap to fit more cards per row
    if (preset === "top" || preset === "bottom") {
      gap = Math.min(gap, 8)
      margin = Math.min(margin, 16)
      usableW = screenW - 2 * margin
    }

    // Helper: set widget position in config
    function setPos(wid, x, y) {
      if (!c.widgets[wid]) return
      c.widgets[wid] = shallowClone(c.widgets[wid])
      c.widgets[wid].x = Math.round(x)
      c.widgets[wid].y = Math.round(y)
    }

    if (preset === "spread") {
      // Spread = auto layout (reset to -1, -1)
      for (var i = 0; i < ids.length; i++) {
        setPos(ids[i], -1, -1)
      }
    } else if (preset === "left") {
      // 2-column stack on the left edge. Balance cards by height into 2 columns.
      // Col 1 starts at margin, Col 2 starts at margin + col1Width + gap.
      var lNumCols = ids.length > 3 ? 2 : 1
      // Greedy bin-packing: assign each card to the shorter column
      var lCols = [[], []]
      var lColH = [0, 0]
      var lColW = [0, 0]
      for (var li = 0; li < ids.length; li++) {
        var lh = cardHeightFor(ids[li])
        var lw = cardWidthFor(ids[li])
        // Pick the shorter column
        var target = lNumCols === 1 || lColH[0] <= lColH[1] ? 0 : 1
        lCols[target].push(ids[li])
        lColH[target] += lh + gap
        lColW[target] = Math.max(lColW[target], lw)
      }
      // Place columns
      var lX = margin
      for (var lc = 0; lc < lNumCols; lc++) {
        if (lCols[lc].length === 0) continue
        var lY = bar
        for (var li2 = 0; li2 < lCols[lc].length; li2++) {
          var lh2 = cardHeightFor(lCols[lc][li2])
          setPos(lCols[lc][li2], lX, lY)
          lY += lh2 + gap
        }
        lX += lColW[lc] + gap
      }
    } else if (preset === "right") {
      // 2-column stack on the right edge. Balance cards by height into 2 columns.
      // Columns are right-aligned to the screen edge.
      var rNumCols = ids.length > 3 ? 2 : 1
      var rCols = [[], []]
      var rColH = [0, 0]
      var rColW = [0, 0]
      for (var ri = 0; ri < ids.length; ri++) {
        var rh = cardHeightFor(ids[ri])
        var rw = cardWidthFor(ids[ri])
        var target = rNumCols === 1 || rColH[0] <= rColH[1] ? 0 : 1
        rCols[target].push(ids[ri])
        rColH[target] += rh + gap
        rColW[target] = Math.max(rColW[target], rw)
      }
      // Place columns from right to left
      var rX = screenW - margin
      for (var rc = rNumCols - 1; rc >= 0; rc--) {
        if (rCols[rc].length === 0) continue
        var rY = bar
        // Right-align this column to rX
        var colLeftEdge = rX - rColW[rc]
        for (var ri2 = 0; ri2 < rCols[rc].length; ri2++) {
          var rh2 = cardHeightFor(rCols[rc][ri2])
          var rw2 = cardWidthFor(rCols[rc][ri2])
          // Right-align card within column
          setPos(rCols[rc][ri2], rX - rw2, rY)
          rY += rh2 + gap
        }
        rX -= rColW[rc] + gap
      }
    } else if (preset === "top") {
      // Arrange cards in rows starting from the top, wrapping when too wide.
      // Each row: cards share top Y, row advances by max card height.
      var tx = margin
      var ty = bar
      var tRowMaxH = 0
      for (var ti = 0; ti < ids.length; ti++) {
        var tw = cardWidthFor(ids[ti])
        var th = cardHeightFor(ids[ti])
        if (tx + tw > screenW - margin && tx > margin) {
          tx = margin
          ty += tRowMaxH + gap
          tRowMaxH = 0
        }
        setPos(ids[ti], tx, ty)
        tx += tw + gap
        tRowMaxH = Math.max(tRowMaxH, th)
      }
    } else if (preset === "bottom") {
      // Arrange cards in rows anchored to the bottom edge (above dock).
      // Build rows forward, then place from bottom up.
      var bRows = []
      var bRow = []
      var bRowW = 0
      for (var bi = 0; bi < ids.length; bi++) {
        var bw = cardWidthFor(ids[bi])
        if (bRowW + bw > usableW && bRow.length > 0) {
          bRows.push(bRow)
          bRow = []
          bRowW = 0
        }
        bRow.push(ids[bi])
        bRowW += bw + gap
      }
      if (bRow.length > 0) bRows.push(bRow)

      // Calculate each row's max height first
      var bRowMaxHeights = []
      for (var bri2 = 0; bri2 < bRows.length; bri2++) {
        var rmh = 0
        for (var rj2 = 0; rj2 < bRows[bri2].length; rj2++) {
          rmh = Math.max(rmh, cardHeightFor(bRows[bri2][rj2]))
        }
        bRowMaxHeights.push(rmh)
      }

      // Place rows from bottom up, anchored above the dock
      var bBottomY = bottomLimit
      for (var bri = bRows.length - 1; bri >= 0; bri--) {
        var row = bRows[bri]
        var rowMaxH = bRowMaxHeights[bri]
        // Top of this row = bBottomY - rowMaxH
        var rowTopY = bBottomY - rowMaxH
        // Place cards in this row, top-aligned to row's top edge
        var bX = margin
        for (var rk = 0; rk < row.length; rk++) {
          var rh2 = cardHeightFor(row[rk])
          var rw2 = cardWidthFor(row[rk])
          // Top-align: card top = rowTopY
          setPos(row[rk], bX, rowTopY)
          bX += rw2 + gap
        }
        bBottomY = rowTopY - gap
      }
    } else if (preset === "center") {
      // Balanced 2-column grid, centered on screen both axes.
      // Use greedy bin-packing to balance column heights.
      var cNumCols = ids.length > 4 ? 2 : 1
      var cCols = [[], []]
      var cColH = [0, 0]
      var cColW = [0, 0]
      for (var ci2 = 0; ci2 < ids.length; ci2++) {
        var ch2 = cardHeightFor(ids[ci2])
        var cwd = cardWidthFor(ids[ci2])
        var cTarget = cNumCols === 1 || cColH[0] <= cColH[1] ? 0 : 1
        cCols[cTarget].push(ids[ci2])
        cColH[cTarget] += ch2 + gap
        cColW[cTarget] = Math.max(cColW[cTarget], cwd)
      }

      // Total block dimensions
      var cTotalW = 0
      var cMaxH = 0
      for (var ccw = 0; ccw < cNumCols; ccw++) {
        if (cCols[ccw].length === 0) continue
        cTotalW += cColW[ccw] + (ccw > 0 ? gap : 0)
        cMaxH = Math.max(cMaxH, cColH[ccw] - gap)
      }

      // Center the block, accounting for bar at top and dock at bottom
      var cAvailH = bottomLimit - bar
      var cStartX = (screenW - cTotalW) / 2
      var cStartY = bar + Math.max(0, (cAvailH - cMaxH) / 2)

      // Place cards
      var cX = cStartX
      for (var col2 = 0; col2 < cNumCols; col2++) {
        if (cCols[col2].length === 0) continue
        var cY = cStartY
        for (var item2 = 0; item2 < cCols[col2].length; item2++) {
          var ih2 = cardHeightFor(cCols[col2][item2])
          var iw2 = cardWidthFor(cCols[col2][item2])
          // Center card within its column
          setPos(cCols[col2][item2], cX + (cColW[col2] - iw2) / 2, cY)
          cY += ih2 + gap
        }
        cX += cColW[col2] + gap
      }
    }

    root.config = c
    root.updateLayoutIds()
    root.widgetConfigRefresh()
    root.saveConfig()
    relayoutTimer.restart()
  }

  // IPC handler — allows opening settings and toggling edit mode
  // from keybindings, omarchy-shell, or qs ipc.
  ShellIpc {
    target: "io.github.tammyx44.omaglimpse"

    function openSettings(): void {
      root.settingsVisible = true
    }
    function openWidgetSettings(widgetId: string): void {
      root.pendingSettingsWidgetId = widgetId
      root.settingsVisible = true
      root.syncSettingsPanel()
    }
    function closeSettings(): void {
      root.settingsVisible = false
    }
    function toggleEdit(): void {
      root.editMode = !root.editMode
    }
    function preset(presetName: string): void {
      root.applyPreset(presetName)
    }
    function undo(): void { root.undoLayout() }
    function rescan(): void {
      configFile.reload()
    }
    function status(): string {
      var cards = []
      root.allEnabledIds.forEach(function(id) {
        var item = root.cardItemFor(id)
        if (item) cards.push({id:id, x:item.x, y:item.y, width:item.width, height:item.height, visible:item.visible,
          workspaces:Config.widgetWorkspaces(root.config, id), visibleOnWorkspace:item.workspaceShown,
          opacity:item.opacity, alertLevel:item.alertLevel, samplingActive:item.widgetItem && item.widgetItem.samplingActive !== undefined
            ? item.widgetItem.samplingActive : null})
      })
      var mediaCard = root.cardItemFor("media")
      var media = mediaCard ? mediaCard.widgetItem : null
      var player = media ? media.activePlayer : null
      return JSON.stringify({configLoaded:root.configLoaded, saving:!!root.inFlightText,
        pending:!!root.pendingConfig, persistenceBlocked:root.persistenceBlocked,
        externalConflict:root.externalConflict, saveStatus:root.saveStatus, configError:root.configError,
        settingsLoaded:!!root.settingsPanel,
        gpu: {pollingEnabled: gpuMonitor.pollingEnabled, discoveryReady: gpuMonitor.discoveryReady,
          devices: gpuMonitor.devices},
        activeLayoutKey:root.activeLayoutKey, currentLayoutKey:root.currentLayoutKey,
        activeWorkspace:root.activeWorkspace, workspaceSource:workspaceTracker.source, cards:cards,
        media: media ? {player:player ? player.dbusName : "", canSeek:media.canSeek,
          positionSupported:player ? player.positionSupported : false,
          lengthSupported:player ? player.lengthSupported : false,
          nativePosition:player ? player.position : 0, length:media.trackLength,
          livePosition:media.livePosition, freshTiming:!!media.timingSnapshot,
          reportedPosition:media.timingSnapshot ? media.timingSnapshot.position : null,
          seeking:media.seeking, samplingActive:media.samplingActive} : null})
    }
  }

  Component.onCompleted: configFile.reload()
  Component.onDestruction: root.finishPendingSave()

  // Content scale (see SizeTier.contentScale). A card with both sizes set and
  // larger than its design size in both directions is laid out at a virtual
  // size and drawn larger; the widget only ever sees the virtual config.
  function zoomFor(widgetId, cfg) {
    var entry = cfg && cfg.widgets ? cfg.widgets[widgetId] : null
    if (!entry) return 1
    return Tier.contentScale(widgetId, Number(entry.cardWidth), Number(entry.cardHeight)).scale
  }
  function zoomedConfig(widgetId, cfg) {
    var entry = cfg && cfg.widgets ? cfg.widgets[widgetId] : null
    if (!entry) return cfg
    var v = Tier.contentScale(widgetId, Number(entry.cardWidth), Number(entry.cardHeight))
    if (v.scale === 1) return cfg
    var c = shallowClone(cfg)
    c.widgets = shallowClone(c.widgets)
    c.widgets[widgetId] = shallowClone(c.widgets[widgetId])
    c.widgets[widgetId].cardWidth = v.width
    c.widgets[widgetId].cardHeight = v.height
    return c
  }

  // Push config + visual props into a loaded widget item.
  // Called on initial load and again on every configChanged.
  function applyWidgetProps(item, widgetId) {
    if (!item) return
    item.widgetId = widgetId
    item.config = root.zoomedConfig(widgetId, root.resizingId === widgetId && root.resizePreviewConfig ? root.resizePreviewConfig : root.config)
    item.transformOrigin = Item.TopLeft
    // The wrapper owns the visible card surface. Keeping the widget root
    // transparent lets content draw over either the flat surface or glass.
    item.cardColor = "transparent"
    item.borderColor = "transparent"
    item.textColor = root.resolvedText
    item.accentColor = root.resolvedAccent
    item.cardRadius = root.cardRadius
    item.gaugeDiameter = root.gaugeDiameter
    if ("samplingEnabled" in item) item.samplingEnabled = Qt.binding(function() { return samplingPolicy.samplingEnabled })
    if ("samplingMultiplier" in item) item.samplingMultiplier = Qt.binding(function() { return samplingPolicy.samplingMultiplier })
    if (widgetId === "systemMonitor" || widgetId === "temperature") item.gpuMonitor = gpuMonitor
    if (widgetId === "systemMonitor") item.editMode = root.editMode
    if (widgetId === "media") item.christmas = Qt.binding(function() { return root.christmasActive })
    root.updateCardMetric(item, widgetId)
  }

  // Live natural dimensions let height controls honour the content floor.
  property var cardMetrics: ({})
  // Stacking order among overlapping cards: each resize raises its card.
  property int raiseCounter: 0
  function updateCardMetric(item, widgetId) {
    if (!item) return
    var z = item.scale > 0 ? item.scale : 1
    var metric = { width: item.width * z, height: item.height * z, minimumHeight: item.minimumCardHeight,
      minimumWidth: item.minimumCardWidth }
    var old = root.cardMetrics[widgetId]
    if (old && old.width === metric.width && old.height === metric.height && old.minimumHeight === metric.minimumHeight
        && old.minimumWidth === metric.minimumWidth) return
    var next = shallowClone(root.cardMetrics)
    next[widgetId] = metric
    root.cardMetrics = next
  }

  // Cache of last known card sizes by widget ID.
  // Used to give newly created cards a stable initial size instead of
  // the 300x200 fallback, preventing the "disorientation" shift when
  // toggling widgets on/off.
  property var cardSizeCache: ({})

  function cacheCardSize(widgetId, w, h) {
    if (w > 0 && h > 0) {
      var cache = {}
      for (var k in root.cardSizeCache) cache[k] = root.cardSizeCache[k]
      cache[widgetId] = { width: w, height: h }
      root.cardSizeCache = cache
    }
  }

  function cachedCardWidth(widgetId) {
    var c = root.cardSizeCache[widgetId]
    return c ? c.width : root.cardWidth
  }

  function cachedCardHeight(widgetId) {
    var c = root.cardSizeCache[widgetId]
    return c ? c.height : 200
  }

  // --- Card component ---
  // Used by both Flow (auto) and Repeater (manual).
  // Dragging always works. Right-click uses TapHandler (no child interference).
  Component {
    id: widgetCard

    Item {
      id: card
      property string widgetId: ""
      property bool isManual: false

      // Size tracks the loaded widget item. Before the item is ready,
      // we use a static initial size (set once in onCompleted) to prevent
      // the 300x200 fallback jump. Using a plain property (not a binding
      // on root.cardSizeCache) avoids a binding loop.
      property real initialW: root.cardWidth
      property real initialH: 200
      readonly property real zoom: root.zoomFor(card.widgetId,
        root.resizingId === card.widgetId && root.resizePreviewConfig ? root.resizePreviewConfig : root.config)
      // A scaled card is exactly its whole-pixel size (virtual size x scale can
      // land a hair off in floating point).
      width: cardLoader.item ? (card.zoom !== 1 ? Math.round(cardLoader.item.width * card.zoom) : cardLoader.item.width) : card.initialW
      height: cardLoader.item ? (card.zoom !== 1 ? Math.round(cardLoader.item.height * card.zoom) : cardLoader.item.height) : card.initialH

      // Trigger relayout only during initial load (first 2 seconds).
      // After that, data-driven size changes (e.g. media starting/stopping)
      // should NOT trigger a relayout of all cards — that causes jitter.
      property bool hasSettled: false
      readonly property bool contentReady: cardLoader.status === Loader.Ready
      readonly property var widgetItem: cardLoader.item

      // Smooth position animation for auto-positioned cards.
      // When relayout moves cards, they slide instead of jumping.
      // Disabled during drag (manual positioning) and for manual cards.
      Behavior on x {
        enabled: !card.isManual && !root.dragInProgress
        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
      }
      Behavior on y {
        enabled: !card.isManual && !root.dragInProgress
        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
      }

      // Fade in new cards so they don't appear abruptly.
      // The target opacity is the per-card config opacity (default 1.0).
      property real targetOpacity: Config.widgetCardOpacity(root.config, card.widgetId)
      opacity: 0
      Behavior on opacity {
        NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic }
      }

      // Workspace rule. The card fades out when its workspace is left, and is
      // only hidden (so it stops sampling) once the fade is done. It keeps its
      // slot and its saved position the whole time; nothing here is persisted.
      readonly property bool workspaceShown: root.cardShownOnWorkspace(card.widgetId)
      property bool workspaceHidden: false
      onWorkspaceShownChanged: {
        if (card.workspaceShown) {
          workspaceHideTimer.stop()
          card.workspaceHidden = false
          card.opacity = card.targetOpacity
        } else {
          card.opacity = 0
          var fade = Style.duration(200)
          if (fade === 0 || card.opacity === 0) card.workspaceHidden = true
          else { workspaceHideTimer.interval = fade + 30; workspaceHideTimer.restart() }
        }
      }
      Timer {
        id: workspaceHideTimer
        repeat: false
        onTriggered: if (!card.workspaceShown) card.workspaceHidden = true
      }

      // Combined init: set cached size, fade in, start settle timer
      Component.onCompleted: {
        var c = root.cardSizeCache[card.widgetId]
        if (c) {
          card.initialW = c.width
          card.initialH = c.height
        }
        fadeInTimer.restart()
        settleTimer.restart()
      }
      Timer {
        id: fadeInTimer
        interval: 50
        repeat: false
        onTriggered: card.opacity = card.workspaceShown ? card.targetOpacity : 0
      }
      Timer {
        id: settleTimer
        interval: 2000
        repeat: false
        onTriggered: card.hasSettled = true
      }

      // Cache size + trigger relayout during initial load
      onWidthChanged: {
        if (!isManual) root.cacheCardSize(card.widgetId, width, height)
        if (!root.dragInProgress) relayoutTimer.restart()
      }
      onHeightChanged: {
        if (!isManual) root.cacheCardSize(card.widgetId, width, height)
        if (!root.dragInProgress) relayoutTimer.restart()
      }

      // Hidden once a workspace rule has faded the card out. The widget's own
      // `visible` is not consulted: it is inherited from this card, so reading
      // it back here would keep a hidden card hidden for good.
      visible: !card.workspaceHidden

      // Click-through: when enabled, the card ignores all mouse input.
      readonly property bool clickThrough: !root.editMode && Config.widgetClickThrough(root.config, card.widgetId)

      readonly property bool lightCard: (0.2126 * root.resolvedCardBg.r + 0.7152 * root.resolvedCardBg.g + 0.0722 * root.resolvedCardBg.b) >= 0.5
      // Flat keeps the original shadow. Frosted and Liquid scale it with strength.
      readonly property real shadowAmount: root.cardStyle === Glass.STYLE_FLAT ? 1 : Glass.emphasis(root.materialStrength)

      // Dark-theme shadow. Flat stays at the original alpha.
      Rectangle {
        anchors.fill: parent
        anchors.margins: -4
        radius: root.cardRadius + 4
        color: Qt.rgba(0, 0, 0, 0.35 * card.shadowAmount)
        z: -1
        opacity: 0.8
        visible: !card.lightCard
      }

      // Light-theme lift: a tight contact shadow plus a wide soft one. Without
      // these a pale translucent card has no separation from pale wallpaper.
      Rectangle {
        anchors.fill: parent
        anchors.margins: -2
        anchors.verticalCenterOffset: 1
        radius: root.cardRadius + 2
        color: Qt.rgba(0, 0, 0, 0.12 * card.shadowAmount)
        z: -2
        visible: card.lightCard
        layer.enabled: visible
        layer.effect: MultiEffect { blurEnabled: true; blur: Math.min(1, 0.35 * card.shadowAmount); blurMax: 16 }
      }
      Rectangle {
        anchors.fill: parent
        anchors.margins: -10
        anchors.verticalCenterOffset: 8
        radius: root.cardRadius + 10
        color: Qt.rgba(0, 0, 0, 0.075 * card.shadowAmount)
        z: -3
        visible: card.lightCard
        layer.enabled: visible
        layer.effect: MultiEffect { blurEnabled: true; blur: Math.min(1, 1.0 * card.shadowAmount); blurMax: 32 }
      }

      // Card surfaces are owned by the wrapper rather than by the widget
      // itself. That keeps one flat/glass implementation for every card and
      // lets the alert tint sit above the surface but below the content.
      BorderSurface {
        anchors.fill: parent
        visible: root.cardStyle === Glass.STYLE_FLAT
        color: root.resolvedCardBg
        borderSpec: Border.surfaceSpec("widget", "border", root.resolvedBorder, 1)
        radius: root.cardRadius
      }

      GlassSurface {
        anchors.fill: parent
        radius: root.cardRadius
        styleName: root.cardStyle
        strength: root.materialStrength
        baseColor: root.resolvedCardBg
        inkColor: root.resolvedText
        backdropPlate: wallpaperLoader.item
        // Loaders stay at 0,0, and a drag reparents the card onto the window
        // content item, so card.x/y is the plate coordinate in both cases.
        originX: card.x
        originY: card.y
        screenWidth: root.width
        screenHeight: root.height
      }

      // Sustained-reading highlight (lib/ReadingAlert.js): the rim warms while
      // the card's main reading stays high. Drawn over the card, so nothing
      // inside it moves; below the edit-mode border.
      readonly property int alertLevel: cardLoader.item && cardLoader.item.alertLevel !== undefined
        ? Number(cardLoader.item.alertLevel) || 0 : 0
      AlertRim {
        anchors.fill: parent
        radius: root.cardRadius
        level: card.alertLevel
      }

      // Above the alert tint but below the content, so a reading or a status
      // dot is never covered.
      ChristmasTrim {
        anchors.fill: parent
        widgetId: card.widgetId
        active: root.christmasActive && card.contentReady
      }

      // Edit mode highlight border (visual only)
      Rectangle {
        anchors.fill: parent
        anchors.margins: -3
        radius: root.cardRadius + 3
        color: "transparent"
        border.color: root.resolvedAccent
        border.width: 2
        z: 2
        visible: root.editMode
        opacity: dragHandler.active || card.resizing ? 0.9 : 0.5
        Behavior on opacity { NumberAnimation { duration: 200 } }
      }

      Loader {
        id: cardLoader
        source: root.widgetSourceUrl(card.widgetId)
        onLoaded: root.applyWidgetProps(item, card.widgetId)
      }
      Binding { target: cardLoader.item; property: "scale"; value: card.zoom; when: cardLoader.item !== null }
      // Widgets keep their corner radius, border and graph resolution right
      // on screen when drawn larger (see SizeTier.scaledBorder).
      Binding {
        target: cardLoader.item; property: "contentScale"; value: card.zoom
        when: cardLoader.item !== null && ("contentScale" in cardLoader.item)
      }

      // --- Resize ---
      // Pointer travel arrives from the handles as a delta. Each step is turned
      // into a rectangle by WidgetResize and previewed in memory; the release
      // commits it once (see finishResize).
      property var resizeSession: null
      readonly property bool resizing: card.resizeSession !== null
      property string resizeBadge: ""
      property string resizeHint: ""
      property string resizeLimit: ""
      property bool resizeLimitW: false
      property bool resizeLimitH: false

      // Auto cards become manual the first time they are moved or resized.
      function convertToManual() {
        if (card.isManual) return null
        card.isManual = true
        // Reparent to root's content item for free positioning
        var p = root.contentItem
        var localPos = card.mapToItem(p, 0, 0)
        card.parent = p
        card.x = localPos.x
        card.y = localPos.y
        return localPos
      }

      function beginResize() {
        if (root.layoutSwitchPending || root.dragInProgress || !card.contentReady) return
        var metric = root.cardMetrics[card.widgetId]
        // Limits come from the card's own readable minimum and from the screen,
        // not from fixed caps: any size the monitor can show is allowed.
        var minHeight = Math.max(Resize.MIN_HEIGHT, Math.ceil(Number(metric && metric.minimumHeight) || 0))
        var minWidth = Math.max(Resize.MIN_WIDTH, Math.ceil(Number(metric && metric.minimumWidth) || 0))
        var usableW = Math.max(minWidth, root.width - 2 * root.edgeMargin)
        var usableH = Math.max(minHeight, root.height - root.barOffset - root.dockOffset - 2 * root.edgeMargin)
        var start = { x: card.x, y: card.y, width: card.width, height: card.height }
        var converted = card.convertToManual()
        if (converted) { start.x = converted.x; start.y = converted.y }
        card.z = 100
        root.dragInProgress = true
        root.resizingId = card.widgetId
        card.resizeSession = { start: start, converted: converted !== null, last: null, lastKey: "", matchKey: "",
          neighbours: root.getAllCardRects(card.widgetId, true),
          limits: { minWidth: minWidth, maxWidth: usableW, minHeight: minHeight, maxHeight: usableH,
            bounds: { left: 0, top: root.barOffset, right: root.width, bottom: root.height - root.dockOffset } } }
      }

      function updateResize(handle, dx, dy, snapOff) {
        var s = card.resizeSession
        if (!s || !card.widgetItem) return
        var editor = root.config.editor || {}
        var r = Resize.resize(s.start, handle, { x: dx, y: dy }, s.limits, s.neighbours,
          { snap: !snapOff, snapNeighbours: !snapOff && editor.snapToCards !== false,
            step: 10, snapDistance: 8, gap: root.cardSpacing, previous: s.last })
        var key = [r.x, r.y, r.width, r.height, snapOff].join()
        if (key === s.lastKey) return
        s.lastKey = key
        s.last = r
        card.x = r.x
        card.y = r.y
        card.widgetItem.config = root.zoomedConfig(card.widgetId, root.resizePreviewFor(card.widgetId,
          r.touchedWidth ? r.width : undefined, r.touchedHeight ? r.height : undefined))

        card.resizeBadge = Math.round(card.width) + " \u00d7 " + Math.round(card.height)
        card.resizeLimit = Resize.limitLabel(r)
        card.resizeLimitW = r.touchedWidth && (r.atMinWidth || r.atMaxWidth || r.blockedWidth)
        card.resizeLimitH = r.touchedHeight && (r.atMinHeight || r.atMaxHeight || r.blockedHeight)
        var hints = []
        var matched = []
        if (r.snappedWidthTo) { hints.push(Config.widgetDisplayName(r.snappedWidthTo) + " width"); matched.push(r.snappedWidthTo) }
        if (r.snappedHeightTo) { hints.push(Config.widgetDisplayName(r.snappedHeightTo) + " height"); matched.push(r.snappedHeightTo) }
        card.resizeHint = snapOff ? "Snapping off" : (hints.length ? "Matches " + hints.join(" and ") : "")
        var matchKey = matched.join()
        if (matchKey !== s.matchKey) {
          s.matchKey = matchKey
          root.resizeMatches = s.neighbours.filter(function(o) { return matched.indexOf(o.widgetId) !== -1 })
        }
      }

      // One gesture, one undo step, one save. The commit is deferred so the
      // card is not torn down inside its own pointer handler (as drag does).
      function finishResize(canceled) {
        var s = card.resizeSession
        if (!s) return
        card.resizeSession = null
        card.resizeBadge = ""; card.resizeHint = ""; card.resizeLimit = ""
        card.resizeLimitW = false; card.resizeLimitH = false
        var last = canceled ? null : s.last
        var endRect = last || { x: Math.round(s.start.x), y: Math.round(s.start.y) }
        var values = {}
        if (s.converted || endRect.x !== Math.round(s.start.x) || endRect.y !== Math.round(s.start.y)) {
          values.x = endRect.x
          values.y = endRect.y
        }
        if (last && last.touchedWidth && last.width !== Math.round(s.start.width)) values.cardWidth = last.width
        if (last && last.touchedHeight && last.height !== Math.round(s.start.height)) values.cardHeight = last.height
        card.x = endRect.x
        card.y = endRect.y
        // The card that was just resized stays above any card it now overlaps.
        root.raiseCounter += 1
        card.z = Math.min(99, 1 + root.raiseCounter * 0.001)
        var id = card.widgetId
        Qt.callLater(function() {
          root.resizingId = ""
          root.resizePreviewConfig = null
          root.resizeMatches = []
          root.commitCardGeometry(id, values)
          root.dragInProgress = false
          relayoutTimer.restart()
        })
      }

      // Double-click an edge to return that axis to Auto, a corner for both.
      function resetSize(handle) {
        if (root.layoutSwitchPending || root.dragInProgress) return
        var values = {}
        if (handle.indexOf("e") !== -1 || handle.indexOf("w") !== -1) values.cardWidth = 0
        if (handle.indexOf("n") !== -1 || handle.indexOf("s") !== -1) values.cardHeight = 0
        root.commitCardGeometry(card.widgetId, values)
        relayoutTimer.restart()
      }

      Loader {
        id: handlesLoader
        anchors.fill: parent
        z: 3
        active: root.editMode && !card.clickThrough
        sourceComponent: ResizeHandles {
          accentColor: root.resolvedAccent
          limitColor: Commons.Color.urgent
          textColor: Commons.Color.popups.text
          badgeColor: Commons.Color.popups.background
          cardRadius: root.cardRadius
          interactive: !root.layoutSwitchPending && card.contentReady
          badgeText: card.resizeBadge
          hintText: card.resizeHint
          limitText: card.resizeLimit
          limitWidth: card.resizeLimitW
          limitHeight: card.resizeLimitH
          onResizeStarted: function(handle) { card.beginResize() }
          onResizeMoved: function(handle, dx, dy, snapOff) { card.updateResize(handle, dx, dy, snapOff) }
          onResizeFinished: function(handle, canceled) { card.finishResize(canceled) }
          onResetRequested: function(handle) { card.resetSize(handle) }
        }
      }

      Connections {
        target: cardLoader.item
        ignoreUnknownSignals: true
        function onGpuSelected(deviceId) { root.updateWidgetConfig("systemMonitor", "gpuDevice", deviceId) }
        function onMinimumCardHeightChanged() { root.updateCardMetric(cardLoader.item, card.widgetId) }
        function onWidthChanged() { root.updateCardMetric(cardLoader.item, card.widgetId) }
        function onHeightChanged() { root.updateCardMetric(cardLoader.item, card.widgetId) }
      }

      // Re-apply props when config changes
      Connections {
        target: root
        function onEditModeChanged() {
          if (card.widgetId === "systemMonitor" && cardLoader.item) cardLoader.item.editMode = root.editMode
          if (!root.editMode && card.resizing) card.finishResize(true)
        }
        function onLayoutSwitchPendingChanged() {
          if (root.layoutSwitchPending && card.resizing) card.finishResize(true)
        }
        function onWidgetConfigRefresh() {
          root.applyWidgetProps(cardLoader.item, card.widgetId)
          // Apply per-card opacity reactively
          if (card.opacity > 0 && card.workspaceShown) card.opacity = card.targetOpacity
        }
      }

      // Right-click context menu via TapHandler
      TapHandler {
        acceptedButtons: Qt.RightButton
        enabled: !card.clickThrough
        onTapped: function(eventPoint) {
          // Cards are direct children of root, so card.x/card.y are
          // already in screen coordinates.
          root.showContextMenu(card.widgetId, card.x + eventPoint.position.x, card.y + eventPoint.position.y)
        }
      }

      // Drag handler — always enabled.
      // Drag handler — always enabled, but doesn't own the card's position.
      // Uses target: null and manually updates card.x/card.y so that
      // the relayout function can freely set positions without conflict.
      property real dragStartX: 0
      property real dragStartY: 0

      DragHandler {
        id: dragHandler
        target: null
        xAxis.enabled: true
        yAxis.enabled: true
        margin: 4
        // Only allow dragging when edit mode is ON.
        // cursorShape must be conditional — Qt's default SizeAllCursor
        // can leak even when the handler is disabled on some versions.
        cursorShape: root.editMode ? Qt.SizeAllCursor : Qt.ArrowCursor
        enabled: root.editMode && !card.clickThrough && !root.layoutSwitchPending && !card.resizing

        onActiveChanged: {
          if (active) {
            root.dragInProgress = true
            card.z = 100  // bring dragged card to front
            card.dragStartX = card.x
            card.dragStartY = card.y
            if (!card.isManual) {
              // Convert from auto to manual
              var localPos = card.convertToManual()
              card.dragStartX = localPos.x
              card.dragStartY = localPos.y
            }
          }
          if (!active && card.isManual) {
            // Save position when drag ends, clamped to screen
            var finalX = Math.max(0, Math.min(card.x, root.width - card.width))
            var finalY = Math.max(root.barOffset, Math.min(card.y, root.height - root.dockOffset - card.height))
            // Final collision resolution
            var finalResolved = root.resolveDragCollision(card.widgetId, finalX, finalY, card.width, card.height)
            card.x = finalResolved.x
            card.y = finalResolved.y
            var completedId = card.widgetId
            Qt.callLater(function() { root.updateWidgetPosition(completedId, finalResolved.x, finalResolved.y) })
            // Restore z-order and unfreeze relayout
            card.z = 0
            root.dragInProgress = false
            root.guideX = -1
            root.guideY = -1
            relayoutTimer.restart()
          }
        }

        onTranslationChanged: {
          if (active) {
            var newX = card.dragStartX + translation.x
            var newY = card.dragStartY + translation.y
            // Clamp to screen
            newX = Math.max(0, Math.min(newX, root.width - card.width))
            newY = Math.max(root.barOffset, Math.min(newY, root.height - root.dockOffset - card.height))
            var options = root.shallowClone(root.config.editor || {})
            options.gap = root.cardSpacing
            var snapped = Layout.snapPosition({ x: newX, y: newY, width: card.width, height: card.height },
              root.getAllCardRects(card.widgetId, true), { left: 0, top: root.barOffset, right: root.width,
                bottom: root.height - root.dockOffset }, options)
            // Resolve collisions with other cards
            var resolved = root.resolveDragCollision(card.widgetId, snapped.x, snapped.y, card.width, card.height)
            root.guideX = resolved.x === snapped.x ? snapped.guideX : -1
            root.guideY = resolved.y === snapped.y ? snapped.guideY : -1
            card.x = resolved.x
            card.y = resolved.y
          }
        }
      }
    }
  }

  // --- Auto-positioned cards ---
  // Cards are direct children of root, positioned manually.
  // A Timer delays layout until all cards have loaded their content,
  // so we know their actual heights.
  Repeater {
    id: autoRepeater
    model: root.autoLayoutIds

    Loader {
      id: autoLoader
      required property var modelData
      sourceComponent: widgetCard
      onLoaded: {
        if (item) {
          item.widgetId = modelData
          item.isManual = false
          // Trigger a relayout after each card loads
          relayoutTimer.restart()
          // Force mask re-evaluation so input region picks up this card
          root.cardLoadCounter++
        }
      }

      Connections {
        target: root
        function onWidgetConfigRefresh() {
          relayoutTimer.restart()
        }
      }
    }
  }

  // Relayout timer — waits a brief moment for all card sizes to settle,
  // then positions them. A longer interval gives widgets time to load
  // their content and report their actual heights.
  Timer {
    id: relayoutTimer
    interval: 300
    repeat: false
    onTriggered: root.relayoutAutoCards()
  }

  property string layoutWarning: ""
  onWidthChanged: relayoutTimer.restart()
  onHeightChanged: relayoutTimer.restart()

  Timer {
    id: gpuLayoutRepairTimer
    interval: 2300
    repeat: true
    running: root.configLoaded && root.config.gpuLayoutRevision === 0
      && !root.editMode && !root.dragInProgress && !root.pendingConfig && !root.inFlightText
      && !root.persistenceBlocked && !root.externalConflict
    onTriggered: root.repairGpuUpgradeLayout()
  }

  function repairGpuUpgradeLayout() {
    if (!root.configLoaded || root.config.gpuLayoutRevision !== 0 || root.editMode
        || root.dragInProgress || root.pendingConfig || root.inFlightText
        || root.persistenceBlocked || root.externalConflict) return
    for (var i = 0; i < root.allEnabledIds.length; i++) {
      var card = root.cardItemFor(root.allEnabledIds[i])
      if (!card || !card.contentReady || !card.hasSettled) return
    }
    var rects = root.getAllCardRects("")
    rects.forEach(function(rect) { rect.manual = root.manualLayoutIds.indexOf(rect.widgetId) !== -1 })
    var monitorCfg = Config.widgetConfig(root.config, "systemMonitor")
    var result = monitorCfg && monitorCfg.showGpu !== false
      ? Layout.repairGpuStack(rects, root.cardSpacing, root.height - root.dockOffset)
      : { moves: [], blocked: false }
    var c = root.shallowClone(root.config)
    c.widgets = root.shallowClone(c.widgets)
    result.moves.forEach(function(move) {
      c.widgets[move.widgetId] = root.shallowClone(c.widgets[move.widgetId])
      c.widgets[move.widgetId].y = move.y
    })
    c.gpuLayoutRevision = 1
    root.config = c
    root.widgetConfigRefresh()
    root.saveConfig()
    relayoutTimer.restart()
  }

  function relayoutAutoCards() {
    if (root.dragInProgress) return
    root.layoutWarning = ""
    var ids = root.autoLayoutIds
    var maxWidth = root.width - 2 * root.edgeMargin
    var x = root.edgeMargin
    var y = root.barOffset + root.edgeMargin
    var rowHeight = 0
    for (var i = 0; i < ids.length; i++) {
      var loader = autoRepeater.itemAt(i)
      if (!loader || !loader.item) continue
      var card = loader.item
      if (card.isManual) continue
      if (x + card.width > maxWidth + root.edgeMargin && x > root.edgeMargin) {
        x = root.edgeMargin
        y += rowHeight + root.cardSpacing
        rowHeight = 0
      }
      card.x = x
      card.y = y
      x += card.width + root.cardSpacing
      rowHeight = Math.max(rowHeight, card.height)
    }
    var rects = []
    for (var j = 0; j < root.allEnabledIds.length; j++) {
      var item = root.cardItemFor(root.allEnabledIds[j])
      if (!item) continue
      item.x = Math.max(0, Math.min(item.x, root.width - item.width))
      item.y = Math.max(root.barOffset, Math.min(item.y, root.height - root.dockOffset - item.height))
      var rect = { x: item.x, y: item.y, width: item.width, height: item.height }
      if (rect.width > root.width || rect.y + rect.height > root.height - root.dockOffset)
        root.layoutWarning = "Cards do not fit. Reduce card sizes or disable a widget."
      for (var k = 0; k < rects.length; k++) {
        if (root.rectsOverlap(rect, rects[k], 0)) root.layoutWarning = "Cards overlap. Try a layout preset or reduce card sizes."
      }
      rects.push(rect)
    }
    if (root.fitMonitorLayoutPending) root.fitMonitorLayout()
  }

  // Fit only the active display profile after its real card sizes settle.
  // The outgoing profile was saved before switching, so a smaller display
  // cannot overwrite the arrangement on the larger one.
  function fitMonitorLayout() {
    if (root.activeLayoutKey !== root.currentLayoutKey || root.pendingConfig || root.inFlightText
        || root.persistenceBlocked || root.externalConflict) { relayoutTimer.restart(); return }
    for (var i = 0; i < root.allEnabledIds.length; i++) {
      var card = root.cardItemFor(root.allEnabledIds[i])
      if (!card || !card.contentReady || !card.hasSettled) { relayoutTimer.restart(); return }
    }
    root.fitMonitorLayoutPending = false
    var next = root.shallowClone(root.config)
    next.widgets = root.shallowClone(next.widgets)
    var changed = false
    root.manualLayoutIds.forEach(function(id) {
      var card = root.cardItemFor(id), saved = next.widgets[id]
      var x = Math.round(card.x), y = Math.round(card.y)
      if (saved.x !== x || saved.y !== y) {
        next.widgets[id] = root.shallowClone(saved)
        next.widgets[id].x = x; next.widgets[id].y = y
        changed = true
      }
    })
    if (changed) {
      root.config = next
      root.widgetConfigRefresh()
      root.saveConfig()
    }
  }

  // --- Manual-positioned cards (dragged out of Flow) ---
  Repeater {
    id: manualRepeater
    model: root.manualLayoutIds

    Loader {
      id: manualLoader
      required property var modelData
      sourceComponent: widgetCard
      onLoaded: {
        if (item) {
          item.widgetId = modelData
          item.isManual = true
          // No reparenting needed — the Repeater already places items
          // in the same coordinate space as the Flow.
          var x = Config.widgetX(root.config, modelData)
          var y = Config.widgetY(root.config, modelData)
          item.x = x >= 0 ? x : 0
          item.y = y >= 0 ? y : 0
          // Force mask re-evaluation so input region picks up this card
          root.cardLoadCounter++
        }
      }

      Connections {
        target: root
        function onWidgetConfigRefresh() {
          if (manualLoader.item) {
            var x = Config.widgetX(root.config, manualLoader.modelData)
            var y = Config.widgetY(root.config, manualLoader.modelData)
            if (x >= 0 && y >= 0) {
              manualLoader.item.x = x
              manualLoader.item.y = y
            }
          }
        }
      }
    }
  }

  // --- Context menu ---
  WidgetContextMenu {
    id: contextMenu
    widgetId: root.contextMenuWidgetId
    config: root.config
    editMode: root.editMode
    cardColor: Commons.Color.popups.background
    borderColor: Commons.Color.popups.border
    textColor: Commons.Color.popups.text
    accentColor: root.resolvedAccent
    visible: root.contextMenuVisible

    onWidgetConfigChanged: function(widgetId, key, value) { root.updateWidgetConfig(widgetId, key, value) }
    onOpenSettings: root.showSettings()
    onEditModeToggleRequested: root.toggleEditMode()
    onVisibleChanged: if (!visible) root.hideContextMenu()

    // Position the menu when it becomes visible
    Connections {
      target: root
      function onContextMenuVisibleChanged() {
        if (root.contextMenuVisible) {
          contextMenu.show(root.contextMenuX, root.contextMenuY)
        }
      }
    }
  }

  // --- Settings panel ---
  // Create the real PanelWindow only when opened, rather than putting it in
  // an Item Loader or leaving editable controls alive on the hidden desktop.
  Component {
    id: settingsPanelComponent
    SettingsPanel {
      screen: root.screen
      displayInventory: root.displayInventory
      selectedDisplay: root.selectedDisplay
      undoAvailable: root.undoStack.length > 0 && !root.layoutSwitchPending
      layoutStatus: root.layoutStatus
      layoutBusy: root.layoutSwitchPending
      cardMetrics: root.cardMetrics
      activeWorkspace: root.activeWorkspace
      onDisplaySelected: function(name) { root.selectDisplay(name) }
      onEditorChanged: function(key, value) { root.updateEditor(key, value) }
      onUndoRequested: root.undoLayout()
      onNamedLayoutRequested: function(name, action) { root.namedLayout(name, action) }
      gpuDevices: gpuMonitor.inventory
      configError: root.configError
      layoutWarning: root.layoutWarning
      saveStatus: root.saveStatus
      externalConflict: root.externalConflict
      onRetrySaveRequested: root.retryConfigSave()
      onResolveConflictRequested: function(keepLocal) { root.resolveConfigConflict(keepLocal) }
      config: root.config
      editMode: root.editMode
      visible: root.settingsVisible

      onWidgetConfigChanged: function(widgetId, key, value) { root.updateWidgetConfig(widgetId, key, value) }
      onGlobalConfigChanged: root.updateGlobalConfig(key, value)
      onColorConfigChanged: root.updateColorConfig(key, value)
      onResetRequested: root.resetConfig()
      onResetPositionsRequested: root.resetAllPositions()
      onEditModeToggleRequested: root.toggleEditMode()
      onPresetRequested: root.applyPreset(preset)
      onCloseRequested: root.hideSettings()
    }
  }

  // Live-update the context menu's editMode when it changes
  Connections {
    target: root
    function onWidgetConfigRefresh() {
      contextMenu.config = root.config
      contextMenu.editMode = root.editMode
    }
  }

  // Live-update the settings panel when config changes from any source.
  Connections {
    target: root
    function onWidgetConfigRefresh() {
      if (root.settingsPanel) {
        root.settingsPanel.config = root.config
        root.settingsPanel.editMode = root.editMode
      }
    }
  }
}
