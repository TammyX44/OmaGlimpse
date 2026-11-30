import QtQuick
import "../lib/ReadingAlert.js" as Alert

// One watched reading of a card (see lib/ReadingAlert.js). `level` is 0, 1
// (amber) or 2 (red). Nothing polls: the state steps when the value changes,
// and a single-shot timer lands a pending change when the value holds still
// (battery charge can stay put for minutes). Inactive (card hidden, sampling
// paused, switched off) resets to 0, so a card shown again starts calm.
QtObject {
  id: root
  property string kind: ""
  // NaN when there is no reading (loading, unavailable, not applicable).
  property real value: NaN
  property bool active: true
  // { holdMs, releaseMs } to override the defaults; tests only.
  property var timing: null
  property var alertState: Alert.initial()
  readonly property int level: root.active ? root.alertState.level : 0

  function update() {
    var now = Date.now()
    root.alertState = root.active ? Alert.step(root.alertState, root.value, now, Alert.spec(root.kind), root.timing) : Alert.initial()
    var due = root.alertState.dueAt
    if (due > 0) {
      pending.interval = Math.max(1, Math.ceil(due - now))
      pending.restart()
    } else pending.stop()
  }
  onValueChanged: root.update()
  onActiveChanged: root.update()
  onKindChanged: root.update()

  property Timer pending: Timer {
    repeat: false
    onTriggered: root.update()
  }
}
