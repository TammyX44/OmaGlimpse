// Manual cards reflow to their compact floor; Auto retains the full footprint.
function requestedHeight(requested) {
  if (typeof requested !== "number" && typeof requested !== "string") return 0
  var value = Number(requested)
  return !isFinite(value) || value === 0 ? 0 : Math.round(Math.max(80, Math.min(1000, value)))
}
function cardHeight(requested, natural, minimum) {
  var floor = Number(natural)
  floor = isFinite(floor) ? Math.max(0, floor) : 0
  var value = requestedHeight(requested)
  if (value === 0) return floor
  var compactFloor = Number(minimum)
  compactFloor = minimum !== undefined && isFinite(compactFloor) ? Math.max(80, compactFloor) : floor
  return Math.max(compactFloor, value)
}


// Ring cards grow their rings into extra room a manual size gives them, up to
// twice the configured diameter and never past this many pixels.
var ringGrowth = 2
var ringCeiling = 240
function ringCap(configured) {
  var base = Number(configured)
  base = isFinite(base) ? Math.max(0, base) : 0
  return Math.max(base, Math.min(ringCeiling, base * ringGrowth))
}
// Ring diameter for a card with `room` pixels of width per ring, where
// `autoRoom` is what the Auto width gives each ring. The configured diameter is
// a starting size: a card narrower than Auto keeps min(configured, room), and
// each pixel of room beyond the Auto width adds a pixel to the ring, up to the
// cap. Growing from the Auto size keeps a card continuous with Auto.
function ringDiameter(configured, room, autoRoom, floor) {
  var base = Number(configured)
  base = isFinite(base) ? base : 0
  var space = Number(room)
  space = isFinite(space) ? space : 0
  var auto = Number(autoRoom)
  auto = isFinite(auto) ? auto : space
  var minimum = floor === undefined ? 40 : Number(floor)
  var start = Math.max(minimum, Math.min(base, space))
  var extra = Math.max(0, space - Math.max(auto, base))
  return Math.max(start, Math.min(ringCap(base), start + extra))
}

if (typeof module !== "undefined") {
  module.exports = { cardHeight: cardHeight, requestedHeight: requestedHeight, ringCap: ringCap,
    ringDiameter: ringDiameter, ringGrowth: ringGrowth, ringCeiling: ringCeiling }
}
