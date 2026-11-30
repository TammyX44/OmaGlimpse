import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../components"
import "../lib/WorkspaceRules.js" as Rules
import "../lib/WidgetTokens.js" as Tokens

// "Show on workspaces" for one card: a field taking "1, 3-5", and an All reset.
// Nothing is saved until the field is committed with valid text.
Column {
  id: root
  property string widgetId: ""
  property var workspaces: []
  // Active workspace of the overlay's monitor; -1 when unknown.
  property int activeWorkspace: -1
  property real labelWidth: 100
  property color textColor: Commons.Color.foreground
  property color accentColor: Commons.Color.accent
  signal workspacesCommitted(var workspaces)
  spacing: Tokens.spacing.xs

  readonly property var current: Rules.normalize(root.workspaces)
  readonly property string currentText: Rules.format(root.current)
  property string typedError: ""
  // Room for every workspace written out one by one ("1, 2, ... 99" is 385
  // characters). Text that reaches the limit was cut by the field, so it is
  // refused rather than saved as a shorter rule than the one typed.
  readonly property int inputLimit: 512
  readonly property string hint: {
    var here = root.activeWorkspace > 0 ? "You are on workspace " + root.activeWorkspace + "." : "Active workspace unknown."
    if (root.current.length === 0) return "Shows on every workspace. " + here
    return (Rules.visibleOn(root.current, root.activeWorkspace) ? "Showing now. " : "Hidden here. ") + here
  }

  function check(text) {
    var result = Rules.inspect(text)
    if (String(text).length >= root.inputLimit) {
      result.tooLong = true
      root.typedError = "Too long. Use ranges, like 1-9, 12."
    } else {
      root.typedError = result.rejected.length > 0
        ? "Not understood: " + result.rejected.join(", ") + ". Use workspace numbers 1-99, like 1, 3-5." : ""
    }
    return result
  }
  function commit() {
    var result = root.check(field.text)
    if (result.rejected.length > 0 || result.tooLong) return
    if (Rules.format(result.workspaces) !== root.currentText) root.workspacesCommitted(result.workspaces)
    field.text = Rules.format(result.workspaces)
  }
  function showAll() {
    root.typedError = ""
    field.text = ""
    if (root.current.length > 0) root.workspacesCommitted([])
  }
  onCurrentTextChanged: if (!field.activeFocus && root.typedError === "") field.text = root.currentText

  Row {
    width: root.width
    height: 28
    spacing: 8

    Text {
      textFormat: Text.PlainText
      text: "Workspaces"
      color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.72)
      font.family: Style.font.family
      font.pixelSize: Tokens.type.body
      elide: Text.ElideRight
      width: root.labelWidth
      anchors.verticalCenter: parent.verticalCenter
    }
    SafeTextField {
      id: field
      objectName: root.widgetId + "WorkspacesField"
      width: Math.max(0, parent.width - root.labelWidth - 42 - 16)
      height: 28
      maximumLength: root.inputLimit
      text: root.currentText
      placeholderText: "All"
      Accessible.name: "Show " + root.widgetId + " on workspaces"
      onTextEdited: root.check(text)
      onAccepted: root.commit()
      onEditingFinished: root.commit()
    }
    Rectangle {
      objectName: root.widgetId + "WorkspacesAll"
      width: 42; height: 26; radius: Tokens.radius.control
      anchors.verticalCenter: parent.verticalCenter
      enabled: root.current.length > 0 || field.text !== ""
      opacity: enabled ? 1 : 0.4
      color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.06)
      border.width: activeFocus ? 1 : 0
      border.color: root.accentColor
      activeFocusOnTab: enabled
      Accessible.role: Accessible.Button
      Accessible.name: "Show " + root.widgetId + " on all workspaces"
      signal clicked()
      onClicked: root.showAll()
      Keys.onReturnPressed: clicked()
      Keys.onSpacePressed: clicked()
      Text {
        anchors.centerIn: parent
        text: "All"
        color: root.textColor
        font.family: Style.font.family
        font.pixelSize: Tokens.type.body
      }
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: parent.clicked()
      }
    }
  }
  Text {
    objectName: root.widgetId + "WorkspacesHint"
    width: root.width
    text: root.typedError !== "" ? root.typedError : root.hint
    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
    color: root.typedError !== "" ? Commons.Color.urgent : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.72)
    font.family: Style.font.family
    font.pixelSize: Tokens.type.body
  }
}
