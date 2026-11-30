import QtQuick
import "../lib/MetricHistory.js" as History
import "../lib/WidgetTokens.js" as T

// Recent-trend strip: a line with a soft fill under it, a faint baseline and a
// dot on the newest reading. It is deliberately inert: no animation, no timer
// and no Behavior. The Canvas repaints only when the history, the scale, the
// size or a colour changes, so an idle card costs nothing between samples.
//
// `points` and `now` come from MetricHistory (the newest sample's timestamp
// anchors the right edge). Gaps in the history are drawn as breaks.
Item {
  id: root

  property var points: []
  property real now: 0
  property real minValue: History.percentRange.min
  property real maxValue: History.percentRange.max
  property real maxGapMs: 5000
  property color lineColor: "#9ece6a"
  property color textColor: "#ffffff"
  // Accessible.description reads "<label>, <spanText>, now <valueText>".
  property string label: ""
  property string valueText: ""
  property string spanText: "last minute"
  property bool showDot: true
  // The card is drawn this many times larger (content scale): the canvas
  // paints at that resolution so the line stays sharp, not a magnified bitmap.
  property real renderScale: 1
  readonly property real paintScale: Math.max(1, Math.min(4, root.renderScale))

  readonly property real dotRadius: T.sparkline.dot
  // Room so the newest dot and its halo are never clipped by the item edge.
  readonly property real edgeInset: Math.ceil(root.dotRadius * 2)
  // Same room as the top: the newest dot's halo must not be clipped when the value sits on the baseline.
  readonly property real baselineInset: root.edgeInset
  readonly property real plotWidth: Math.max(0, root.width - root.edgeInset)
  readonly property real plotHeight: Math.max(0, root.height - root.edgeInset - root.baselineInset)
  readonly property var lines: History.segments(root.points, root.now, root.plotWidth,
    root.plotHeight, root.minValue, root.maxValue, root.maxGapMs)
  readonly property int lineCount: root.lines.filter(function(line) { return line.length > 1 }).length
  readonly property bool hasLatest: root.lines.length > 0
    && root.lines[root.lines.length - 1][root.lines[root.lines.length - 1].length - 1].x >= root.plotWidth - 0.5
  property int paintCount: 0

  implicitHeight: T.sparkline.height
  height: implicitHeight

  Accessible.role: Accessible.Graphic
  Accessible.name: root.label !== "" ? root.label + " history" : "History"
  Accessible.description: root.label + ", " + root.spanText + ", "
    + (root.hasLatest && root.valueText !== "" ? "now " + root.valueText : "no recent reading")

  Canvas {
    id: canvas
    objectName: "sparklineCanvas"
    width: root.width * root.paintScale
    height: root.height * root.paintScale
    scale: 1 / root.paintScale
    transformOrigin: Item.TopLeft

    function repaint() { if (canvas.visible) canvas.requestPaint() }
    Connections {
      target: root
      function onLinesChanged() { canvas.repaint() }
      function onLineColorChanged() { canvas.repaint() }
      function onTextColorChanged() { canvas.repaint() }
      function onShowDotChanged() { canvas.repaint() }
    }
    onWidthChanged: repaint()
    onHeightChanged: repaint()
    onVisibleChanged: repaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, canvas.width, canvas.height)
      ctx.scale(root.paintScale, root.paintScale)
      var width = root.width, height = root.height
      root.paintCount++
      var floorY = root.edgeInset + root.plotHeight
      var baseline = height - 0.5

      ctx.strokeStyle = Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, T.sparkline.baselineAlpha)
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(0, baseline)
      ctx.lineTo(width, baseline)
      ctx.stroke()

      var c = root.lineColor
      var fill = ctx.createLinearGradient(0, root.edgeInset, 0, floorY)
      fill.addColorStop(0, Qt.rgba(c.r, c.g, c.b, T.sparkline.fillAlpha))
      fill.addColorStop(1, Qt.rgba(c.r, c.g, c.b, 0))
      var lines = root.lines
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i]
        if (line.length < 2) continue
        ctx.beginPath()
        ctx.moveTo(line[0].x, root.edgeInset + line[0].y)
        for (var j = 1; j < line.length; j++) ctx.lineTo(line[j].x, root.edgeInset + line[j].y)
        ctx.lineTo(line[line.length - 1].x, floorY)
        ctx.lineTo(line[0].x, floorY)
        ctx.closePath()
        ctx.fillStyle = fill
        ctx.fill()
        ctx.beginPath()
        ctx.moveTo(line[0].x, root.edgeInset + line[0].y)
        for (var k = 1; k < line.length; k++) ctx.lineTo(line[k].x, root.edgeInset + line[k].y)
        ctx.strokeStyle = c
        ctx.lineWidth = T.sparkline.line
        ctx.stroke()
      }

      if (root.showDot && root.hasLatest) {
        var tail = lines[lines.length - 1]
        var last = tail[tail.length - 1]
        ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.25)
        ctx.beginPath()
        ctx.arc(last.x, root.edgeInset + last.y, root.dotRadius * 2, 0, Math.PI * 2)
        ctx.fill()
        ctx.fillStyle = c
        ctx.beginPath()
        ctx.arc(last.x, root.edgeInset + last.y, root.dotRadius, 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }
}
