import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import "../lib/WidgetTokens.js" as T

// Circular ring gauge — reusable component for all widget gauges.
// Thin ring style matching macOS-style widget reference:
//   - Thin track ring (dim)
//   - Thin progress arc (accent or white)
//   - Large percentage text in center
//   - Small label below
//   - Optional sub-label with details
Item {
  id: gauge

  property real value: 0          // 0..100
  property string label: ""       // e.g. "CPU"
  property string subLabel: ""    // e.g. "Load 1.85"
  property string displayText: "" // overrides center text if non-empty
  property color accentColor: Commons.Color.accent
  property color trackColor: Qt.rgba(textColor.r, textColor.g, textColor.b, 0.10)
  property color textColor: Commons.Color.foreground
  property color subTextColor: Qt.rgba(textColor.r, textColor.g, textColor.b, 0.60)
  property real diameter: 100
  property real arcWidth: 4          // configurable stroke thickness
  property bool showTicks: false     // draw 4 tick marks at 0/25/50/75%
  property color glowColor: "transparent" // subtle glow behind progress arc
  property color labelColor: textColor    // override label color (e.g. semantic)
  property real labelSpacing: 8           // gap between gauge and label
  property bool animateValue: true
  // Sample-to-sample jitter snaps; only a jump of at least this many points
  // sweeps. Every animated frame redraws the whole layer-shell window.
  property real animateThreshold: 8
  property bool showLabel: true

  // What is drawn: follows `value`, either snapping or sweeping (see onValueChanged).
  property real displayedValue: 0
  property bool valueSeen: false
  readonly property real fraction: Math.max(0, Math.min(1, displayedValue / 100))
  readonly property real arcRadius: diameter / 2 - arcWidth - 2
  readonly property real startAngle: 270
  readonly property real sweepAngle: 360

  width: diameter
  height: diameter + (showLabel ? labelSpacing + gaugeLabel.implicitHeight : 0)
    + (subLabel !== "" ? T.spacing.xs + gaugeDetail.implicitHeight : 0)

  NumberAnimation {
    id: sweep
    target: gauge
    property: "displayedValue"
    duration: 250
    easing.type: Easing.OutCubic
  }

  function syncDisplayed() {
    sweep.stop()
    // The first real value (the gauge starts at 0 before data arrives) snaps.
    if (gauge.valueSeen && gauge.animateValue
        && Math.abs(gauge.value - gauge.displayedValue) >= gauge.animateThreshold) {
      sweep.to = gauge.value
      sweep.start()
    } else {
      gauge.displayedValue = gauge.value
    }
    if (gauge.value !== 0) gauge.valueSeen = true
  }

  onValueChanged: syncDisplayed()
  Component.onCompleted: { gauge.displayedValue = gauge.value; gauge.valueSeen = gauge.value !== 0 }

  Shape {
    id: shape
    width: gauge.diameter
    height: gauge.diameter
    preferredRendererType: Shape.CurveRenderer
    anchors.horizontalCenter: parent.horizontalCenter

    // Track: full circle, dim
    ShapePath {
      strokeWidth: gauge.arcWidth
      strokeColor: gauge.trackColor
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap

      PathAngleArc {
        centerX: gauge.diameter / 2
        centerY: gauge.diameter / 2
        radiusX: gauge.arcRadius
        radiusY: gauge.arcRadius
        startAngle: gauge.startAngle
        sweepAngle: gauge.sweepAngle
      }
    }

    // Glow: wider, dimmer arc behind progress (only when glowColor has alpha)
    ShapePath {
      strokeWidth: gauge.glowColor.a > 0 ? gauge.arcWidth + 4 : 0
      strokeColor: gauge.glowColor
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap

      PathAngleArc {
        centerX: gauge.diameter / 2
        centerY: gauge.diameter / 2
        radiusX: gauge.arcRadius
        radiusY: gauge.arcRadius
        startAngle: gauge.startAngle
        sweepAngle: gauge.sweepAngle * gauge.fraction
      }
    }

    // Progress arc
    ShapePath {
      strokeWidth: gauge.arcWidth
      strokeColor: gauge.accentColor
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap

      PathAngleArc {
        centerX: gauge.diameter / 2
        centerY: gauge.diameter / 2
        radiusX: gauge.arcRadius
        radiusY: gauge.arcRadius
        startAngle: gauge.startAngle
        sweepAngle: gauge.sweepAngle * gauge.fraction
      }
    }

    // Tick marks at 0/25/50/75% positions (only when showTicks is true)
    ShapePath {
      strokeWidth: gauge.showTicks ? 1 : 0
      strokeColor: Qt.rgba(gauge.textColor.r, gauge.textColor.g, gauge.textColor.b, 0.25)
      fillColor: "transparent"

      // 4 tick marks at 0%, 25%, 50%, 75% (angles 270, 0, 90, 180)
      PathMove { x: gauge.diameter / 2 + gauge.arcRadius + 1; y: gauge.diameter / 2 }
      PathLine { x: gauge.diameter / 2 + gauge.arcRadius - gauge.arcWidth - 1; y: gauge.diameter / 2 }

      PathMove { x: gauge.diameter / 2; y: gauge.diameter / 2 + gauge.arcRadius + 1 }
      PathLine { x: gauge.diameter / 2; y: gauge.diameter / 2 + gauge.arcRadius - gauge.arcWidth - 1 }

      PathMove { x: gauge.diameter / 2 - gauge.arcRadius - 1; y: gauge.diameter / 2 }
      PathLine { x: gauge.diameter / 2 - gauge.arcRadius + gauge.arcWidth + 1; y: gauge.diameter / 2 }

      PathMove { x: gauge.diameter / 2; y: gauge.diameter / 2 - gauge.arcRadius - 1 }
      PathLine { x: gauge.diameter / 2; y: gauge.diameter / 2 - gauge.arcRadius + gauge.arcWidth + 1 }
    }
  }

  // Center percentage text — large, bold
  Text {
    anchors.centerIn: shape
    width: gauge.diameter * 0.78
    height: Math.max(14, gauge.diameter * 0.34)
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    fontSizeMode: Text.Fit
    textFormat: Text.PlainText
    text: gauge.displayText !== "" ? gauge.displayText : (Math.round(gauge.displayedValue) + "%")
    minimumPixelSize: 9
    color: gauge.textColor
    font.family: Style.font.family
    font.pixelSize: Math.max(T.type.label, gauge.diameter * 0.24)
    font.weight: T.weight.bold
  }

  // Label below the gauge — small, bold, letter-spaced
  Text {
    id: gaugeLabel
    visible: gauge.showLabel
    width: gauge.width
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
    anchors.top: shape.bottom
    anchors.topMargin: gauge.labelSpacing
    anchors.horizontalCenter: shape.horizontalCenter
    textFormat: Text.PlainText
    text: gauge.label
    color: gauge.labelColor
    font.family: Style.font.family
    font.pixelSize: T.type.label
    font.weight: T.weight.medium
    font.letterSpacing: T.tracking.wide
  }

  // Sub-label (optional details) — very small, muted but readable
  Text {
    id: gaugeDetail
    width: gauge.width
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
    fontSizeMode: Text.Fit
    minimumPixelSize: 7
    maximumLineCount: 1
    visible: gauge.subLabel !== ""
    anchors.top: gauge.showLabel ? gaugeLabel.bottom : shape.bottom
    anchors.topMargin: T.spacing.xs
    anchors.horizontalCenter: shape.horizontalCenter
    textFormat: Text.PlainText
    text: gauge.subLabel
    color: gauge.subTextColor
    font.family: Style.font.family
    font.pixelSize: T.type.caption
  }
}
