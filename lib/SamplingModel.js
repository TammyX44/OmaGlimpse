// Pure helpers shared by the policy and sampling cards.
var POLL_IDLE_MIN_MS = 30000
var POLL_IDLE_MAX_MS = 60000
var POLL_LEGACY_MS = 2000
var EVENT_RECHECK_MS = 500
var FAILSAFE_MAX_MS = 3000

function interval(base, multiplier) {
  var ms = Number(base)
  var scale = Number(multiplier)
  if (!isFinite(ms) || ms <= 0) ms = 1000
  if (!isFinite(scale) || scale < 1) scale = 1
  return Math.min(2147483647, Math.max(1, Math.round(ms * scale)))
}

function lockState(raw) {
  var value = String(raw || "").trim()
  return value === "true" ? true : value === "false" ? false : null
}

// null means unavailable: callers retain the last successful observation.
function displayState(raw, screenName) {
  var monitors
  try { monitors = JSON.parse(String(raw || "")) } catch (_) { return null }
  if (!Array.isArray(monitors)) return null
  if (screenName) {
    monitors = monitors.filter(function(m) { return m && m.name === screenName })
    if (!monitors.length) return null
  }
  if (!monitors.length) return false
  var unknown = false
  for (var i = 0; i < monitors.length; i++) {
    var monitor = monitors[i]
    if (!monitor || typeof monitor.dpmsStatus !== "boolean") { unknown = true; continue }
    if (monitor.disabled === true) continue
    if (monitor.dpmsStatus) return true
  }
  return unknown ? null : false
}

function monitorSnapshots(monitorList) {
  if (!monitorList || !monitorList.length) return []
  var out = []
  for (var i = 0; i < monitorList.length; i++) {
    var entry = monitorList[i]
    if (!entry) continue
    var name = entry.name != null ? String(entry.name) : ""
    var ipc = entry.lastIpcObject != null ? entry.lastIpcObject : entry
    if (!ipc || typeof ipc.dpmsStatus !== "boolean") continue
    out.push({ name: name || String(ipc.name || ""), dpmsStatus: ipc.dpmsStatus, disabled: ipc.disabled === true })
  }
  return out
}

function snapshotsIncomplete(monitorList, snapshots, screenName) {
  if (!monitorList || !monitorList.length) return true
  var named = screenName ? String(screenName) : ""
  var need = 0
  for (var i = 0; i < monitorList.length; i++) {
    var entry = monitorList[i]
    if (!entry) continue
    if (named && String(entry.name || "") !== named) continue
    need++
  }
  if (!need) need = monitorList.length
  if (!named) return snapshots.length < monitorList.length
  return snapshots.length < need
}

function hyprlandEventWarrantsDisplayCheck(name) {
  var event = String(name || "").toLowerCase()
  if (!event) return false
  if (event.indexOf("monitor") >= 0) return true
  return event === "configreloaded" || event === "focusedmonv2"
}

function lockedHintFromGdbusGet(raw) {
  var text = String(raw || "")
  if (/\btrue\b/i.test(text)) return true
  if (/\bfalse\b/i.test(text)) return false
  return null
}

