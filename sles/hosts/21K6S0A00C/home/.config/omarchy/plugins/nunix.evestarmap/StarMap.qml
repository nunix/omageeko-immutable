import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Metrics.js" as Metrics

// EVE Online star map for the desktop: each screen is a zone, its workspaces
// are orbit sub-zones, and applications/windows are stars. Hovering a star
// opens a compact resource card with per-app CPU/MEM and the ship-HUD bars
// (shield=MEM, armour=CPU, hull=TEMP) revived from the parked target strip.
Item {
  id: root

  property bool opened: false
  property var shell: null
  property var clients: []
  property var workspaces: []
  property var monitors: []
  property var psmap: ({})
  property bool loading: false
  property int dataVersion: 0
  property var hoverInfo: null

  // System HUD metrics for the hover card.
  property real cpuUsage: -1
  property var cpuPrev: null
  property real memPct: -1
  property string tempPath: ""
  property real cpuTemp: -1

  readonly property real shieldPct: root.memPct >= 0 ? Metrics.clampPercent(root.memPct) : 0
  readonly property real armorPct: root.cpuUsage >= 0 ? Metrics.clampPercent(root.cpuUsage) : 0
  readonly property real hullPct: root.cpuTemp > 0 ? Metrics.clampPercent((root.cpuTemp - 20) / 75 * 100) : 0
  readonly property color shieldColor: "#5fa8bc"
  readonly property color armorColor: "#d09050"
  readonly property color hullColor: root.hullPct >= 66 ? "#6aba90" : (root.hullPct >= 40 ? "#d09050" : "#c85555")

  readonly property string scriptPath: decodeURIComponent(String(Qt.resolvedUrl("snapshot.sh")).replace(/^file:\/\//, ""))
  readonly property int cardWidth: Math.min(Style.space(1220), panel.width - Style.space(56))
  readonly property int cardHeight: Math.min(Style.space(740), panel.height - Style.space(72))
  readonly property int cardPadding: Style.space(14)
  readonly property int hoverWidth: Style.space(256)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ------------------------------------------------------------ helpers
  function cleanClass(cls) {
    var c = String(cls || "")
    if (!c) return "app"
    var generic = ["www", "web", "mail", "com", "org", "net", "io", "app", "dev", "co", "uk", "de", "ch", "fr"]
    if (c.indexOf("brave-") === 0) {
      var rest = c.substring(6)
      if (rest === "browser" || rest === "") return "brave"
      if (rest.indexOf("mail.google") === 0) return "gmail"
      if (rest.indexOf("calendar.google") === 0) return "calendar"
      var host = rest.split("__")[0]
      var labels = host.split(".").filter(function(p) { return p && generic.indexOf(p) === -1 })
      return labels.length ? labels[0] : "brave"
    }
    if (c.indexOf("chrome-") === 0) {
      var cre = c.substring(7).split("__")[0].split(".").filter(function(p) { return p && generic.indexOf(p) === -1 })
      return cre.length ? cre[0] : "chrome"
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
    try {
      var entry = DesktopEntries.heuristicLookup(String(cls || ""))
      if (entry && entry.name) return String(entry.name)
    } catch (e) {}
    var c = root.cleanClass(cls)
    if (c === "brave") return "Brave"
    if (c === "gmail") return "Gmail"
    if (c === "whatsapp") return "WhatsApp"
    if (c === "linkedin") return "LinkedIn"
    return root.prettyName(c)
  }

  function appColorFor(cls) {
    var palette = [Commons.Color.accent, "#5fa8bc", "#d09050", "#6aba90", "#c85555", "#9d8cd6", "#e3c26b"]
    var s = String(cls || "app"), h = 0
    for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 997
    return palette[h % palette.length]
  }

  function fmtMem(rssKb) {
    var kb = Number(rssKb) || 0
    if (kb >= 1024 * 1024) return (kb / 1024 / 1024).toFixed(1) + "G"
    if (kb >= 1024) return Math.round(kb / 1024) + "M"
    return kb + "K"
  }

  function fmtCpu(v) {
    var n = Number(v) || 0
    return (n < 10 ? n.toFixed(1) : Math.round(n)) + "%"
  }

  function fmtPct(v) {
    if (!(v >= 0)) return "–"
    return Math.round(Math.max(0, Math.min(100, v))) + "%"
  }

  function fmtTemp(v) {
    if (!(v > 0)) return "–"
    return Math.round(v) + "°"
  }

  function usableClient(c) {
    return c && c.address && c.mapped !== false && !c.hidden && c.workspace && Number(c.workspace.id) > 0
  }

  // ------------------------------------------------------------- zones
  function buildZones() {
    var version = root.dataVersion
    var monitors = (root.monitors || []).slice()
    monitors.sort(function(a, b) {
      var dx = Number(a.x || 0) - Number(b.x || 0)
      if (dx !== 0) return dx
      return Number(a.y || 0) - Number(b.y || 0)
    })
    var out = []
    for (var mi = 0; mi < monitors.length; mi++) {
      var mon = monitors[mi]
      var mname = String(mon.name || "")
      var wsList = (root.workspaces || []).filter(function(w) {
        return w && String(w.monitor || "") === mname
      }).slice()
      wsList.sort(function(a, b) { return Number(a.id) - Number(b.id) })
      var activeWs = mon.activeWorkspace || null
      var activeId = activeWs ? Number(activeWs.id) : 0
      if (wsList.length === 0 && activeWs) {
        wsList.push({ id: activeId, name: String(activeWs.name || activeId), monitor: mname, windows: 0 })
      }
      // Ensure the active workspace appears even when Hyprland has not listed it yet.
      if (activeId && !wsList.some(function(w) { return Number(w.id) === activeId }))
        wsList.push({ id: activeId, name: String(activeWs.name || activeId), monitor: mname, windows: 0 })
      wsList.sort(function(a, b) { return Number(a.id) - Number(b.id) })

      var rings = []
      var stars = []
      var wsApps = 0
      var nWs = Math.max(1, wsList.length)
      for (var wi = 0; wi < wsList.length; wi++) {
        var ws = wsList[wi]
        var wsId = Number(ws.id)
        var ringR = nWs <= 1 ? 0.62 : (0.30 + wi * (0.54 / (nWs - 1)))
        var wsActive = wsId === activeId
        rings.push({
          id: wsId,
          label: String(ws.name || wsId),
          active: wsActive,
          r: ringR
        })
        var apps = (root.clients || []).filter(function(c) {
          return root.usableClient(c) && Number(c.workspace.id) === wsId
        })
        apps.sort(function(a, b) {
          return Number(a.focusHistoryID === undefined ? 9999 : a.focusHistoryID) -
                 Number(b.focusHistoryID === undefined ? 9999 : b.focusHistoryID)
        })
        wsApps += apps.length
        for (var ai = 0; ai < apps.length; ai++) {
          var c = apps[ai]
          var count = apps.length
          var angle = -Math.PI / 2 + (ai + 0.5) * (2 * Math.PI / count) + wi * 0.55
          var cls = c.class || c.initialClass || ""
          var p = root.psmap[String(c.pid)] || null
          var app = root.appNameFor(cls)
          stars.push({
            zone: mname,
            workspaceId: wsId,
            workspaceName: String(ws.name || wsId),
            address: String(c.address),
            title: String(c.title || app),
            app: app,
            letter: String(app || "?").substring(0, 1).toUpperCase(),
            pid: Number(c.pid || 0),
            cpu: p ? root.fmtCpu(p.cpu) : "–",
            mem: p ? root.fmtMem(p.rss) : "–",
            cpuValue: p ? Number(p.cpu) || 0 : 0,
            memValue: p ? Number(p.rss) || 0 : 0,
            color: root.appColorFor(cls),
            active: Number(c.focusHistoryID) === 0,
            angle: angle,
            ringR: ringR
          })
        }
      }
      var activeLabel = ""
      if (activeWs) {
        var aw = wsList.filter(function(w) { return Number(w.id) === activeId })[0]
        activeLabel = aw ? String(aw.name || aw.id) : String(activeId)
      }
      out.push({
        name: mname,
        label: strings.t("zone").arg(mname),
        width: Number(mon.width || 1920),
        height: Number(mon.height || 1080),
        focused: !!mon.focused,
        activeLabel: activeLabel,
        rings: rings,
        stars: stars,
        subzones: wsList.length,
        starCount: stars.length
      })
    }
    return out
  }

  readonly property var zones: {
    var v = root.dataVersion
    return root.buildZones()
  }

  readonly property int zoneCount: zones.length
  readonly property int subzoneCount: zones.reduce(function(sum, z) { return sum + z.subzones }, 0)
  readonly property int starCount: zones.reduce(function(sum, z) { return sum + z.starCount }, 0)

  // ---------------------------------------------------------- lifecycle
  function refresh() {
    root.loading = true
    if (!snapshotProc.running) snapshotProc.running = true
  }

  function applySnapshot(text) {
    try {
      var data = JSON.parse(String(text || "{}"))
      if (!data || !Array.isArray(data.clients)) return
      root.clients = data.clients
      root.workspaces = Array.isArray(data.workspaces) ? data.workspaces : []
      root.monitors = Array.isArray(data.monitors) ? data.monitors : []
      root.psmap = data.ps && typeof data.ps === "object" ? data.ps : ({})
      root.dataVersion++
    } catch (e) {
      console.warn("nunix.evestarmap: bad snapshot:", e)
    }
  }

  function open(payloadJson) {
    if (root.opened) return
    root.opened = true
    root.hoverInfo = null
    root.refresh()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    root.hoverInfo = null
  }

  function toggle(payloadJson) {
    if (root.opened) root.close()
    else root.open(payloadJson)
  }

  function showHover(target, point) {
    root.hoverInfo = { target: target, x: point.x, y: point.y }
  }

  function hideHover(address) {
    if (root.hoverInfo && root.hoverInfo.target && root.hoverInfo.target.address === address)
      root.hoverInfo = null
  }

  function focusWindow(target) {
    if (!target || !/^0x[0-9a-f]+$/i.test(String(target.address || ""))) return
    root.close()
    Hyprland.dispatch('hl.dsp.focus({ window = hl.get_window("address:' + target.address + '") })')
  }

  onOpenedChanged: if (!opened) hoverInfo = null

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.opened) return
      switch (event.name) {
      case "openwindow": case "closewindow": case "movewindowv2": case "createworkspace":
      case "destroyworkspace": case "workspacev2": case "activewindow": case "activewindowv2":
        refreshTimer.restart()
        break
      }
    }
  }

  Timer {
    id: refreshTimer
    interval: 180
    repeat: false
    onTriggered: if (root.opened) root.refresh()
  }

  Process {
    id: snapshotProc
    command: ["bash", root.scriptPath]
    stdout: StdioCollector {
      id: snapshotOut
      waitForEnd: true
    }
    onExited: function(exitCode) {
      root.loading = false
      if (exitCode === 0) root.applySnapshot(snapshotOut.text)
    }
  }

  ShellIpc {
    target: "nunix.evestarmap"
    function open(): string { root.open("{}"); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string {
      return JSON.stringify({
        opened: root.opened,
        zones: root.zoneCount,
        subzones: root.subzoneCount,
        stars: root.starCount,
        hover: root.hoverInfo && root.hoverInfo.target ? root.hoverInfo.target.title : ""
      })
    }
    function refresh(): string { root.refresh(); return "ok" }
  }

  Component.onCompleted: hwmonProc.running = true

  // ------------------------------------------------------------ metrics
  Timer {
    id: pollTimer
    interval: 1000
    running: root.opened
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

  // --------------------------------------------------------------- visuals
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "nunix-eve-starmap"

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.background, 0.44)
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.close()
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      anchors.centerIn: parent
      radius: Style.cornerRadius
      color: Util.alpha(Commons.Color.popups.background, 0.95)
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(1)))
      padding: root.cardPadding

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: root.opened
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true }
        }
      }

      ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: card.contentLeftInset
        anchors.rightMargin: card.contentRightInset
        anchors.topMargin: card.contentTopInset
        anchors.bottomMargin: card.contentBottomInset
        spacing: 0

        // Photon header.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(44)
          Layout.minimumHeight: Style.space(44)
          Layout.maximumHeight: Style.space(44)
          spacing: Style.space(10)

          Rectangle {
            Layout.preferredWidth: Style.space(4)
            Layout.preferredHeight: Style.space(24)
            color: Commons.Color.accent
            radius: 1
          }
          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
            font.letterSpacing: 1.2
          }
          Text {
            textFormat: Text.PlainText
            text: strings.t("subtitle")
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.letterSpacing: 0.8
          }
          Item { Layout.fillWidth: true }
          Text {
            textFormat: Text.PlainText
            text: strings.t("zones").arg(root.zoneCount) + "  ·  "
              + strings.t("subzones").arg(root.subzoneCount) + "  ·  "
              + strings.t("stars").arg(root.starCount)
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.letterSpacing: 0.5
          }
        }

        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: 1
          Layout.bottomMargin: Style.space(10)
          color: Util.alpha(Commons.Color.accent, 0.3)
        }

        // Star chart zones.
        Item {
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true

          RowLayout {
            anchors.fill: parent
            spacing: Style.space(10)

            Repeater {
              model: root.zones

              Rectangle {
                id: zonePanel
                required property var modelData

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: modelData.width
                Layout.minimumWidth: Style.space(160)
                radius: 2
                color: Util.alpha(Commons.Color.background, 0.52)
                border.width: 1
                border.color: modelData.focused
                  ? Util.alpha(Commons.Color.accent, 0.55)
                  : Util.alpha(Commons.Color.popups.border, 0.28)

                // Zone header.
                Item {
                  id: zoneHeader
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.margins: Style.space(9)
                  height: Style.space(34)

                  Column {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    spacing: Style.space(2)
                    Text {
                      textFormat: Text.PlainText
                      text: zonePanel.modelData.label
                      color: zonePanel.modelData.focused ? Commons.Color.accent : Commons.Color.popups.text
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      font.letterSpacing: 0.7
                    }
                    Text {
                      textFormat: Text.PlainText
                      visible: zonePanel.modelData.activeLabel !== ""
                      text: strings.t("active").arg(zonePanel.modelData.activeLabel)
                      color: Commons.Color.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.letterSpacing: 0.4
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    anchors.right: parent.right
                    anchors.top: parent.top
                    text: strings.t("subzonesCount").arg(zonePanel.modelData.subzones)
                    color: Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.letterSpacing: 0.4
                  }
                }

                // Star field: background stars, workspace rings, app dots.
                Item {
                  id: starField
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: zoneHeader.bottom
                  anchors.bottom: parent.bottom
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  anchors.bottomMargin: Style.space(8)
                  clip: true

                  readonly property real cx: width / 2
                  readonly property real cy: height / 2
                  readonly property real maxR: Math.min(width, height) * 0.40

                  // Faint background star field (deterministic).
                  Repeater {
                    model: 26
                    Rectangle {
                      required property int index
                      width: (index % 5 === 0) ? 2 : 1
                      height: width
                      radius: width / 2
                      color: Commons.Color.popups.text
                      opacity: 0.10 + ((index * 7) % 5) * 0.035
                      x: ((index * 37 + 11) % 97) / 100 * starField.width
                      y: ((index * 53 + 17) % 97) / 100 * starField.height
                    }
                  }

                  // Central zone marker.
                  Rectangle {
                    width: 8; height: width; radius: width / 2
                    anchors.centerIn: parent
                    color: Util.alpha(Commons.Color.accent, 0.75)
                  }
                  Rectangle {
                    width: 24; height: width; radius: width / 2
                    anchors.centerIn: parent
                    color: "transparent"
                    border.width: 1
                    border.color: Util.alpha(Commons.Color.accent, 0.35)
                  }

                  // Orbit rings for workspaces (sub-zones).
                  Repeater {
                    model: zonePanel.modelData.rings

                    Rectangle {
                      required property var modelData
                      readonly property real r: starField.maxR * modelData.r
                      width: r * 2
                      height: r * 2
                      radius: r
                      x: starField.cx - r
                      y: starField.cy - r
                      color: "transparent"
                      border.width: modelData.active ? 1.5 : 1
                      border.color: modelData.active
                        ? Util.alpha(Commons.Color.accent, 0.62)
                        : Util.alpha(Commons.Color.accent, 0.20)
                    }
                  }

                  // Workspace labels near orbit tops.
                  Repeater {
                    model: zonePanel.modelData.rings
                    Text {
                      required property var modelData
                      readonly property real r: starField.maxR * modelData.r
                      textFormat: Text.PlainText
                      text: modelData.label
                      color: modelData.active ? Commons.Color.accent : Util.alpha(Commons.Color.muted, 0.75)
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      x: starField.cx - implicitWidth / 2
                      y: starField.cy - r - implicitHeight - 2
                    }
                  }

                  // Application stars/dots.
                  Repeater {
                    model: zonePanel.modelData.stars

                    Item {
                      id: starItem
                      required property var modelData
                      readonly property real orbit: starField.maxR * modelData.ringR
                      width: 20
                      height: 20
                      x: starField.cx + Math.cos(modelData.angle) * orbit - width / 2
                      y: starField.cy + Math.sin(modelData.angle) * orbit - height / 2
                      z: 10

                      Rectangle {
                        anchors.centerIn: parent
                        width: starItem.modelData.active ? 20 : 13
                        height: width
                        radius: width / 2
                        color: Util.alpha(starItem.modelData.color, starItem.modelData.active ? 0.22 : 0.12)
                      }
                      Rectangle {
                        anchors.centerIn: parent
                        width: starItem.modelData.active ? 8 : 5
                        height: width
                        radius: width / 2
                        color: starItem.modelData.color
                        border.width: starItem.modelData.active ? 1 : 0
                        border.color: Commons.Color.popups.text
                      }

                      MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.showHover(starItem.modelData, mapToItem(card, width / 2, height / 2))
                        onExited: root.hideHover(starItem.modelData.address)
                        onClicked: root.focusWindow(starItem.modelData)
                      }
                    }
                  }
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            visible: root.zones.length === 0
            text: root.loading ? strings.t("scanning") : strings.t("empty")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }

        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(26)
          Layout.topMargin: Style.space(6)
          spacing: Style.space(8)
          Text {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            text: strings.t("hint")
            color: Util.alpha(Commons.Color.muted, 0.85)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
          }
        }
      }

      // Hover resource card (compact ship-HUD style).
      BorderSurface {
        id: hoverCard
        visible: root.hoverInfo !== null
        z: 200
        width: root.hoverWidth
        height: hoverColumn.implicitHeight + Style.space(20)
        x: root.hoverInfo ? Math.max(Style.space(8), Math.min(card.width - width - Style.space(8), root.hoverInfo.x + Style.space(14))) : 0
        y: root.hoverInfo ? Math.max(Style.space(8), Math.min(card.height - height - Style.space(8), root.hoverInfo.y + Style.space(14))) : 0
        radius: 2
        color: Util.alpha(Commons.Color.background, 0.96)
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.accent, Math.max(1, Style.space(1)))
        padding: Style.space(10)

        Column {
          id: hoverColumn
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.leftMargin: hoverCard.contentLeftInset
          anchors.rightMargin: hoverCard.contentRightInset
          anchors.topMargin: hoverCard.contentTopInset
          spacing: Style.space(5)

          Row {
            width: parent.width
            spacing: Style.space(7)
            Rectangle {
              width: Style.space(22); height: width; radius: 2
              color: hoverCard.visible && root.hoverInfo && root.hoverInfo.target
                ? Util.alpha(root.hoverInfo.target.color, 0.20) : Util.alpha(Commons.Color.accent, 0.15)
              border.width: 1
              border.color: hoverCard.visible && root.hoverInfo && root.hoverInfo.target
                ? root.hoverInfo.target.color : Commons.Color.accent
              Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: hoverCard.visible && root.hoverInfo && root.hoverInfo.target ? root.hoverInfo.target.letter : ""
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
            Column {
              width: parent.width - Style.space(29)
              spacing: Style.space(1)
              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: hoverCard.visible && root.hoverInfo && root.hoverInfo.target ? root.hoverInfo.target.app : ""
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideRight
              }
              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: hoverCard.visible && root.hoverInfo && root.hoverInfo.target ? root.hoverInfo.target.title : ""
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                elide: Text.ElideRight
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: hoverCard.visible && root.hoverInfo && root.hoverInfo.target
              ? (root.hoverInfo.target.zone + " · WS " + root.hoverInfo.target.workspaceName)
              : ""
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: hoverCard.visible && root.hoverInfo && root.hoverInfo.target
              ? (strings.t("appCpu").arg(root.hoverInfo.target.cpu) + "  ·  "
                 + strings.t("appMem").arg(root.hoverInfo.target.mem))
              : ""
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Rectangle {
            width: parent.width
            height: 1
            color: Util.alpha(Commons.Color.accent, 0.28)
          }

          // Ship HUD resource bars: shield=MEM, armour=CPU, hull=TEMP.
          Repeater {
            model: [
              { key: "mem", label: strings.t("mem"), pct: root.shieldPct, color: root.shieldColor, value: root.fmtPct(root.memPct) },
              { key: "cpu", label: strings.t("cpu"), pct: root.armorPct, color: root.armorColor, value: root.fmtPct(root.cpuUsage) },
              { key: "temp", label: strings.t("temp"), pct: root.hullPct, color: root.hullColor, value: root.fmtTemp(root.cpuTemp) }
            ]

            Item {
              required property var modelData
              width: parent.width
              height: Style.space(14)

              Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(36)
                text: modelData.label
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
              Item {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(40)
                anchors.right: valueText.left
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(4)
                Rectangle {
                  anchors.fill: parent
                  radius: 1
                  color: Util.alpha(Commons.Color.popups.text, 0.14)
                }
                Rectangle {
                  width: Math.max(1, Math.round(parent.width * Math.max(0, Math.min(1, modelData.pct / 100))))
                  height: parent.height
                  radius: 1
                  color: modelData.color
                }
              }
              Text {
                id: valueText
                textFormat: Text.PlainText
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(34)
                horizontalAlignment: Text.AlignRight
                text: modelData.value
                color: modelData.color
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }
    }
  }
}
