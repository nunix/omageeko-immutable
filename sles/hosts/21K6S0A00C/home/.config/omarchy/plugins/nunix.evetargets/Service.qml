import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Metrics.js" as Metrics

// EVE Online target lock eye candy:
//  - subtle lock-on brackets around the focused window (click-through overlay)
//  - a compact "locked targets" HUD strip below the bar with shield/armour/hull
//    mini bars mapped to memory / CPU / temperature
//  - optional synthesized + voice target-locked callout on focus changes
//
// Toggle at runtime: omarchy-shell nunix.evetargets toggle
// Settings in shell.json plugins entry: enabled, brackets, strip, sound.
Item {
  id: root

  property var shell: null
  property bool enabledState: true
  property bool bracketsEnabled: true
  property bool stripEnabled: true
  property bool soundEnabled: true

  property var clients: []
  property var monitors: []
  property int snapshotSerial: 0
  property string activeAddress: ""
  property string lastSoundAddress: ""
  property bool bootstrapped: false
  property real bracketInset: 0
  property real bracketOpacity: 1

  // Ship HUD metrics (same sources as nunix.evedock).
  property real cpuUsage: -1
  property var cpuPrev: null
  property real memPct: -1
  property string tempPath: ""
  property real cpuTemp: -1

  readonly property string scriptPath: decodeURIComponent(String(Qt.resolvedUrl("snapshot.sh")).replace(/^file:\/\//, ""))
  readonly property string voiceHelper: (Quickshell.env("HOME") || "") + "/.local/bin/eve-voice"

  readonly property real shieldPct: root.memPct >= 0 ? Metrics.clampPercent(root.memPct) : 0
  readonly property real armorPct: root.cpuUsage >= 0 ? Metrics.clampPercent(root.cpuUsage) : 0
  readonly property real hullPct: root.cpuTemp > 0 ? Metrics.clampPercent((root.cpuTemp - 20) / 75 * 100) : 0
  readonly property color shieldColor: "#5fa8bc"
  readonly property color armorColor: "#d09050"
  readonly property color hullColor: root.hullPct >= 66 ? "#6aba90" : (root.hullPct >= 40 ? "#d09050" : "#c85555")

  // ------------------------------------------------------------ helpers
  function cleanClass(cls) {
    var c = String(cls || "")
    if (!c) return "app"
    if (c.indexOf("brave-") === 0) {
      var rest = c.substring(6)
      if (rest === "browser" || rest === "") return "brave"
      var labels = rest.split("__")[0].split(".").filter(function(p) {
        return p && ["www", "web", "mail", "com", "org", "net", "io", "app", "dev", "co", "uk", "de", "ch", "fr"].indexOf(p) === -1
      })
      if (rest.indexOf("mail.google") === 0) return "gmail"
      if (rest.indexOf("calendar.google") === 0) return "calendar"
      return labels.length ? labels[0] : "brave"
    }
    if (c.indexOf("chrome-") === 0) {
      var cl = c.substring(7).split("__")[0].split(".").filter(function(p) {
        return p && ["www", "web", "com", "org", "net", "io", "app", "dev", "co"].indexOf(p) === -1
      })
      return cl.length ? cl[0] : "chrome"
    }
    var bits = c.split(".")
    return bits[bits.length - 1] || c
  }

  function prettyName(value) {
    var s = String(value || "")
    if (!s) return "App"
    return s.replace(/[-_]+/g, " ").replace(/\b\w/g, function(ch) { return ch.toUpperCase() })
  }

  function appNameFor(cls) {
    var entry = null
    try { entry = DesktopEntries.heuristicLookup(String(cls || "")) } catch (e) {}
    if (entry && entry.name) return String(entry.name)
    var c = root.cleanClass(cls)
    if (c === "brave") return "Brave"
    if (c === "gmail") return "Gmail"
    if (c === "whatsapp") return "WhatsApp"
    return root.prettyName(c)
  }

  function monitorById(id) {
    for (var i = 0; i < root.monitors.length; i++)
      if (Number(root.monitors[i].id) === Number(id)) return root.monitors[i]
    return null
  }

  readonly property string focusedMonitorName: {
    for (var i = 0; i < root.monitors.length; i++)
      if (root.monitors[i] && root.monitors[i].focused) return String(root.monitors[i].name || "")
    return ""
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
      address: String(c.address),
      app: root.appNameFor(c.class),
      title: String(c.title || ""),
      monitorName: String(mon.name || ""),
      x: Number(c.at[0]) - Number(mon.x),
      y: Number(c.at[1]) - Number(mon.y),
      w: Number(c.size[0]),
      h: Number(c.size[1])
    }
  }

  readonly property var targets: {
    var rev = root.snapshotSerial
    var list = (root.clients || []).filter(function(c) { return root.usableClient(c) }).slice()
    list.sort(function(a, b) {
      var fa = a.focusHistoryID === undefined ? 9999 : Number(a.focusHistoryID)
      var fb = b.focusHistoryID === undefined ? 9999 : Number(b.focusHistoryID)
      return fa - fb
    })
    return list.slice(0, 5).map(function(c) {
      var app = root.appNameFor(c.class)
      return {
        address: String(c.address),
        app: app,
        letter: String(app || "?").substring(0, 1).toUpperCase(),
        title: String(c.title || app),
        active: Number(c.focusHistoryID) === 0
      }
    })
  }

  // ---------------------------------------------------------- settings
  function loadConfig(text) {
    var cfg = {}
    try { cfg = JSON.parse(String(text || "{}")) } catch (e) {}
    var list = Array.isArray(cfg.plugins) ? cfg.plugins : []
    var entry = null
    for (var i = 0; i < list.length; i++)
      if (list[i] && list[i].id === "nunix.evetargets") { entry = list[i]; break }
    function flag(key, fallback) {
      return entry && entry[key] !== undefined ? entry[key] === true : fallback
    }
    root.enabledState = flag("enabled", true)
    root.bracketsEnabled = flag("brackets", true)
    root.stripEnabled = flag("strip", true)
    root.soundEnabled = flag("sound", true)
  }

  function writeEnabled(value) {
    root.enabledState = !!value
    if (root.shell && typeof root.shell.updateEntryInline === "function") {
      root.shell.updateEntryInline("nunix.evetargets", {
        id: "nunix.evetargets",
        enabled: root.enabledState,
        brackets: root.bracketsEnabled,
        strip: root.stripEnabled,
        sound: root.soundEnabled
      })
    }
  }

  FileView {
    path: (Quickshell.env("HOME") || "") + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadConfig(text())
    onFileChanged: reload()
    onLoadFailed: root.loadConfig("")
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
    if (root.soundEnabled) Quickshell.execDetached([root.voiceHelper, "target-locked"])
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

  Component.onCompleted: {
    refresh()
    hwmonProc.running = true
  }

  // ------------------------------------------------------------- metrics
  function fmtPct(v) {
    if (!(v >= 0)) return "–"
    return Commons.I18n.formatNumber(Math.round(Math.max(0, Math.min(100, v)))) + "%"
  }

  Timer {
    id: pollTimer
    interval: 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      statFile.reload()
      memFile.reload()
      if (root.tempPath !== "") tempFile.reload()
    }
  }

  FileView {
    id: statFile
    path: "/proc/stat"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var next = Metrics.parseCpuLine(text())
      if (!next) return
      var pct = Metrics.cpuUsage(root.cpuPrev, next)
      root.cpuPrev = next
      if (pct >= 0) root.cpuUsage = pct
    }
  }

  FileView {
    id: memFile
    path: "/proc/meminfo"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var m = Metrics.parseMemInfo(text())
      if (m.totalKB <= 0) return
      root.memPct = Math.max(0, m.totalKB - m.availKB) / m.totalKB * 100
    }
  }

  FileView {
    id: tempFile
    path: root.tempPath !== "" ? root.tempPath : "/dev/null"
    watchChanges: false
    printErrors: false
    onPathChanged: if (root.tempPath !== "") reload()
    onLoaded: {
      var v = Number(text().trim()) / 1000
      if (isFinite(v) && v > 0) root.cpuTemp = v
    }
  }

  Process {
    id: hwmonProc
    command: ["bash", "-c",
      "for h in /sys/class/hwmon/hwmon*; do " +
        "n=$(cat \"$h/name\" 2>/dev/null); t=$(ls \"$h\"/temp*_input 2>/dev/null | head -n1); " +
        "if [ -n \"$n\" ] && [ -n \"$t\" ]; then echo \"$n=$t\"; fi; done"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var map = Metrics.parseHwmon(text)
        root.tempPath = map["k10temp"] || map["cpu_thermal"] || map["x86_pkg_temp"]
          || map["coretemp"] || map["amdgpu"] || map["nvme"] || ""
        if (root.tempPath !== "") Qt.callLater(function() { tempFile.reload() })
      }
    }
  }

  function focusTarget(address) {
    if (!/^0x[0-9a-f]+$/i.test(String(address || ""))) return
    Hyprland.dispatch('hl.dsp.focus({ window = "address:' + address + '" })')
  }

  ShellIpc {
    target: "nunix.evetargets"
    function toggle(): string {
      root.writeEnabled(!root.enabledState)
      return root.enabledState ? "on" : "off"
    }
    function set(state: string): string {
      var v = String(state || "").toLowerCase()
      root.writeEnabled(v === "on" || v === "true" || v === "1")
      return root.enabledState ? "on" : "off"
    }
    function state(): string {
      return JSON.stringify({
        enabled: root.enabledState,
        brackets: root.bracketsEnabled,
        strip: root.stripEnabled,
        sound: root.soundEnabled,
        active: root.activeAddress,
        targets: root.targets.length,
        cpu: root.fmtPct(root.cpuUsage),
        mem: root.fmtPct(root.memPct),
        temp: root.cpuTemp > 0 ? Math.round(root.cpuTemp) + "°" : "–"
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

        readonly property real corner: Math.min(Style.space(32), Math.max(16, Math.min(width, height) * 0.10))
        readonly property color ink: Commons.Color.accent
        readonly property color inkDim: Util.alpha(Commons.Color.accent, 0.45)

        // Four corner brackets, with a faint outer duplicate for Photon glow.
        Rectangle { x: 0; y: 0; width: bracketBox.corner; height: Style.space(2); color: bracketBox.ink }
        Rectangle { x: 0; y: 0; width: Style.space(2); height: bracketBox.corner; color: bracketBox.ink }
        Rectangle { anchors.right: parent.right; y: 0; width: bracketBox.corner; height: Style.space(2); color: bracketBox.ink }
        Rectangle { anchors.right: parent.right; y: 0; width: Style.space(2); height: bracketBox.corner; color: bracketBox.ink }
        Rectangle { x: 0; anchors.bottom: parent.bottom; width: bracketBox.corner; height: Style.space(2); color: bracketBox.ink }
        Rectangle { x: 0; anchors.bottom: parent.bottom; width: Style.space(2); height: bracketBox.corner; color: bracketBox.ink }
        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: bracketBox.corner; height: Style.space(2); color: bracketBox.ink }
        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: Style.space(2); height: bracketBox.corner; color: bracketBox.ink }

        // Mid-edge ticks like a targeting reticle.
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 0; width: Style.space(24); height: 1; color: bracketBox.inkDim }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; width: Style.space(24); height: 1; color: bracketBox.inkDim }
        Rectangle { x: 0; anchors.verticalCenter: parent.verticalCenter; width: Style.space(14); height: 1; color: bracketBox.inkDim }
        Rectangle { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Style.space(14); height: 1; color: bracketBox.inkDim }

        // Small target id tag above the top-left bracket.
        Rectangle {
          id: targetTag
          x: 0
          y: bracketBox.y > Style.space(72) ? -Style.space(24) : Style.space(6)
          width: tagText.implicitWidth + Style.space(14)
          height: Style.space(20)
          color: Util.alpha(Commons.Color.background, 0.86)
          border.width: 1
          border.color: Util.alpha(Commons.Color.accent, 0.7)
          radius: 2

          Text {
            id: tagText
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: "TARGET · " + (bracketWin.geo ? String(bracketWin.geo.app).toUpperCase() : "")
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.6
          }
        }
      }
    }
  }

  // --------------------------------------------------- locked-target strip
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: stripWin
      required property var modelData
      screen: modelData

      readonly property bool focused: String(modelData.name) === root.focusedMonitorName
      readonly property bool show: root.enabledState && root.stripEnabled
        && !root.activeFullscreen && root.targets.length > 0 && focused
      readonly property int topInset: Style.bar.sizeHorizontal + Style.space(8)

      visible: show
      color: "transparent"
      anchors { top: true; left: true; right: true }
      implicitHeight: topInset + Style.space(44) + Style.space(8)
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.namespace: "nunix-eve-targets"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      mask: Region { item: stripCard }

      BorderSurface {
        id: stripCard
        anchors.horizontalCenter: parent.horizontalCenter
        y: stripWin.topInset
        width: stripRow.implicitWidth + Style.space(20)
        height: Style.space(40)
        radius: 2
        color: Util.alpha(Commons.Color.background, 0.82)
        borderSpec: Border.surfaceSpec("notifications", "border", Commons.Color.accent, Math.max(1, Style.space(1)))
        padding: Style.space(8)

        Row {
          id: stripRow
          anchors.fill: parent
          anchors.leftMargin: stripCard.contentLeftInset + Style.space(2)
          anchors.rightMargin: stripCard.contentRightInset + Style.space(2)
          anchors.topMargin: stripCard.contentTopInset
          anchors.bottomMargin: stripCard.contentBottomInset
          spacing: Style.space(6)

          Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)
            Rectangle {
              width: Style.space(3)
              height: Style.space(20)
              radius: 1
              color: Commons.Color.accent
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              textFormat: Text.PlainText
              anchors.verticalCenter: parent.verticalCenter
              text: "LOCKED"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 0.8
            }
          }

          Repeater {
            model: root.targets

            Rectangle {
              id: targetChip
              required property var modelData
              readonly property bool isActive: modelData.active
              width: Math.min(Style.space(196), chipRow.implicitWidth + Style.space(14))
              height: Style.space(24)
              anchors.verticalCenter: parent.verticalCenter
              radius: 2
              color: isActive ? Util.alpha(Commons.Color.accent, 0.16) : Util.alpha(Commons.Color.background, 0.45)
              border.width: 1
              border.color: isActive ? Commons.Color.accent : Util.alpha(Commons.Color.accent, 0.32)

              Row {
                id: chipRow
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Style.space(5)
                spacing: Style.space(5)

                Rectangle {
                  width: Style.space(17)
                  height: width
                  radius: 2
                  anchors.verticalCenter: parent.verticalCenter
                  color: Util.alpha(Commons.Color.accent, 0.16)
                  border.width: 1
                  border.color: Util.alpha(Commons.Color.accent, 0.5)
                  Text {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: targetChip.modelData.letter
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                Column {
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  Text {
                    textFormat: Text.PlainText
                    width: Style.space(126)
                    text: String(targetChip.modelData.title || targetChip.modelData.app)
                    color: targetChip.isActive ? Commons.Color.popups.text : Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: targetChip.isActive
                    font.letterSpacing: 0.2
                    elide: Text.ElideRight
                  }

                  Row {
                    spacing: Style.space(3)
                    // Mini shield/armour/hull bars: memory / CPU / temperature.
                    Repeater {
                      model: [
                        { pct: root.shieldPct, color: root.shieldColor },
                        { pct: root.armorPct, color: root.armorColor },
                        { pct: root.hullPct, color: root.hullColor }
                      ]
                      Item {
                        required property var modelData
                        width: Style.space(34)
                        height: Style.space(3)
                        Rectangle {
                          anchors.fill: parent
                          radius: 1
                          color: Util.alpha(targetChip.isActive ? Commons.Color.popups.text : Commons.Color.muted, 0.18)
                        }
                        Rectangle {
                          width: Math.max(1, Math.round(parent.width * Math.max(0, Math.min(1, modelData.pct / 100))))
                          height: parent.height
                          radius: 1
                          color: modelData.color
                        }
                      }
                    }
                  }
                }
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.focusTarget(targetChip.modelData.address)
              }
            }
          }
        }
      }
    }
  }
}