function lockedHintFromGdbusMonitorChunk(chunk) {
  var text = String(chunk || "")
  if (text.indexOf("LockedHint") < 0) return null
  if (/"LockedHint"\s*:\s*true/i.test(text) || /LockedHint['"]\s*,\s*true/i.test(text)) return true
  if (/"LockedHint"\s*:\s*false/i.test(text) || /LockedHint['"]\s*,\s*false/i.test(text)) return false
  if (/<true>/i.test(text) && text.indexOf("LockedHint") >= 0) return true
  if (/<false>/i.test(text) && text.indexOf("LockedHint") >= 0) return false
  return null
}

function backoffDelayMs(streak, minMs, maxMs) {
  var floor = isFinite(minMs) && minMs > 0 ? minMs : POLL_IDLE_MIN_MS
  var cap = isFinite(maxMs) && maxMs >= floor ? maxMs : POLL_IDLE_MAX_MS
  var level = Math.max(0, Math.floor(Number(streak) || 0))
  var delay = floor * Math.pow(2, Math.min(level, 4))
  return Math.min(cap, Math.max(floor, Math.round(delay)))
}

function createSpawnPlanner(options) {
  var cfg = options || {}
  var now = typeof cfg.now === "function" ? cfg.now : function() { return Date.now() }
  var minMs = cfg.minBackoffMs || POLL_IDLE_MIN_MS
  var maxMs = cfg.maxBackoffMs || POLL_IDLE_MAX_MS
  var legacyMs = cfg.legacyPollMs || POLL_LEGACY_MS
  var lockDBusOk = cfg.lockDBusAlive !== false
  var displayEventsOk = cfg.displayEventsAlive !== false
  var mode = cfg.mode === "legacy" ? "legacy" : "events"
  var state = {
    monitoring: !!cfg.monitoringEnabled,
    lockStreak: 0,
    displayStreak: 0,
    nextLockPollAt: 0,
    nextDisplayPollAt: 0,
    spawnLockPoll: 0,
    spawnDisplayPoll: 0,
    spawnLockDBus: 0,
    lastLockHintAt: 0,
    lastDisplayHintAt: 0
  }

  function resetLockDeadline(t) {
    state.lockStreak = 0
    state.nextLockPollAt = t + EVENT_RECHECK_MS
  }
  function resetDisplayDeadline(t) {
    state.displayStreak = 0
    state.nextDisplayPollAt = t + EVENT_RECHECK_MS
  }

  return {
    state: state,
    setMonitoring: function(enabled) {
      state.monitoring = !!enabled
      if (state.monitoring) {
        var t = now()
        resetLockDeadline(t)
        resetDisplayDeadline(t)
      }
    },
    onBoot: function() {
      if (!state.monitoring) return
      var t = now()
      state.spawnLockDBus = 1
      state.spawnLockPoll = 1
      if (mode === "events") state.spawnDisplayPoll = 0
      else state.spawnDisplayPoll = 1
      if (mode === "events") {
        resetLockDeadline(t)
        resetDisplayDeadline(t)
        state.nextLockPollAt = t + backoffDelayMs(0, minMs, maxMs)
        state.nextDisplayPollAt = t + backoffDelayMs(0, minMs, maxMs)
      } else {
        state.nextLockPollAt = t + legacyMs
        state.nextDisplayPollAt = t + legacyMs
      }
    },
    onLockSignal: function() {
      if (!state.monitoring) return
      state.lastLockHintAt = now()
      resetLockDeadline(state.lastLockHintAt)
    },
    onDisplaySignal: function() {
      if (!state.monitoring) return
      state.lastDisplayHintAt = now()
      resetDisplayDeadline(state.lastDisplayHintAt)
    },
    onLockDBusLost: function() {
      lockDBusOk = false
      state.lockStreak = 0
      state.nextLockPollAt = now() + Math.min(legacyMs * 5, minMs)
    },
    onDisplayEventsLost: function() {
      displayEventsOk = false
      state.displayStreak = 0
      state.nextDisplayPollAt = now() + Math.min(legacyMs * 5, minMs)
    },
    tick: function(at) {
      if (!state.monitoring) return { lockPoll: false, displayPoll: false }
      var t = at != null ? Number(at) : now()
      var out = { lockPoll: false, displayPoll: false }
      if (mode === "legacy") {
        if (t >= state.nextLockPollAt) {
          out.lockPoll = true
          state.spawnLockPoll++
          state.nextLockPollAt = t + legacyMs
        }
        if (t >= state.nextDisplayPollAt) {
          out.displayPoll = true
          state.spawnDisplayPoll++
          state.nextDisplayPollAt = t + legacyMs
        }
        return out
      }
      if (t >= state.nextLockPollAt) {
        out.lockPoll = true
        state.spawnLockPoll++
        state.lockStreak++
        var lockDelay = lockDBusOk
          ? backoffDelayMs(state.lockStreak, minMs, maxMs)
          : Math.max(minMs, legacyMs * 5)
        state.nextLockPollAt = t + lockDelay
      }
      if (t >= state.nextDisplayPollAt) {
        out.displayPoll = true
        state.spawnDisplayPoll++
        state.displayStreak++
        var displayDelay = displayEventsOk
          ? backoffDelayMs(state.displayStreak, minMs, maxMs)
          : Math.max(minMs, legacyMs * 5)
        state.nextDisplayPollAt = t + displayDelay
      }
      return out
    },
    spawnTotals: function() {
      return {
        lockPoll: state.spawnLockPoll,
        displayPoll: state.spawnDisplayPoll,
        lockDBus: state.spawnLockDBus,
        total: state.spawnLockPoll + state.spawnDisplayPoll + state.spawnLockDBus
      }
    },
    responseLatencyMs: function(kind) {
      if (kind === "lock") return state.lastLockHintAt > 0
        ? Math.max(0, state.nextLockPollAt - state.lastLockHintAt) : null
      if (kind === "display") return state.lastDisplayHintAt > 0
        ? Math.max(0, state.nextDisplayPollAt - state.lastDisplayHintAt) : null
      return null
    }
  }
}

function simulateLegacySpawns(durationMs, pollMs) {
  var total = Number(durationMs) || 60000
  var step = Number(pollMs) || POLL_LEGACY_MS
  var cycles = Math.floor(total / step)
  // Each refresh starts two timeout-wrapped collectors (four execve calls).
  return (cycles + 1) * 4
}

function simulateEventSpawns(durationMs, planner) {
  var p = planner || createSpawnPlanner({ monitoringEnabled: true, mode: "events" })
  p.onBoot()
  var total = Number(durationMs) || 60000
  for (var t = 0; t <= total; t += 250) p.tick(t)
  return p.spawnTotals().total
}

function profileName(profile, saver, balanced, performance) {
  if (profile === saver) return "power-saver"
  if (profile === balanced) return "balanced"
  if (profile === performance) return "performance"
  return ""
}

var exportApi = {
  POLL_IDLE_MIN_MS: POLL_IDLE_MIN_MS,
  POLL_IDLE_MAX_MS: POLL_IDLE_MAX_MS,
  POLL_LEGACY_MS: POLL_LEGACY_MS,
  EVENT_RECHECK_MS: EVENT_RECHECK_MS,
  FAILSAFE_MAX_MS: FAILSAFE_MAX_MS,
  interval: interval,
  lockState: lockState,
  displayState: displayState,
  monitorSnapshots: monitorSnapshots,
  snapshotsIncomplete: snapshotsIncomplete,
  hyprlandEventWarrantsDisplayCheck: hyprlandEventWarrantsDisplayCheck,
  lockedHintFromGdbusGet: lockedHintFromGdbusGet,
  lockedHintFromGdbusMonitorChunk: lockedHintFromGdbusMonitorChunk,
  backoffDelayMs: backoffDelayMs,
  createSpawnPlanner: createSpawnPlanner,
  simulateLegacySpawns: simulateLegacySpawns,
  simulateEventSpawns: simulateEventSpawns,
  profileName: profileName
}

if (typeof module !== "undefined") module.exports = exportApi