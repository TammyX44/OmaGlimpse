// Bounded recent history for one metric (CPU %, RAM %, temperature, ...).
// Timestamps are milliseconds. Pure data: no QML, and no clock of its own, so
// a history only ever grows when the caller records a sample that really
// landed. Nothing here animates or repaints on a timer.
//
// A point is { time, value, gap }. A gap point marks "no reliable reading
// here" (value is null). It is never drawn and it breaks the line, so a pause,
// a failed read or a resume is shown as a break instead of a joined line.
var windowMs = 60000
var maxSamples = 120

function isNumber(value) {
  return typeof value === "number" && isFinite(value)
}

function lastPoint(history) {
  return history.length > 0 ? history[history.length - 1] : null
}

// Returns a new array; the input is never modified. Points outside the window
// ending at `timestamp` are dropped, as is any point at or after `timestamp`
// (so a repeated or out-of-order timestamp replaces rather than stacks).
// A non-finite value, or gap === true, records a gap marker. Consecutive gap
// markers collapse into one so a long outage cannot fill the buffer.
function append(history, timestamp, value, gap) {
  var time = Number(timestamp)
  var source = Array.isArray(history) ? history : []
  if (!isFinite(time)) return source.slice(-maxSamples)
  var result = source.filter(function(point) {
    return point.time >= time - windowMs && point.time < time
  })
  var marker = gap === true || !isNumber(value)
  var previous = lastPoint(result)
  if (marker && previous && previous.gap) return result
  result.push({ time: time, value: marker ? null : value, gap: marker })
  return result.slice(-maxSamples)
}

// Records the first sample after a pause or resume: a gap marker 1 ms before
// it, then the sample. Without an earlier reading in the window there is
// nothing to break from, so it is just a normal append.
function appendAfterBreak(history, timestamp, value) {
  var time = Number(timestamp)
  var source = Array.isArray(history) ? history : []
  if (!isFinite(time)) return source.slice(-maxSamples)
  var kept = source.filter(function(point) { return point.time >= time - windowMs && point.time < time - 1 })
  if (kept.length > 0 && !lastPoint(kept).gap) kept = append(kept, time - 1, null, true)
  return append(kept, time, value, false)
}

// The newest real reading, or null.
function latest(history) {
  for (var i = (history || []).length - 1; i >= 0; i--) {
    if (!history[i].gap && isNumber(history[i].value)) return history[i]
  }
  return null
}

function visible(point, now) {
  return !point.gap && isNumber(point.value) && point.time >= now - windowMs && point.time <= now
}

// Min, max and newest value of the readings inside the window ending at `now`.
function summary(history, now) {
  var min = Infinity, max = -Infinity, count = 0, newest = null
  ;(history || []).forEach(function(point) {
    if (!visible(point, now)) return
    count++
    if (point.value < min) min = point.value
    if (point.value > max) max = point.value
    newest = point.value
  })
  return count === 0 ? { count: 0, min: null, max: null, latest: null }
    : { count: count, min: min, max: max, latest: newest }
}

// Fixed 0-100 scale for percentages.
var percentRange = { min: 0, max: 100 }

// Auto scale for values with no natural bounds (temperature). Never narrower
// than `minSpan`, centred on the data, so a steady 45 shows a calm flat line
// instead of magnified noise; wider data gets `padding` (a fraction of the
// span) above and below.
function autoRange(history, now, minSpan, padding) {
  var span = isNumber(minSpan) && minSpan > 0 ? minSpan : 10
  var pad = isNumber(padding) && padding >= 0 ? padding : 0.15
  var data = summary(history, now)
  if (data.count === 0) return { min: 0, max: span }
  var low = data.min, high = data.max
  if (high - low < span) {
    var middle = (low + high) / 2
    return { min: middle - span / 2, max: middle + span / 2 }
  }
  var extra = (high - low) * pad
  return { min: low - extra, max: high + extra }
}

// Drawable polylines, oldest to newest. x runs 0..width across the window
// ending at `now`; y runs 0 (top, `max`) to height (bottom, `min`). Values
// outside min..max are clamped to the edge. A line breaks at gap markers,
// after missing/stale points and wherever two neighbouring points are more
// than maxGapMs apart. A one-point polyline is kept so the newest reading can
// still be marked after a break; callers stroke only polylines of 2+ points.
function segments(history, now, width, height, min, max, maxGapMs) {
  var w = Number(width), h = Number(height)
  var low = Number(min), high = Number(max)
  var tolerance = Number(maxGapMs)
  if (!(w > 0) || !(h > 0) || !isFinite(w) || !isFinite(h)) return []
  if (!isFinite(low) || !isFinite(high) || !(high > low) || !isFinite(Number(now))) return []
  if (!(tolerance > 0)) tolerance = Infinity
  var lines = [], line = []
  var previous = null
  ;(history || []).forEach(function(point) {
    var drawable = visible(point, now)
    if (!drawable || (previous !== null && point.time - previous > tolerance)) {
      if (line.length > 0) lines.push(line)
      line = []
    }
    if (drawable) {
      var fraction = (Math.max(low, Math.min(high, point.value)) - low) / (high - low)
      line.push({ x: w * (1 - (now - point.time) / windowMs), y: h * (1 - fraction) })
      previous = point.time
    } else previous = null
  })
  if (line.length > 0) lines.push(line)
  return lines
}

if (typeof module !== "undefined") module.exports = {
  append: append, appendAfterBreak: appendAfterBreak, latest: latest,
  summary: summary, autoRange: autoRange, segments: segments,
  percentRange: percentRange, windowMs: windowMs, maxSamples: maxSamples
}
