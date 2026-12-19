import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Optional EVE Online target-lock angle brackets around the focused window.
// Settings live in ~/.config/omarchy/eve-ux.json (targets.enabled, targets.brackets)
// and can be changed live in the EVE UX settings pane or:
//   omarchy-shell nunix.evetargets toggle
//   omarchy-shell nunix.evetargets set on|off
// The lock sound follows the shared voices.shipComputer / sounds.targetLockBeep
// settings through ~/.local/bin/eve-voice target.
Item {
  id: root

  property var shell: null
  property bool enabledState: true
  property bool bracketsEnabled: true

  property var clients: []
  property var monitors: []
  property int snapshotSerial: 0
  property string activeAddress: ""
  property string lastSoundAddress: ""
  property bool bootstrapped: false
  property real bracketInset: 0
  property real bracketOpacity: 1

  readonly property string scriptPath: decodeURIComponent(String(Qt.resolvedUrl("snapshot.sh")).replace(/^file:\/\//, ""))
  readonly property string voiceHelper: (Quickshell.env("HOME") || "") + "/.local/bin/eve-voice"
  readonly property string settingsPath: (Quickshell.env("HOME") || "") + "/.config/omarchy/eve-ux.json"

  // ------------------------------------------------------------ helpers
  function monitorById(id) {
    for (var i = 0; i < root.monitors.length; i++)
      if (Number(root.monitors[i].id) === Number(id)) return root.monitors[i]
    return null
  }

  function usableClient(c) {
    return c && c.address && c.mapped !== false && !c.hidden
      && c.workspace && Number(c.workspace.id) > 0 && c.at && c.size
  }

  function findActiveClient() {
    for (var i = 0; i < root.clients.length; i++) {
      var c = root.clients[i]
      if (root.usableClient(c) && Number(c.focusHistoryID) === 0) return c
    }
    return null
  }

  readonly property var activeClient: {
    var rev = root.snapshotSerial
    return root.findActiveClient()
  }

  readonly property bool activeFullscreen: {
    var c = root.activeClient
    return !!c && Number(c.fullscreen || 0) > 0
  }

  readonly property var activeGeometry: {
    var c = root.activeClient
    if (!c) return null
    var mon = root.monitorById(c.monitor)
    if (!mon) return null
    return {
      monitorName: String(mon.name || ""),
      x: Number(c.at[0]) - Number(mon.x),
      y: Number(c.at[1]) - Number(mon.y),
      w: Number(c.size[0]),
      h: Number(c.size[1])
    }
  }

  // ----------------------------------------------------------- settings
  function loadConfig(text) {
    var cfg = {}
    try { cfg = JSON.parse(String(text || "{}")) } catch (e) {}
    var targets = cfg && cfg.targets && typeof cfg.targets === "object" ? cfg.targets : {}
    root.enabledState = targets.enabled === undefined ? true : targets.enabled === true
    root.bracketsEnabled = targets.brackets === undefined ? true : targets.brackets === true
  }

  FileView {
    path: root.settingsPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadConfig(text())
    onFileChanged: reload()
    onLoadFailed: root.loadConfig("")
  }

  function setEnabled(value) {
    root.enabledState = !!value
    if (root.bracketsEnabled && root.enabledState) {
      root.bracketOpacity = 0
      root.bracketInset = 10
      lockInsetAnim.restart()
      lockOpacityAnim.restart()
    }
    Util.execDetached([(Quickshell.env("HOME") || "") + "/.local/bin/eve-settings", "set", "targets.enabled", root.enabledState ? "true" : "false"])
  }

  // ------------------------------------------------------------ snapshot
  function refresh() {
    if (!snapshotProc.running) snapshotProc.running = true
  }

  function applySnapshot(text) {
    var data = null
    try { data = JSON.parse(String(text || "{}")) } catch (e) { return }
    if (!data || !Array.isArray(data.clients)) return
    root.clients = data.clients
    root.monitors = Array.isArray(data.monitors) ? data.monitors : []
    root.snapshotSerial++
    var c = root.findActiveClient()
    var next = c ? String(c.address) : ""
    if (next !== root.activeAddress) root.onActiveChanged(next)
  }

  function onActiveChanged(next) {
    var changed = next !== "" && next !== root.lastSoundAddress
    root.activeAddress = next
    if (!root.bootstrapped) {
      root.bootstrapped = true
      root.lastSoundAddress = next
      return
    }
    if (!changed) return
    root.lastSoundAddress = next
    if (!root.enabledState) return
    Quickshell.execDetached([root.voiceHelper, "target"])
    if (root.bracketsEnabled) {
      root.bracketOpacity = 0
      root.bracketInset = 14
      lockInsetAnim.restart()
      lockOpacityAnim.restart()
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      switch (event.name) {
      case "activewindow": case "activewindowv2": case "openwindow": case "closewindow":
      case "movewindowv2": case "workspacev2": case "focusedmonv2": case "fullscreen":
      case "changefloatingmode": case "activespecial": case "activespecialv2":
      case "windowtitle": case "windowtitlev2":
        refreshTimer.restart()
        break
      }
    }
  }

  Timer {
    id: refreshTimer
    interval: 70
    repeat: false
    onTriggered: root.refresh()
  }

  Process {
    id: snapshotProc
    command: ["bash", root.scriptPath]
    stdout: StdioCollector {
      id: snapshotOut
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode === 0) root.applySnapshot(snapshotOut.text)
    }
  }

  NumberAnimation {
    id: lockInsetAnim
    target: root
    property: "bracketInset"
    from: 14
    to: 0
    duration: Style.duration(180)
    easing.type: Easing.OutCubic
  }

  NumberAnimation {
    id: lockOpacityAnim
    target: root
    property: "bracketOpacity"
    from: 0
    to: 1
    duration: Style.duration(140)
    easing.type: Easing.OutCubic
  }

  Component.onCompleted: refresh()

  ShellIpc {
    target: "nunix.evetargets"
    function toggle(): string {
      root.setEnabled(!root.enabledState)
      return root.enabledState ? "on" : "off"
    }
    function set(state: string): string {
      var v = String(state || "").toLowerCase()
      root.setEnabled(v === "on" || v === "true" || v === "1")
      return root.enabledState ? "on" : "off"
    }
    function state(): string {
      return JSON.stringify({
        enabled: root.enabledState,
        brackets: root.bracketsEnabled,
        active: root.activeAddress,
        visible: root.enabledState && root.bracketsEnabled && !root.activeFullscreen && root.activeGeometry !== null
      })
    }
  }

  // ------------------------------------------------- target brackets overlay
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: bracketWin
      required property var modelData
      screen: modelData

      readonly property var geo: root.activeGeometry
      readonly property bool active: root.enabledState && root.bracketsEnabled
        && !root.activeFullscreen && geo !== null && geo.monitorName === String(modelData.name)

      visible: active
      color: "transparent"
      anchors { top: true; left: true; right: true; bottom: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "nunix-eve-target-brackets"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      mask: Region {}

      Item {
        id: bracketBox
        visible: bracketWin.active
        x: bracketWin.geo ? bracketWin.geo.x + root.bracketInset : 0
        y: bracketWin.geo ? bracketWin.geo.y + root.bracketInset : 0
        width: bracketWin.geo ? Math.max(8, bracketWin.geo.w - 2 * root.bracketInset) : 0
        height: bracketWin.geo ? Math.max(8, bracketWin.geo.h - 2 * root.bracketInset) : 0
        opacity: root.bracketOpacity

        readonly property real corner: Math.min(Style.space(34), Math.max(18, Math.min(width, height) * 0.10))
        readonly property color ink: Commons.Color.accent
        readonly property color inkDim: Util.alpha(Commons.Color.accent, 0.45)

        // Four corner angle brackets with a faint mid-edge reticle tick.
        Rectangle { x: 0; y: 0; width: bracketBox.corner; height: Style.space(2); color: bracketBox.ink }
        Rectangle { x: 0; y: 0; width: Style.space(2); height: bracketBox.corner; color: bracketBox.ink }
        Rectangle { anchors.right: parent.right; y: 0; width: bracketBox.corner; height: Style.space(2); color: bracketBox.ink }
        Rectangle { anchors.right: parent.right; y: 0; width: Style.space(2); height: bracketBox.corner; color: bracketBox.ink }
        Rectangle { x: 0; anchors.bottom: parent.bottom; width: bracketBox.corner; height: Style.space(2); color: bracketBox.ink }
        Rectangle { x: 0; anchors.bottom: parent.bottom; width: Style.space(2); height: bracketBox.corner; color: bracketBox.ink }
        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: bracketBox.corner; height: Style.space(2); color: bracketBox.ink }
        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: Style.space(2); height: bracketBox.corner; color: bracketBox.ink }

        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 0; width: Style.space(24); height: 1; color: bracketBox.inkDim }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; width: Style.space(24); height: 1; color: bracketBox.inkDim }
        Rectangle { x: 0; anchors.verticalCenter: parent.verticalCenter; width: Style.space(14); height: 1; color: bracketBox.inkDim }
        Rectangle { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Style.space(14); height: 1; color: bracketBox.inkDim }
      }
    }
  }
}
