import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import "../lib/WidgetTokens.js" as T
import "../lib/WidgetTheme.js" as Theme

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
  property color trackColor: Theme.resolveTrackColor(null, textColor)
  property color textColor: Commons.Color.foreground
  property color subTextColor: Qt.rgba(textColor.r, textColor.g, textColor.b, 0.60)
  property real diameter: 100
  // Stroke thickness: 4 px on the classic 110-px ring, in proportion above.
  property real arcWidth: Math.max(3, Math.round(diameter * 0.036 * 2) / 2)
  property bool showTicks: false     // draw 4 tick marks at 0/25/50/75%
  property color glowColor: "transparent" // subtle glow behind progress arc
  property color labelColor: textColor    // override label color (e.g. semantic)
  property real labelSpacing: 8           // gap between gauge and label
  property bool animateValue: true
  // Sample-to-sample jitter snaps; only a jump of at least this many points
  // sweeps. Every animated frame redraws the whole layer-shell window.
  property real animateThreshold: 8
  property bool showLabel: true
  // Label and detail text grow with a large ring (see SizeTier.fluidFont).
  property real textScale: 1
  // "below" (default), "right" (label column beside the ring) or "none".
  property string labelPlacement: "below"
  // Width of the label column when labelPlacement is "right".
  property real labelWidth: 80
  readonly property bool labelsBeside: gauge.labelPlacement === "right"
  // Beside the ring the labels are centred on it unless a top is given (so a
  // trend can sit under them).
  property real besideLabelTop: -1
  readonly property bool labelsShown: gauge.labelPlacement !== "none"

  // What is drawn: follows `value`, either snapping or sweeping (see onValueChanged).
  property real displayedValue: 0
  property bool valueSeen: false
  readonly property real fraction: Math.max(0, Math.min(1, displayedValue / 100))
  readonly property real arcRadius: diameter / 2 - arcWidth - 2
  readonly property real startAngle: 270
  readonly property real sweepAngle: 360

  width: gauge.labelsBeside ? diameter + 8 * gauge.textScale + gauge.labelWidth : diameter
  height: gauge.labelsBeside || !gauge.labelsShown ? diameter
    : diameter + (showLabel ? labelSpacing + gaugeLabel.implicitHeight : 0)
      + (subLabel !== "" ? T.spacing.xs * gauge.textScale + gaugeDetail.implicitHeight : 0)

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
    x: gauge.labelsBeside ? 0 : (gauge.width - width) / 2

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
    minimumPixelSize: 10
    color: gauge.textColor
    font.family: Style.font.family
    font.pixelSize: Math.max(T.type.label, gauge.diameter * 0.24)
    font.weight: T.weight.bold
  }

  // Label below the gauge — small, bold, letter-spaced
  Text {
    id: gaugeLabel
    visible: gauge.showLabel && gauge.labelsShown
    x: gauge.labelsBeside ? gauge.diameter + 8 * gauge.textScale : 0
    y: gauge.labelsBeside ? (gauge.besideLabelTop >= 0 ? gauge.besideLabelTop
      : (gauge.diameter - height - (gaugeDetail.visible ? T.spacing.xs * gauge.textScale + gaugeDetail.height : 0)) / 2)
      : gauge.diameter + gauge.labelSpacing
    width: gauge.labelsBeside ? gauge.labelWidth : gauge.width
    horizontalAlignment: gauge.labelsBeside ? Text.AlignLeft : Text.AlignHCenter
    elide: Text.ElideRight
    textFormat: Text.PlainText
    text: gauge.label
    color: gauge.labelColor
    font.family: Style.font.family
    font.pixelSize: T.type.label * gauge.textScale
    font.weight: T.weight.semibold
    font.letterSpacing: T.tracking.wide * gauge.textScale
  }

  // Sub-label (optional details) — very small, muted but readable
  Text {
    id: gaugeDetail
    x: gaugeLabel.x
    y: gauge.showLabel ? gaugeLabel.y + gaugeLabel.height + T.spacing.xs * gauge.textScale
      : gauge.labelsBeside ? (gauge.diameter - height) / 2 : gauge.diameter + T.spacing.xs * gauge.textScale
    width: gaugeLabel.width
    horizontalAlignment: gaugeLabel.horizontalAlignment
    elide: Text.ElideRight
    maximumLineCount: 1
    visible: gauge.subLabel !== "" && gauge.labelsShown
    textFormat: Text.PlainText
    text: gauge.subLabel
    color: gauge.subTextColor
    font.family: Style.font.family
    font.pixelSize: T.type.caption * gauge.textScale
    font.weight: T.weight.semibold
  }
}
