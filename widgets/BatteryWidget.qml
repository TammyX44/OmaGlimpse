import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/WidgetConfig.js" as Config
import "../lib/WidgetTheme.js" as Theme
import "../lib/WidgetModel.js" as Model
import "../lib/SamplingModel.js" as Sampling
import "../lib/WidgetSizing.js" as Sizing
import "../lib/SizeTier.js" as Tier
import "../lib/WidgetTokens.js" as T
import "../lib/ReadingAlert.js" as Alert
import "../components"

// Battery & power card: circular charge gauge, status text, and
// power profile picker. Config-driven colors and refresh interval.
BorderSurface {
  id: root

  // --- Properties set by Widgets.qml ---
  property string widgetId: "battery"
  property var config: ({})
  property color cardColor: Qt.rgba(0.09, 0.09, 0.10, 0.95)
  property color borderColor: Qt.rgba(1, 1, 1, 0.12)
  property color textColor: Commons.Color.foreground
  property color accentColor: Commons.Color.accent
  property real cardRadius: T.radius.card
  property real gaugeDiameter: 120
  property bool samplingEnabled: true
  property real samplingMultiplier: 1
  readonly property bool samplingActive: root.samplingEnabled && root.visible
  // Sustained-reading highlight (lib/ReadingAlert.js): low charge, only while
  // running on the battery. Charging or plugged in is never a warning.
  readonly property bool alertEnabled: Alert.enabledFor(root.config, root.widgetId)
  readonly property int alertLevel: batteryAlert.level
  SustainedAlert {
    id: batteryAlert
    objectName: "batteryAlert"
    kind: "battery"
    active: root.alertEnabled && root.samplingActive
    follow: true // UPower is live: its value is always current
    value: root.batteryPresent && root.batteryState === "discharging" ? root.batteryFraction * 100 : NaN
  }

  // --- Config-driven settings ---
  readonly property var widgetCfg: Config.widgetConfig(root.config, root.widgetId) || {}
  readonly property int refreshInterval: Config.widgetRefreshInterval(root.config, root.widgetId)
  readonly property bool showProfiles: root.widgetCfg.showProfiles !== false
  readonly property bool showPower: root.widgetCfg.showPower !== false
  readonly property real widgetGaugeDiameter: Number(root.widgetCfg.gaugeDiameter) || root.gaugeDiameter
  readonly property real widgetCardWidth: Number(root.widgetCfg.cardWidth) || 0
  readonly property real requestedHeight: Sizing.requestedHeight(root.widgetCfg.cardHeight)
  readonly property bool profilesVisible: root.showProfiles && root.profiles.length > 0
  // Set by Widgets.qml: how many times larger than this layout the card is drawn.
  property real contentScale: 1

  // --- Size response (see lib/SizeTier.js and README "How cards respond to size") ---
  // Auto height keeps the classic stack and footprint: the configured ring,
  // grown by any width beyond the Auto width.
  readonly property real autoCardWidth: Math.max(260, root.widgetGaugeDiameter + 48)
  readonly property real preferredGaugeDiameter: Math.min(root.widgetGaugeDiameter, Math.max(60, root.width - 32))
  readonly property real autoRing: root.widgetCardWidth <= 0 ? root.preferredGaugeDiameter
    : Math.max(root.preferredGaugeDiameter, Sizing.ringDiameter(root.widgetGaugeDiameter,
      root.widgetCardWidth - 48, root.autoCardWidth - 48, 0))
  readonly property real naturalCardHeight: Math.max(root.autoRing + 32 + 5 + Math.ceil(batteryFont.height) + 10 + 16
    + (root.profilesVisible ? 36 : 0) + (root.profileError ? 10 + 14 : 0),
    Math.ceil(Tier.naturalHeight(root.autoRing + Math.min(2.5, Tier.ringK(root.autoRing, Math.max(120, root.widgetGaugeDiameter))) * (18 + 26 + 4
      + (root.profilesVisible ? 36 : 0)))))
  FontMetrics { id: batteryFont; font.family: Style.font.family; font.pixelSize: T.type.label }
  readonly property real minimumCardHeight: Sizing.minCardHeight
  readonly property real minimumCardWidth: Sizing.minCardWidth
  readonly property real padX: Tier.padX(root.width)
  readonly property real padY: Tier.padY(root.height)
  readonly property real innerWidth: Math.max(0, root.width - 2 * root.padX)
  readonly property real innerHeight: Math.max(0, root.height - 2 * root.padY)
  readonly property var pack: Tier.batteryPack({ width: root.innerWidth, height: root.innerHeight,
    pills: root.profilesVisible, refDiameter: Math.max(120, root.widgetGaugeDiameter), maxDiameter: root.requestedHeight <= 0 ? root.autoRing : Infinity })
  readonly property string tier: root.pack.mode
  readonly property real effectiveGaugeDiameter: root.pack.d
  readonly property real k: root.pack.k
  readonly property bool pillsShown: root.pack.pills
  readonly property bool compactLayout: root.tier !== "stacked"
  // Geometry of the three parts, per tier (see SizeTier.batteryPack).
  readonly property real statusHeight: Math.ceil((root.controlsBelow ? 18 : 16) * root.k)
  readonly property real pillHeight: Math.round(26 * root.k)
  readonly property bool controlsBelow: root.tier === "beside" && root.pillsShown
    && root.innerHeight >= root.effectiveGaugeDiameter + 8 * root.k + root.pillHeight
  readonly property bool powerDetailShown: root.controlsBelow && root.showPower
    && root.batteryInfo.available && root.batteryInfo.power !== ""
  readonly property real powerDetailHeight: root.powerDetailShown ? Math.ceil(14 * root.k) : 0
  readonly property real pillRowWidth: root.tier === "stacked" ? Math.min(root.innerWidth, 280 * root.k)
    : root.tier === "beside" ? Math.min(root.innerWidth - root.effectiveGaugeDiameter - 12 * root.k, 240 * root.k)
    : Math.min(240 * root.k, Math.max(132 * root.k, root.innerWidth - root.effectiveGaugeDiameter - 8 * root.k - 90 * root.k - 8 * root.k))
  readonly property real statusWidth: root.tier === "stacked" ? root.innerWidth
    : root.tier === "beside" ? root.pillsShown ? root.pillRowWidth : Math.min(root.innerWidth - root.effectiveGaugeDiameter - 12 * root.k, 220 * root.k)
    : Math.min(220 * root.k, root.innerWidth - root.effectiveGaugeDiameter - 8 * root.k
      - (root.pillsShown ? root.pillRowWidth + 8 * root.k : 0))
  // Whole block size, so it is centred in the card.
  readonly property real blockWidth: root.tier === "stacked" ? root.innerWidth
    : root.tier === "beside" ? root.effectiveGaugeDiameter + 12 * root.k + root.statusWidth
    : root.effectiveGaugeDiameter + 8 * root.k + root.statusWidth + (root.pillsShown ? 8 * root.k + root.pillRowWidth : 0)
  readonly property real blockHeight: root.tier === "stacked"
    ? root.effectiveGaugeDiameter + 18 * root.k + 10 * root.k + root.statusHeight + (root.pillsShown ? 10 * root.k + root.pillHeight : 0)
    : root.controlsBelow ? root.effectiveGaugeDiameter + 8 * root.k + root.pillHeight
    : root.effectiveGaugeDiameter

  color: root.cardColor
  borderSpec: Tier.scaledBorder(Border.surfaceSpec("widget", "border", root.borderColor, 1), root.contentScale)
  radius: root.cardRadius / Math.max(1, root.contentScale)

  width: widgetCardWidth > 0 ? widgetCardWidth : root.autoCardWidth
  height: Sizing.cardHeight(root.widgetCfg.cardHeight, root.naturalCardHeight, root.minimumCardHeight)



  readonly property var batteryDevice: UPower.displayDevice
  readonly property bool batteryPresent: !!(batteryDevice && batteryDevice.isPresent)
  readonly property bool onBattery: UPower.onBattery
  readonly property real batteryFraction: {
    // Quickshell's UPowerDevice.percentage is already a 0..1 fraction.
    // UPower's command-line output formats the same value as 0..100%, which
    // is why this must not be divided by 100 again here.
    var fraction = batteryPresent ? Number(batteryDevice.percentage) : 0
    return isFinite(fraction) ? Math.max(0, Math.min(1, fraction)) : 0
  }
  readonly property bool charging: batteryPresent && batteryDevice.state === UPowerDeviceState.Charging
  readonly property bool fullyCharged: batteryPresent && batteryDevice.state === UPowerDeviceState.FullyCharged
  readonly property string batteryState: {
    if (!batteryDevice) return "unknown"
    switch (batteryDevice.state) {
      case UPowerDeviceState.Charging: return "charging"
      case UPowerDeviceState.Discharging: return "discharging"
      case UPowerDeviceState.FullyCharged: return "charged"
      case UPowerDeviceState.Empty: return "empty"
      case UPowerDeviceState.PendingCharge: return "pending-charge"
      case UPowerDeviceState.PendingDischarge: return "pending-discharge"
      default: return "unknown"
    }
  }
  readonly property var batteryInfo: Model.batteryPresentation({
    ready: !!(batteryDevice && batteryDevice.ready), present: batteryPresent,
    state: batteryState, rate: batteryDevice ? batteryDevice.changeRate : null
  })

  property var profiles: []
  property string activeProfile: ""
  property int profileIndex: 0
  property string pendingProfile: ""
  property string inFlightProfile: ""
  property string profileError: ""
  property bool activeRefreshQueued: false
  property int confirmationReadSerial: 0
  readonly property string displayedProfile: root.pendingProfile || root.activeProfile

  // Linux platform_profile exposes a wider set of firmware names than
  // power-profiles-daemon's three public profiles. Normalize only for
  // comparison so keyboard/firmware changes still highlight the right pill.
  function normalizeProfileName(profile) {
    var name = String(profile || "").trim().toLowerCase()
    if (name === "low-power" || name === "cool" || name === "quiet") return "power-saver"
    if (name === "balanced-performance") return "balanced"
    if (name === "max-power") return "performance"
    return name
  }

  function profileMatches(candidate, active) {
    return root.normalizeProfileName(candidate) === root.normalizeProfileName(active)
  }

  // `short` is for pills too narrow to hold the full word.
  function profileLabel(profile, short) {
    var normalized = root.normalizeProfileName(profile)
    if (normalized === "power-saver") return short ? "Save" : "Saver"
    if (normalized === "balanced") return short ? "Bal" : "Balanced"
    if (normalized === "performance") return "Perf"

    var name = String(profile || "")
    return name.charAt(0).toUpperCase() + name.slice(1)
  }

  function nativeProfileName() {
    return Sampling.profileName(PowerProfiles.profile, PowerProfile.PowerSaver,
      PowerProfile.Balanced, PowerProfile.Performance)
  }

  function refreshActiveProfile() {
    // An explicit user action still needs confirmation if sampling is paused.
    if ((!root.samplingActive || !root.showProfiles) && !root.pendingProfile) return
    if (activeProfileProc.running) root.activeRefreshQueued = true
    else {
      activeProfileProc.readSerial += 1
      activeProfileProc.running = true
    }
  }

  // Native DBus notifications update the pill immediately; sysfs confirms
  // hardware state and catches firmware hotkeys that bypass the daemon.
  function refreshProfiles() {
    if (!root.showProfiles || !root.samplingActive) return
    if (!profilesProc.running) profilesProc.running = true
    root.refreshActiveProfile()
  }

  Connections {
    target: PowerProfiles
    function onProfileChanged() {
      root.activeProfile = root.nativeProfileName()
      root.refreshActiveProfile()
    }
    function onHasPerformanceProfileChanged() { root.refreshProfiles() }
  }

  // Parse the profile list (names only, no active state)
  function updateProfileList(raw) {
    var lines = String(raw || "").split("\n")
    var list = []
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (!line) continue
      list.push(line)
    }
    if (list.length > 0) {
      profiles = list
      for (var j = 0; j < list.length; j++) {
        if (root.profileMatches(list[j], activeProfile)) {
          profileIndex = j
          break
        }
      }
    }
  }

  // Parse the raw sysfs active profile — this is the source of truth.
  // powerprofilesctl may disagree with this when the profile was changed
  // by a physical hotkey or other firmware-level action.
  function updateActiveProfile(raw, readSerial) {
    if (!root.samplingActive && !root.pendingProfile) return
    var profile = String(raw || "").trim()
    if (profile) {
      activeProfile = profile
      if (root.pendingProfile && profileConfirmTimer.running && !actionProc.running
          && readSerial >= root.confirmationReadSerial
          && root.profileMatches(root.pendingProfile, profile)) {
        root.pendingProfile = ""
        profileConfirmTimer.stop()
      }
      for (var i = 0; i < profiles.length; i++) {
        if (root.profileMatches(profiles[i], profile)) {
          profileIndex = i
          break
        }
      }
    }
  }

  function setProfile(profile) {
    if (!profile) return
    var selected = ""
    for (var i = 0; i < root.profiles.length; i++) {
      if (String(root.profiles[i]) === String(profile)) {
        selected = String(root.profiles[i])
        break
      }
    }
    if (!selected) {
      root.profileError = "Unsupported power profile"
      return
    }
    root.profileError = ""
    root.pendingProfile = selected
    if (!actionProc.running) root.startProfileAction(selected)
  }

  function startProfileAction(profile) {
    root.inFlightProfile = profile
    profileConfirmTimer.stop()
    actionProc.command = ["timeout", "--kill-after=1s", "10s", "/usr/share/omarchy/bin/omarchy-powerprofiles-set",
      root.onBattery ? "battery" : "ac", profile]
    actionProc.running = true
  }

  readonly property string statusText: root.batteryInfo.status
  readonly property string compactSummary: root.statusText
    + (root.showPower && root.batteryInfo.available && root.batteryInfo.power
      ? " · " + root.batteryInfo.power : "")
  onShowProfilesChanged: if (showProfiles) Qt.callLater(root.refreshProfiles)
  onSamplingActiveChanged: if (root.samplingActive) Qt.callLater(root.refreshProfiles)

  // Profile list — load once at startup (rarely changes).
  // Uses omarchy-powerprofiles-list if available, falls back to powerprofilesctl.
  Process {
    id: profilesProc
    command: ["timeout", "--kill-after=1s", "3s", "sh", "-c", "omarchy-powerprofiles-list 2>/dev/null || powerprofilesctl list 2>/dev/null | awk '/^\\s*[* ]\\s*[a-zA-Z0-9-]+:$/{gsub(/^[*[:space:]]+|:$/,\"\"); print}' | tac"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateProfileList(text) }
  }

  // Active profile — read from sysfs (hardware truth) with powerprofilesctl fallback.
  // The sysfs file reflects the REAL hardware state including changes from
  // physical hotkeys (e.g. Lenovo G key, Fn+Q, etc.) that bypass power-profiles-daemon.
  // On systems without the ACPI platform profile driver, fall back to powerprofilesctl.
  Process {
    id: activeProfileProc
    objectName: "hardwareProfileProcess"
    property int readSerial: 0
    command: ["timeout", "--kill-after=1s", "2s", "sh", "-c", "cat /sys/firmware/acpi/platform_profile 2>/dev/null || powerprofilesctl get 2>/dev/null || echo ''"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateActiveProfile(text, activeProfileProc.readSerial) }
    onExited: {
      if (!root.activeRefreshQueued) return
      root.activeRefreshQueued = false
      Qt.callLater(root.refreshActiveProfile)
    }
  }

  // Slow hardware fallback for changes that emit no DBus notification.
  Timer {
    objectName: "hardwareProfileTimer"
    interval: Sampling.interval(10000, root.samplingMultiplier)
    repeat: true
    running: root.samplingActive && root.showProfiles
    onTriggered: root.refreshActiveProfile()
  }

  Timer {
    id: profileConfirmTimer
    objectName: "profileConfirmationTimer"
    interval: 3000
    repeat: false
    onTriggered: {
      if (!root.pendingProfile) return
      root.pendingProfile = ""
      root.profileError = "Profile change not confirmed by hardware"
      root.refreshProfiles()
    }
  }

  Process {
    id: actionProc
    onExited: function(exitCode) {
      var completed = root.inFlightProfile
      root.inFlightProfile = ""
      if (root.pendingProfile && !root.profileMatches(root.pendingProfile, completed)) {
        root.startProfileAction(root.pendingProfile)
        return
      }
      if (exitCode !== 0) {
        root.pendingProfile = ""
        root.profileError = "Could not change power profile"
      } else {
        // Never confirm using a pre-action reading or just the DBus signal.
        root.confirmationReadSerial = activeProfileProc.readSerial + 1
        profileConfirmTimer.restart()
      }
      root.refreshProfiles()
      root.refreshActiveProfile()
    }
  }

  Component.onCompleted: {
    root.activeProfile = root.nativeProfileName()
    root.refreshProfiles()
  }

  // Always visible — the card container handles visibility.
  // If no battery is present, the status text shows "No battery".
  visible: true

  Item {
    id: content
    objectName: "widgetSizingContent"
    x: root.padX + (root.innerWidth - width) / 2
    y: root.padY + (root.innerHeight - height) / 2
    width: Math.min(root.innerWidth, root.blockWidth)
    height: Math.min(root.innerHeight, root.blockHeight)

    CircularGauge {
      id: batteryGauge
      objectName: "batteryChargeGauge"
      x: root.tier === "stacked" ? (content.width - root.effectiveGaugeDiameter) / 2 : 0
      y: 0
      value: root.batteryFraction * 100
      label: "BATTERY"
      // Under a small ring the label would be cut; the percentage and status say enough.
      showLabel: root.tier === "stacked" && root.effectiveGaugeDiameter >= 72
      textScale: root.k
      labelSpacing: 5 * root.k
      arcWidth: Math.max(3, Math.round(root.effectiveGaugeDiameter * 0.027 * 2) / 2)
      displayText: root.batteryInfo.available ? "" : "—"
      subLabel: ""
      accentColor: Theme.resolveBatteryGaugeColor(root.config, root.widgetId, root.batteryFraction * 100, root.charging, root.accentColor)
      textColor: root.textColor
      subTextColor: Theme.resolveMutedColor(root.textColor)
      diameter: root.effectiveGaugeDiameter
    }

    // Status (or a profile error in its place), beside or under the ring.
    readonly property real statusX: root.tier === "stacked" ? 0 : root.effectiveGaugeDiameter + (root.tier === "beside" ? 12 : 8) * root.k
    readonly property real sideColumnHeight: root.statusHeight + root.powerDetailHeight
      + (root.powerDetailShown ? 4 * root.k : 0)
      + (root.pillsShown && !root.controlsBelow ? 8 * root.k + root.pillHeight : 0)
    readonly property real statusY: root.tier === "stacked" ? root.effectiveGaugeDiameter + 28 * root.k
      : root.tier === "beside" ? (root.effectiveGaugeDiameter - sideColumnHeight) / 2
      : (root.effectiveGaugeDiameter - root.statusHeight) / 2

    Text {
      id: batterySummary
      objectName: "batteryStatusSummary"
      x: content.statusX
      y: content.statusY
      width: Math.max(0, root.statusWidth)
      height: root.statusHeight
      text: root.controlsBelow ? root.statusText : root.compactSummary
      textFormat: Text.PlainText
      color: root.controlsBelow ? Theme.resolveSecondaryColor(root.textColor) : Theme.resolveMutedColor(root.textColor)
      visible: root.profileError === ""
      font.family: Style.font.family
      font.pixelSize: (root.controlsBelow ? T.type.title : T.type.body) * root.k
      font.weight: T.weight.semibold
      horizontalAlignment: root.tier === "stacked" ? Text.AlignHCenter : Text.AlignLeft
      verticalAlignment: Text.AlignVCenter
      maximumLineCount: 1
      elide: Text.ElideRight
      Accessible.role: Accessible.StaticText
      Accessible.name: text
    }
    Text {
      id: batteryPowerDetail
      objectName: "batteryPowerDetail"
      x: batterySummary.x
      y: batterySummary.y + batterySummary.height + 4 * root.k
      width: batterySummary.width
      height: root.powerDetailHeight
      text: root.batteryInfo.power
      textFormat: Text.PlainText
      color: Theme.resolveMutedColor(root.textColor)
      visible: root.powerDetailShown && root.profileError === ""
      font.family: Style.font.family
      font.pixelSize: T.type.body * root.k
      font.weight: T.weight.semibold
      horizontalAlignment: batterySummary.horizontalAlignment
      verticalAlignment: Text.AlignVCenter
      maximumLineCount: 1
      elide: Text.ElideRight
      Accessible.role: Accessible.StaticText
      Accessible.name: text
    }
    Text {
      id: compactProfileError
      objectName: "batteryCompactProfileError"
      visible: root.profileError !== ""
      x: batterySummary.x
      y: batterySummary.y
      width: batterySummary.width
      height: batterySummary.height
      text: root.profileError
      textFormat: Text.PlainText
      color: Theme.resolveStatusColor(Commons.Color.urgent)
      font.family: Style.font.family
      font.pixelSize: T.type.caption * root.k
      font.weight: T.weight.semibold
      horizontalAlignment: batterySummary.horizontalAlignment
      verticalAlignment: Text.AlignVCenter
      maximumLineCount: 1
      elide: Text.ElideRight
      Accessible.name: root.profileError
    }
    // Kept for the settings tests: the long error under the pills is the compact one now.
    Item { id: profileErrorText; objectName: "batteryProfileError"; visible: false; width: 0; height: 0 }

    Row {
      id: profileRow
      objectName: "batteryProfileControls"
      visible: root.pillsShown
      x: root.tier === "stacked" ? (content.width - width) / 2
        : root.tier === "beside" ? root.controlsBelow ? 0 : content.statusX
        : content.statusX + root.statusWidth + 8 * root.k
      y: root.tier === "stacked" ? content.statusY + root.statusHeight + 10 * root.k
        : root.tier === "beside" ? root.controlsBelow ? root.effectiveGaugeDiameter + 8 * root.k
        : content.statusY + root.statusHeight + 8 * root.k
        : (root.effectiveGaugeDiameter - root.pillHeight) / 2
      width: root.controlsBelow ? parent.width : root.pillRowWidth
      height: root.pillHeight
      spacing: 6 * root.k

      Repeater {
        model: root.profiles

        Rectangle {
          required property var modelData
          required property int index

          // Share the exact available row width so every pill remains equal.
          width: (profileRow.width - Math.max(0, root.profiles.length - 1) * profileRow.spacing)
            / Math.max(1, root.profiles.length)
          height: root.pillHeight
          radius: height / 2
          opacity: 1
          activeFocusOnTab: true
          Accessible.role: Accessible.Button
          Accessible.name: "Set power profile to " + String(modelData)
          Accessible.description: root.pendingProfile ? "Changing power profile" : ""
          Keys.onReturnPressed: root.setProfile(modelData)
          Keys.onSpacePressed: root.setProfile(modelData)
          color: {
            var name = String(modelData)
            var isActive = root.profileMatches(name, root.displayedProfile)
            return isActive
              ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.3)
              : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.05)
          }
          Behavior on color { ColorAnimation { duration: 180 } }
          border.color: {
            var name = String(modelData)
            var isActive = root.profileMatches(name, root.displayedProfile)
            return isActive ? root.accentColor : Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.08)
          }
          Behavior on border.color { ColorAnimation { duration: 180 } }
          border.width: isActive2() ? 1.5 : 1

          function isActive2() {
            var name = String(modelData)
            return root.profileMatches(name, root.displayedProfile)
          }

          Text {
            anchors.fill: parent
            anchors.margins: 2
            textFormat: Text.PlainText
            text: root.profileLabel(modelData, parent.width < 64 * root.k)
            color: parent.isActive2() ? root.accentColor : Theme.resolveMutedColor(root.textColor)
            font.family: Style.font.family
            font.pixelSize: T.type.label * root.k
            font.weight: T.weight.semibold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            maximumLineCount: 1
            elide: Text.ElideRight
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.setProfile(modelData)
          }
        }
      }
    }
  }
}
