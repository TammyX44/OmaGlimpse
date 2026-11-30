import QtQuick
import "../lib/ReadingAlert.js" as Alert

// One watched reading of a card (see lib/ReadingAlert.js). `level` is 0, 1
// (amber) or 2 (red). Nothing polls.
//
// Cards call feed(value) where a fresh reading lands (NaN for a failed one),
// so a value left over from before a pause can never count towards the hold
// time. Live sources that are always current (UPower) set `follow` instead:
// then every change of `value` is a reading, and so is becoming active.
// A single-shot timer lands a pending change when no new reading comes
// (battery charge can stay put for minutes). Inactive (card hidden, sampling
// paused, switched off) resets to 0, so a card shown again starts calm.
QtObject {
  id: root
  property string kind: ""
  property bool active: true
  property bool follow: false
  property real value: NaN
  // { holdMs, releaseMs } to override the defaults; tests only.
  property var timing: null
  property var alertState: Alert.initial()
  property real lastValue: NaN
  readonly property int level: root.active ? root.alertState.level : 0

  function feed(v) {
    if (!root.active) return
    root.lastValue = typeof v === "number" ? v : NaN
    root.step()
  }
  function step() {
    var now = Date.now()
    root.alertState = Alert.step(root.alertState, root.lastValue, now, Alert.spec(root.kind), root.timing)
    var due = root.alertState.dueAt
    if (due > 0) {
      pending.interval = Math.max(1, Math.ceil(due - now))
      pending.restart()
    } else pending.stop()
  }
  onActiveChanged: {
    pending.stop()
    root.alertState = Alert.initial()
    root.lastValue = NaN
    if (root.active && root.follow) root.feed(root.value)
  }
  onValueChanged: if (root.follow) root.feed(root.value)

  property Timer pending: Timer {
    repeat: false
    onTriggered: if (root.active) root.step()
  }
}
