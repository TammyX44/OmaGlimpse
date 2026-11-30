// Sustained-reading highlight: a card's rim warms to amber (level 1) or red
// (level 2) when its main reading stays past a threshold, and settles back
// once the reading has recovered. Pure data, no QML and no clock of its own:
// the caller passes the time with every step, and `dueAt` says when a pending
// change would land if nothing new arrives.
//
// Entering a level needs the reading past its threshold for `holdMs`, so a
// short spike stays quiet. Leaving needs the reading back past the threshold
// by `hysteresis` for `releaseMs`, so a reading hovering on the line does not
// make the rim flicker.
var LEVEL_NONE = 0
var LEVEL_WARN = 1
var LEVEL_CRITICAL = 2

var holdMs = 5000
var releaseMs = 3000

// Thresholds per reading. `low: true` means low is bad (battery charge).
// Temperature is in degrees Celsius whatever unit the card shows; its red
// level is the card's own "Critical" (85 °C).
var DEFAULTS = {
  cpu: { warn: 85, critical: 95, hysteresis: 5 },
  ram: { warn: 90, critical: 96, hysteresis: 2 },
  temperature: { warn: 78, critical: 85, hysteresis: 3 },
  disk: { warn: 90, critical: 97, hysteresis: 1 },
  battery: { warn: 20, critical: 10, hysteresis: 2, low: true }
}

function isNumber(value) {
  return typeof value === "number" && isFinite(value)
}

function spec(kind) {
  return DEFAULTS[kind] || null
}

function initial() {
  return { level: LEVEL_NONE, target: LEVEL_NONE, since: 0, dueAt: 0 }
}

// The level a reading asks for, given the level already shown. A shown level
// is kept until the reading is past its threshold by the hysteresis margin.
function levelFor(value, s, current) {
  if (!s || !isNumber(value)) return LEVEL_NONE
  var sign = s.low ? -1 : 1
  var v = sign * value
  var warn = sign * s.warn, critical = sign * s.critical
  var margin = isNumber(s.hysteresis) && s.hysteresis > 0 ? s.hysteresis : 0
  if (v >= critical || (current >= LEVEL_CRITICAL && v > critical - margin)) return LEVEL_CRITICAL
  if (v >= warn || (current >= LEVEL_WARN && v > warn - margin)) return LEVEL_WARN
  return LEVEL_NONE
}

// One reading at time `now` (ms). `value` null/NaN means "no reading": any
// pending change is dropped and the shown level stays. Returns a new state.
function step(state, value, now, s, timing) {
  var st = state && isNumber(state.level) ? state : initial()
  var t = Number(now)
  if (!isNumber(t) || !s) return st
  var hold = timing && isNumber(timing.holdMs) ? Math.max(0, timing.holdMs) : holdMs
  var release = timing && isNumber(timing.releaseMs) ? Math.max(0, timing.releaseMs) : releaseMs
  if (!isNumber(value)) {
    // No reading (a dash on the card) is neither low nor high: it never starts
    // a level. A shown level stays through a short gap, then settles back after
    // the release time, so a card cannot stay red with nothing to back it up
    // (a battery put on the charger, a sensor that went away).
    if (st.level === LEVEL_NONE) return { level: LEVEL_NONE, target: LEVEL_NONE, since: 0, dueAt: 0 }
    var falling = st.target < st.level && isNumber(st.since) && st.since > 0
    var from = falling ? st.since : t
    if (t - from >= release) return { level: LEVEL_NONE, target: LEVEL_NONE, since: 0, dueAt: 0 }
    return { level: st.level, target: LEVEL_NONE, since: from, dueAt: from + release }
  }
  var target = levelFor(value, s, st.level)
  if (target === st.level) return { level: st.level, target: st.level, since: 0, dueAt: 0 }
  var rising = target > st.level
  // A pending change keeps its start while it points the same way, so a
  // reading moving between amber and red does not restart the wait.
  var sameWay = st.target !== st.level && isNumber(st.since) && (st.target > st.level) === rising
  var since = sameWay ? st.since : t
  var wait = rising ? hold : release
  if (t - since >= wait) return { level: target, target: target, since: 0, dueAt: 0 }
  return { level: st.level, target: target, since: since, dueAt: since + wait }
}

// Several readings on one card (CPU and RAM): the card shows the worst.
function worst(levels) {
  var out = LEVEL_NONE
  for (var i = 0; levels && i < levels.length; i++) {
    var l = Number(levels[i])
    if (isFinite(l) && l > out) out = Math.min(LEVEL_CRITICAL, l)
  }
  return out
}

// Whether a card's highlight is on: the global switch and the card's own.
// Both default to on; only an explicit false turns one off.
function enabledFor(config, widgetId) {
  var global = config && config.global ? config.global.readingAlerts : undefined
  if (global === false) return false
  var w = config && config.widgets ? config.widgets[widgetId] : null
  return !(w && w.readingAlert === false)
}

// Cards that have a main reading to watch.
var CARDS = ["systemMonitor", "temperature", "diskUsage", "battery"]
function supports(widgetId) {
  return CARDS.indexOf(widgetId) !== -1
}

if (typeof module !== "undefined") module.exports = {
  LEVEL_NONE: LEVEL_NONE, LEVEL_WARN: LEVEL_WARN, LEVEL_CRITICAL: LEVEL_CRITICAL,
  holdMs: holdMs, releaseMs: releaseMs, DEFAULTS: DEFAULTS, CARDS: CARDS,
  spec: spec, initial: initial, levelFor: levelFor, step: step, worst: worst,
  enabledFor: enabledFor, supports: supports
}
