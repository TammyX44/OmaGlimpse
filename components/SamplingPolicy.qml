import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Hyprland
import "../lib/SamplingModel.js" as Sampling

// Instantiate once in Widgets. Empty screenName means any powered output.
Scope {
  id: root

  property bool monitoringEnabled: true
  property bool enabled: true
  property string screenName: ""
  property real powerSaverMultiplier: 3
  readonly property bool powerSaver: PowerProfiles.profile === PowerProfile.PowerSaver
  readonly property bool samplingEnabled: root.enabled && !root.locked && root.displayOn
  readonly property real samplingMultiplier: root.powerSaver
    ? (isFinite(root.powerSaverMultiplier) ? Math.max(1, root.powerSaverMultiplier) : 1) : 1

  property bool locked: false
  property bool displayOn: true
  property string lockMonitorError: "Lock state not yet observed"
  property string displayMonitorError: "Display state not yet observed"

  readonly property int fallbackInterval: Sampling.POLL_IDLE_MIN_MS
  property bool lockDBusAlive: true
  property bool displayEventsAlive: true
  property int lockFallbackStreak: 0
  property int displayFallbackStreak: 0

  function observeLock(raw) {
    var state = Sampling.lockState(raw)
    root.lockMonitorError = state === null ? "Lock IPC unavailable or invalid" : ""
    if (state !== null) root.locked = state
  }
  function observeLockedHint(hint) {
    if (hint === null) return
    root.lockMonitorError = ""
    root.locked = hint
    root.armLockRecheck()
  }
  function observeDisplays(raw) {
    var state = Sampling.displayState(raw, root.screenName)
    root.displayMonitorError = state === null ? "Display IPC unavailable or invalid" : ""
    if (state !== null) root.displayOn = state
  }
  function syncDisplayFromHyprland() {
    var list = Hyprland.monitors.values
    var snaps = Sampling.monitorSnapshots(list)
    if (!snaps.length) return
    root.observeDisplays(JSON.stringify(snaps))
    if (Sampling.snapshotsIncomplete(list, snaps, root.screenName)) root.queueDisplayHyprctl()
  }
  function queueLockProbe() {
    if (!root.monitoringEnabled || lockPollProc.running) return
    lockPollProc.running = true
  }
  function queueDisplayHyprctl() {
    if (!root.monitoringEnabled || displayProc.running) return
    displayProc.running = true
  }
  function armLockRecheck() {
    lockFallbackStreak = 0
    lockFallbackTimer.interval = Sampling.EVENT_RECHECK_MS
    lockFallbackTimer.restart()
  }
  function armDisplayRecheck() {
    displayFallbackStreak = 0
    displayFallbackTimer.interval = Sampling.EVENT_RECHECK_MS
    displayFallbackTimer.restart()
  }
  function scheduleNextLockFallback() {
    var delay = root.lockDBusAlive
      ? Sampling.backoffDelayMs(root.lockFallbackStreak, Sampling.POLL_IDLE_MIN_MS, Sampling.POLL_IDLE_MAX_MS)
      : Math.max(Sampling.POLL_IDLE_MIN_MS, Sampling.POLL_LEGACY_MS * 5)
    lockFallbackTimer.interval = delay
    lockFallbackTimer.restart()
    root.lockFallbackStreak++
  }
  function scheduleNextDisplayFallback() {
    var delay = root.displayEventsAlive
      ? Sampling.backoffDelayMs(root.displayFallbackStreak, Sampling.POLL_IDLE_MIN_MS, Sampling.POLL_IDLE_MAX_MS)
      : Math.max(Sampling.POLL_IDLE_MIN_MS, Sampling.POLL_LEGACY_MS * 5)
    displayFallbackTimer.interval = delay
    displayFallbackTimer.restart()
    root.displayFallbackStreak++
  }
  function beginMonitoring() {
    if (!root.monitoringEnabled) return
    root.lockFallbackStreak = 0
    root.displayFallbackStreak = 0
    root.lockDBusAlive = true
    root.displayEventsAlive = true
    Hyprland.refreshMonitors()
    root.syncDisplayFromHyprland()
    if (!root.lockDBusProc.running) root.lockDBusProc.running = true
    if (!root.lockHintProc.running) root.lockHintProc.running = true
    root.queueLockProbe()
    if (Sampling.snapshotsIncomplete(Hyprland.monitors.values,
        Sampling.monitorSnapshots(Hyprland.monitors.values), root.screenName)) {
      root.queueDisplayHyprctl()
    }
    root.scheduleNextLockFallback()
    root.scheduleNextDisplayFallback()
  }
  function stopMonitoring() {
    lockDBusProc.running = false
    lockPollProc.running = false
    lockHintProc.running = false
    displayProc.running = false
    lockFallbackTimer.stop()
    displayFallbackTimer.stop()
  }
  onScreenNameChanged: {
    Hyprland.refreshMonitors()
    root.syncDisplayFromHyprland()
    root.queueDisplayHyprctl()
  }
  onMonitoringEnabledChanged: {
    if (root.monitoringEnabled) root.beginMonitoring()
    else root.stopMonitoring()
  }
  Component.onCompleted: {
    if (root.monitoringEnabled) root.beginMonitoring()
  }

  readonly property var _hyprlandDisplayKey: {
    var list = Hyprland.monitors.values
    var key = ""
    for (var i = 0; i < list.length; i++) {
      var entry = list[i]
      var ipc = entry && entry.lastIpcObject ? entry.lastIpcObject : null
      key += (entry ? entry.name : "?") + ":" + (ipc ? ipc.dpmsStatus : "?") + ";"
    }
    return key
  }
  on_HyprlandDisplayKeyChanged: root.syncDisplayFromHyprland()

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.monitoringEnabled || !event) return
      if (!Sampling.hyprlandEventWarrantsDisplayCheck(event.name)) return
      Hyprland.refreshMonitors()
      root.syncDisplayFromHyprland()
      root.armDisplayRecheck()
      if (Sampling.snapshotsIncomplete(Hyprland.monitors.values,
          Sampling.monitorSnapshots(Hyprland.monitors.values), root.screenName)) {
        root.queueDisplayHyprctl()
      }
    }
  }

  Process {
    id: lockDBusProc
    running: false
    command: ["gdbus", "monitor", "--session", "-y", "-d", "org.freedesktop.login1"]
    stdout: SplitParser {
      onRead: function(data) {
        if (!root.monitoringEnabled) return
        var hint = Sampling.lockedHintFromGdbusMonitorChunk(String(data))
        if (hint === null) return
        root.observeLockedHint(hint)
        root.queueLockProbe()
      }
    }
    onExited: function(code) {
      if (!root.monitoringEnabled) return
      root.lockDBusAlive = false
      root.lockMonitorError = "Lock signal source stopped"
      root.queueLockProbe()
      root.armLockRecheck()
    }
  }

  Process {
    id: lockHintProc
    running: false
    command: ["gdbus", "call", "--session", "--dest", "org.freedesktop.login1",
      "--object-path", "/org/freedesktop/login1/session/auto",
      "--method", "org.freedesktop.DBus.Properties.Get",
      "org.freedesktop.login1.Session", "LockedHint"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (!root.monitoringEnabled) return
        var hint = Sampling.lockedHintFromGdbusGet(text)
        if (hint !== null) root.observeLockedHint(hint)
      }
    }
  }

  Process {
    id: lockPollProc
    command: ["timeout", "--kill-after=0.25s", "1s", "omarchy-shell", "lock", "isLocked"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.monitoringEnabled) root.observeLock(text)
    }
    onExited: function(code) {
      if (!root.monitoringEnabled) return
      if (code !== 0) root.lockMonitorError = "Lock IPC failed or timed out"
      root.scheduleNextLockFallback()
    }
  }

  Process {
    id: displayProc
    command: ["timeout", "--kill-after=0.25s", "1s", "hyprctl", "-j", "monitors", "all"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.monitoringEnabled) root.observeDisplays(text)
    }
    onExited: function(code) {
      if (!root.monitoringEnabled) return
      if (code !== 0) {
        root.displayEventsAlive = false
        root.displayMonitorError = "Display IPC failed or timed out"
      }
      root.scheduleNextDisplayFallback()
    }
  }

  Timer {
    id: lockFallbackTimer
    repeat: false
    onTriggered: root.queueLockProbe()
  }
  Timer {
    id: displayFallbackTimer
    repeat: false
    onTriggered: {
      Hyprland.refreshMonitors()
      root.syncDisplayFromHyprland()
      root.queueDisplayHyprctl()
    }
  }
}