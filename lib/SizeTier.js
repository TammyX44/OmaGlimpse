// How a card responds to its size. Pure functions, shared by Widgets.qml, the
// widgets and the tests (see README "How cards respond to size").
var minFont = 9

function contentScale(widgetId, width, height) {
  var w = Number(width), h = Number(height)
  var z = 1
  if (isFinite(w) && isFinite(h) && w > 0 && h > 0) {
    z = Math.min(w / 480, h / 300)
    if (z > 1) { z = Math.min(6, z); var vh = Math.max(1, Math.round(h / z)); z = Math.max(1, Math.min(6, h / vh)) }
    else z = 1
  }
  return { scale: z, width: w / z, height: h / z }
}

if (typeof module !== "undefined") module.exports = { minFont: minFont, contentScale: contentScale }
