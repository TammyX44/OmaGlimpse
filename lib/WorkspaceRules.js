// Per-card workspace rules: which Hyprland workspaces a card shows on.
// A rule is a sorted list of workspace ids (1..99). An empty list means
// "every workspace", which is how every card behaved before rules existed.
var MIN_ID = 1
var MAX_ID = 99
var MAX_COUNT = 99
var MAX_INPUT = 256 // longest text or array that is even looked at

function validId(n) {
  return typeof n === "number" && isFinite(n) && Math.floor(n) === n && n >= MIN_ID && n <= MAX_ID
}

// A list that came through a QML signal is a V4Sequence, not an Array.
function asList(value) {
  if (Array.isArray(value)) return value
  if (value === null || typeof value !== "object") return []
  var n = Number(value.length)
  return isFinite(n) && n >= 0 ? Array.prototype.slice.call(value, 0, MAX_INPUT) : []
}

// Any saved value -> sorted, de-duplicated list of valid ids. Never throws.
function normalize(value) {
  var list = asList(value)
  var seen = {}
  var out = []
  for (var i = 0; i < list.length && i < MAX_INPUT; i++) {
    var n = list[i]
    if (!validId(n) || seen[n]) continue
    seen[n] = true
    out.push(n)
  }
  out.sort(function(a, b) { return a - b })
  return out.slice(0, MAX_COUNT)
}

// "1, 3-5" -> { workspaces: [1,3,4,5], rejected: [] }. Anything that is not a
// number or a range of numbers inside 1..99 is dropped and reported in
// `rejected`, so the settings field can say what it did not understand.
function inspect(text) {
  var source = typeof text === "string" ? text.slice(0, MAX_INPUT * 4)
    : (typeof text === "number" ? String(text) : "")
  source = source.replace(/\s*[-‐-―−]\s*/g, "-")
  var tokens = source.split(/[\s,;]+/)
  var ids = []
  var rejected = []
  for (var i = 0; i < tokens.length; i++) {
    var token = tokens[i]
    if (token === "") continue
    var single = /^(\d{1,3})$/.exec(token)
    var range = /^(\d{1,3})-(\d{1,3})$/.exec(token)
    var low = NaN, high = NaN
    if (single) { low = high = Number(single[1]) }
    else if (range) {
      low = Math.min(Number(range[1]), Number(range[2]))
      high = Math.max(Number(range[1]), Number(range[2]))
    }
    if (!validId(low) || !validId(high)) {
      if (rejected.length < 8) rejected.push(token.slice(0, 16))
      continue
    }
    for (var n = low; n <= high; n++) ids.push(n)
  }
  return { workspaces: normalize(ids), rejected: rejected }
}

function parse(text) {
  return inspect(text).workspaces
}

// [1,3,4,5] -> "1, 3-5". Only runs of three or more become a range.
function format(list) {
  var ids = normalize(list)
  var parts = []
  var i = 0
  while (i < ids.length) {
    var j = i
    while (j + 1 < ids.length && ids[j + 1] === ids[j] + 1) j++
    if (j - i >= 2) parts.push(ids[i] + "-" + ids[j])
    else for (var k = i; k <= j; k++) parts.push(String(ids[k]))
    i = j + 1
  }
  return parts.join(", ")
}

// An empty rule shows everywhere. So does an unknown active workspace
// (-1, 0, null, undefined, a special or named workspace, which Hyprland gives
// ids below 1), so a card never vanishes while Hyprland is not ready. Any
// normal workspace is known, including ids above 99 that a rule cannot list:
// a card ruled to "6" stays hidden on workspace 100.
function visibleOn(workspaces, activeId) {
  var list = normalize(workspaces)
  if (list.length === 0) return true
  var id = activeId === null || activeId === undefined || activeId === "" ? NaN : Number(activeId)
  if (!isFinite(id) || Math.floor(id) !== id || id < MIN_ID) return true
  return list.indexOf(id) !== -1
}

if (typeof module !== "undefined") {
  module.exports = {
    MIN_ID: MIN_ID, MAX_ID: MAX_ID, MAX_COUNT: MAX_COUNT,
    normalize: normalize, inspect: inspect, parse: parse, format: format, visibleOn: visibleOn
  }
}
