import QtQuick
import QtQuick.Controls
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// System resource monitor. One compact text label in the bar — the key
// metrics as glyphs plus numbers — and a popup pane with the full picture:
// sparklines, meters, and toggles that choose which metrics the bar shows.
//
// All readings come straight from /proc and /sys; no helpers, no packages.
Panel {
  id: root
  moduleName: "nunix.sysmon"
  ipcTarget: "nunix.sysmon"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Bar toggles (persisted in this widget's shell.json entry) ----
  readonly property bool showCpu: setting("showCpu", true)
  readonly property bool showMem: setting("showMem", true)
  readonly property bool showNet: setting("showNet", false)
  readonly property bool showTemp: setting("showTemp", false)
  readonly property bool showDisk: setting("showDisk", false)
  readonly property bool showBatt: setting("showBatt", false)

  function setShow(key, val) {
    var entry = { id: root.moduleName }
    for (var k in root.settings) if (k !== "id") entry[k] = root.settings[k]
    entry[key] = val
    // Applied locally first so the bar label changes on the click itself;
    // the shell.json write comes back through the bar as the same value.
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  // ---- Live readings ----
  property real cpuUsage: -1          // percent, -1 until two samples exist
  property var cpuPrev: null
  property var cpuHist: []            // last 60 CPU percentages

  property real memPct: -1
  property real memUsedB: 0
  property real memTotalB: 0
  property real swapPct: -1

  property real downRate: -1          // bytes/s, -1 until two samples
  property real upRate: -1
  property var netDownHist: []
  property var netUpHist: []
  property string primaryIface: ""
  property var prevNet: ({})          // iface → {rx, tx}
  property real prevNetTime: 0

  property real diskPct: -1
  property real diskUsedB: 0
  property real diskTotalB: 0
  property string diskDevice: ""
  property real diskReadRate: -1
  property real diskWriteRate: -1
  property var diskPrev: null

  property string cpuTempPath: ""
  property string gpuTempPath: ""
  property string nvmeTempPath: ""
  property real cpuTemp: -1
  property real gpuTemp: -1
  property real nvmeTemp: -1

  property string battDir: ""
  property real battPct: -1
  property bool battCharging: false
  property bool battFull: false

  property real load1: -1
  property real uptimeSecs: 0
  property string hostname: ""

  readonly property var temps: {
    var list = []
    if (root.cpuTempPath !== "" && root.cpuTemp > 0) list.push({ label: strings.t("sysmon.tempCpu"), value: root.cpuTemp })
    if (root.gpuTempPath !== "" && root.gpuTemp > 0) list.push({ label: strings.t("sysmon.tempGpu"), value: root.gpuTemp })
    if (root.nvmeTempPath !== "" && root.nvmeTemp > 0) list.push({ label: strings.t("sysmon.tempNvme"), value: root.nvmeTemp })
    return list
  }

  readonly property bool critical:
    cpuUsage >= 90 || memPct >= 90 || (diskPct >= 95) ||
    (cpuTemp > 0 && cpuTemp >= 90) ||
    (battPct >= 0 && battPct <= 15 && !battCharging)

  // ---- Formatting ----
  function fmtPct(v) { return Commons.I18n.formatNumber(Math.round(v)) + "%" }
  function fmtTemp(v) { return Commons.I18n.formatNumber(Math.round(v)) + "°" }
  function fmtRate(b) {
    var s = Model.splitBytes(b)
    return Commons.I18n.formatNumber(s[0], s[0] < 10 ? 1 : 0) + s[1]
  }
  function fmtSize(b) {
    var s = Model.splitBytes(b)
    return Commons.I18n.formatNumber(s[0], s[0] < 10 ? 1 : 0) + " " + s[1] + "B"
  }

  function pushHist(hist, v) {
    var h = hist.slice()
    h.push(Math.max(0, Math.min(100, v)))
    if (h.length > 60) h = h.slice(h.length - 60)
    return h
  }

  // ---- Bar label ----
  readonly property string cpuGlyph: "󰻠"
  readonly property string memGlyph: "󰍛"
  readonly property string netDownGlyph: "↓"
  readonly property string netUpGlyph: "↑"
  readonly property string tempGlyph: "󰔐"
  readonly property string diskGlyph: "󰋊"

  function battGlyphFor(pct, charging) {
    if (charging) return "󰂄"
    if (pct < 0) return "󰁹"
    if (pct <= 10) return "󰁺"
    if (pct <= 25) return "󰁼"
    if (pct <= 50) return "󰁾"
    if (pct <= 75) return "󰁿"
    return "󰁹"
  }

  readonly property string barLabel: {
    var p = []
    if (showCpu) p.push(cpuUsage >= 0 ? cpuGlyph + " " + fmtPct(cpuUsage) : cpuGlyph)
    if (showMem) p.push(memPct >= 0 ? memGlyph + " " + fmtPct(memPct) : memGlyph)
    if (showNet) {
      if (downRate >= 0) p.push(netDownGlyph + fmtRate(downRate) + " " + netUpGlyph + fmtRate(upRate))
      else p.push(netDownGlyph + "– " + netUpGlyph + "–")
    }
    if (showTemp && cpuTemp > 0) p.push(tempGlyph + " " + fmtTemp(cpuTemp))
    if (showDisk && diskPct >= 0) p.push(diskGlyph + " " + fmtPct(diskPct))
    if (showBatt && battPct >= 0) p.push(battGlyphFor(battPct, battCharging) + " " + fmtPct(battPct))
    return p.join("   ")
  }

  readonly property string barTooltip: {
    var p = []
    if (cpuUsage >= 0) p.push("CPU " + fmtPct(cpuUsage))
    if (memPct >= 0) p.push(strings.t("sysmon.memory") + " " + fmtPct(memPct))
    if (downRate >= 0) p.push(netDownGlyph + " " + fmtRate(downRate) + "B/s " + netUpGlyph + " " + fmtRate(upRate) + "B/s")
    if (cpuTemp > 0) p.push(fmtTemp(cpuTemp))
    if (diskPct >= 0) p.push(strings.t("sysmon.disk") + " " + fmtPct(diskPct))
    if (battPct >= 0) p.push(strings.t("sysmon.battery") + " " + fmtPct(battPct))
    return p.length > 0 ? p.join(" · ") : strings.t("sysmon.title")
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // ---- Polling ----
  Timer {
    interval: 2000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      statFile.reload()
      memFile.reload()
      netFile.reload()
      loadFile.reload()
      uptimeFile.reload()
      if (root.diskDevice !== "") diskstatsFile.reload()
      if (root.cpuTempPath !== "") cpuTempFile.reload()
      if (root.gpuTempPath !== "") gpuTempFile.reload()
      if (root.nvmeTempPath !== "") nvmeTempFile.reload()
      if (root.battDir !== "") { battCapFile.reload(); battStatusFile.reload() }
    }
  }

  Timer {
    interval: 30000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!dfProc.running) dfProc.running = true
  }

  FileView {
    id: statFile
    path: "/proc/stat"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var next = Model.parseCpuLine(text())
      if (!next) return
      var pct = Model.cpuUsage(root.cpuPrev, next)
      root.cpuPrev = next
      if (pct >= 0) {
        root.cpuUsage = pct
        root.cpuHist = root.pushHist(root.cpuHist, pct)
      }
    }
  }

  FileView {
    id: memFile
    path: "/proc/meminfo"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var m = Model.parseMemInfo(text())
      if (m.totalKB <= 0) return
      root.memTotalB = m.totalKB * 1024
      root.memUsedB = (m.totalKB - m.availKB) * 1024
      root.memPct = (m.totalKB - m.availKB) / m.totalKB * 100
      root.swapPct = m.swapTotalKB > 0 ? (m.swapTotalKB - m.swapFreeKB) / m.swapTotalKB * 100 : -1
    }
  }

  FileView {
    id: netFile
    path: "/proc/net/dev"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var ifaces = Model.parseNetDev(text())
      if (ifaces.length === 0) return
      var now = Date.now()
      var dt = root.prevNetTime > 0 ? (now - root.prevNetTime) / 1000 : 0
      var totalRx = 0, totalTx = 0, best = "", bestDelta = 0
      var cur = {}
      for (var i = 0; i < ifaces.length; i++) {
        var it = ifaces[i]
        cur[it.name] = { rx: it.rx, tx: it.tx }
        totalRx += it.rx
        totalTx += it.tx
        var prev = root.prevNet[it.name]
        if (prev && dt > 0.5) {
          var d = (it.rx - prev.rx) + (it.tx - prev.tx)
          if (d > bestDelta) { bestDelta = d; best = it.name }
        }
      }
      if (root.prevNetTime > 0 && dt > 0.5) {
        var prevAll = { rx: 0, tx: 0 }
        for (var name in root.prevNet) { prevAll.rx += root.prevNet[name].rx; prevAll.tx += root.prevNet[name].tx }
        var drx = Math.max(0, (totalRx - prevAll.rx) / dt)
        var dtx = Math.max(0, (totalTx - prevAll.tx) / dt)
        root.downRate = drx
        root.upRate = dtx
        root.netDownHist = root.pushHist(root.netDownHist, Math.min(100, drx))
        root.netUpHist = root.pushHist(root.netUpHist, Math.min(100, dtx))
      }
      if (best !== "") root.primaryIface = best
      root.prevNet = cur
      root.prevNetTime = now
    }
  }

  FileView {
    id: loadFile
    path: "/proc/loadavg"
    watchChanges: false
    printErrors: false
    onLoaded: { root.load1 = Model.parseLoadavg(text())[0] }
  }

  FileView {
    id: uptimeFile
    path: "/proc/uptime"
    watchChanges: false
    printErrors: false
    onLoaded: { root.uptimeSecs = Model.parseUptime(text()) }
  }

  FileView {
    id: diskstatsFile
    path: "/proc/diskstats"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var next = Model.parseDiskstats(text(), root.diskDevice)
      if (!next) return
      if (root.diskPrev) {
        var dt = 2
        root.diskReadRate = Math.max(0, (next.read - root.diskPrev.read) / dt)
        root.diskWriteRate = Math.max(0, (next.written - root.diskPrev.written) / dt)
      }
      root.diskPrev = next
    }
  }

  FileView {
    id: cpuTempFile
    path: root.cpuTempPath !== "" ? root.cpuTempPath : "/dev/null"
    watchChanges: false
    printErrors: false
    onLoaded: { var v = Number(text().trim()) / 1000; if (v > 0) root.cpuTemp = v }
  }

  FileView {
    id: gpuTempFile
    path: root.gpuTempPath !== "" ? root.gpuTempPath : "/dev/null"
    watchChanges: false
    printErrors: false
    onLoaded: { var v = Number(text().trim()) / 1000; if (v > 0) root.gpuTemp = v }
  }

  FileView {
    id: nvmeTempFile
    path: root.nvmeTempPath !== "" ? root.nvmeTempPath : "/dev/null"
    watchChanges: false
    printErrors: false
    onLoaded: { var v = Number(text().trim()) / 1000; if (v > 0) root.nvmeTemp = v }
  }

  FileView {
    id: battCapFile
    path: root.battDir !== "" ? root.battDir + "/capacity" : "/dev/null"
    watchChanges: false
    printErrors: false
    onLoaded: { var v = Number(text().trim()); if (isFinite(v) && v >= 0 && v <= 100) root.battPct = v }
  }

  FileView {
    id: battStatusFile
    path: root.battDir !== "" ? root.battDir + "/status" : "/dev/null"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var s = String(text()).trim().toLowerCase()
      root.battCharging = s === "charging" || s === "fully charged"
      root.battFull = s === "full" || s === "fully charged"
    }
  }

  // Root filesystem usage. Runs every 30s — enough for a number that moves
  // in gigabytes, cheap enough to never think about.
  Process {
    id: dfProc
    command: ["df", "-P", "-k", "/"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var d = Model.parseDf(text)
        if (!d) return
        root.diskPct = d.pct
        root.diskUsedB = d.used
        root.diskTotalB = d.total
        var name = Model.diskNameFor(d.device)
        if (name !== root.diskDevice) {
          root.diskDevice = name
          root.diskPrev = null
          diskstatsFile.reload()
        }
      }
    }
  }

  // One-time hardware discovery: sensor files by chip name, battery dir.
  // hwmon indices move between boots; names do not.
  Process {
    id: hwmonProc
    property bool resolveBattery: false
    command: ["bash", "-c",
      "for h in /sys/class/hwmon/hwmon*; do " +
        "n=$(cat \"$h/name\" 2>/dev/null); t=$(ls \"$h\"/temp*_input 2>/dev/null | head -n1); " +
        "if [ -n \"$n\" ] && [ -n \"$t\" ]; then echo \"$n=$t\"; fi; done; " +
      "echo '---BAT---'; ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var map = {}
        var batt = ""
        var parts = String(text).split("---BAT---")
        map = Model.parseHwmon(parts[0] || "")
        batt = String(parts[1] || "").trim()
        root.cpuTempPath = map["k10temp"] || map["cpu_thermal"] || map["x86_pkg_temp"] || map["coretemp"] || ""
        root.gpuTempPath = map["amdgpu"] || map["radeon"] || map["nouveau"] || map["i915"] || ""
        root.nvmeTempPath = map["nvme"] || ""
        if (batt !== "") root.battDir = batt
        // Pull the first readings in without waiting a full tick.
        cpuTempFile.reload(); nvmeTempFile.reload()
        if (root.gpuTempPath !== "") gpuTempFile.reload()
        if (root.battDir !== "") { battCapFile.reload(); battStatusFile.reload() }
      }
    }
  }

  Process {
    id: hostnameProc
    command: ["cat", "/etc/hostname"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.hostname = String(text).trim()
    }
  }

  Component.onCompleted: {
    hwmonProc.running = true
    hostnameProc.running = true
  }

  // ---- Bar position (left / middle / right) ----
  // Read from the bar's live layout snapshot, so a move made from anywhere
  // (picker here, future omarchy bar tooling) is reflected back.
  readonly property string barSection: {
    var lay = root.bar && root.bar.layoutConfig ? root.bar.layoutConfig : null
    var order = ["left", "centerBegin", "center", "centerEnd", "right"]
    if (lay) {
      for (var i = 0; i < order.length; i++) {
        var arr = lay[order[i]] || []
        for (var j = 0; j < arr.length; j++)
          if (arr[j] && String(arr[j].id) === root.moduleName) return order[i]
      }
    }
    return "right"
  }

  readonly property string positionChoice:
    barSection === "left" ? "left" : barSection === "right" ? "right" : "middle"

  // A bar-widget plugin may not rewrite the bar config in-process (the shell
  // reserves that for "bar"-kind plugins), so the move goes through a small
  // script that relocates this entry in shell.json; the hot reload applies it.
  readonly property string positionScript:
    "import json, os, sys\n" +
    "p = os.path.expanduser('~/.config/omarchy/shell.json')\n" +
    "with open(p) as f: cfg = json.load(f)\n" +
    "wid, dest = 'nunix.sysmon', sys.argv[1]\n" +
    "order = ['left', 'centerBegin', 'center', 'centerEnd', 'right']\n" +
    "lay = cfg.setdefault('bar', {}).setdefault('layout', {})\n" +
    "entry = None\n" +
    "for s in order:\n" +
    "    arr = lay.get(s) or []\n" +
    "    done = False\n" +
    "    for i, e in enumerate(arr):\n" +
    "        if isinstance(e, dict) and e.get('id') == wid:\n" +
    "            entry = arr.pop(i); done = True; break\n" +
    "    if done: break\n" +
    "if entry is None: entry = {'id': wid}\n" +
    "if dest == 'left': lay.setdefault('left', []).append(entry)\n" +
    "elif dest == 'right': lay.setdefault('right', []).insert(0, entry)\n" +
    "else: lay.setdefault('centerEnd', []).insert(0, entry)\n" +
    "with open(p, 'w') as f: json.dump(cfg, f, indent=2); f.write('\\n')\n"

  function moveBarPosition(choice) {
    var section = choice === "left" ? "left" : choice === "right" ? "right" : "centerEnd"
    if (section === root.barSection || positionProc.running) return
    positionProc.command = ["python3", "-c", root.positionScript, section]
    positionProc.running = true
  }

  Process {
    id: positionProc
    stdout: StdioCollector { waitForEnd: true }
  }

  // ---- Bar widget ----
  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.bar && root.bar.vertical ? root.cpuGlyph : root.barLabel
    active: root.critical
    tooltipText: root.barTooltip
    // A metric readout is text to read, not a button to press: a click
    // opens the pane, and that is the feedback.
    pressFeedbackButtons: Qt.NoButton

    onPressed: function(b) {
      if (b === Qt.RightButton || b === Qt.MiddleButton) return
      root.toggle()
    }
  }

  // ---- Pane ----
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(300))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(520))

    content: PanelKeyCatcher {
      id: keyCatcher
      implicitHeight: panelColumn.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff

        Column {
          id: panelColumn
          width: scrollArea.availableWidth
          spacing: Style.space(10)

          // ---- Hero ----
          Item {
            width: parent.width
            implicitHeight: heroTitle.implicitHeight + heroCaption.implicitHeight + Style.space(2)

            Column {
              anchors.left: parent.left
              anchors.right: parent.right
              spacing: Style.space(2)

              Text {
                id: heroTitle
                textFormat: Text.PlainText
                text: strings.t("sysmon.title")
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
              }

              Text {
                id: heroCaption
                textFormat: Text.PlainText
                text: {
                  var p = []
                  if (root.hostname !== "") p.push(root.hostname)
                  var up = Model.fmtUptime(root.uptimeSecs)
                  if (up !== "") p.push(strings.t("sysmon.up") + " " + up)
                  return p.join(" · ")
                }
                color: Qt.darker(root.bar.foreground, 1.4)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
              }
            }
          }

          PanelSeparator { foreground: root.bar.foreground }

          // ---- Bar icons: toggles choose what the top bar shows ----
          Column {
            width: parent.width
            spacing: Style.space(4)

            PanelSectionHeader {
              text: strings.t("sysmon.bar")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t("sysmon.barHint")
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              PosOption {
                label: strings.t("sysmon.left")
                active: root.positionChoice === "left"
                width: (parent.width - 2 * Style.space(6)) / 3
                height: Style.space(26)
                onChosen: root.moveBarPosition("left")
              }

              PosOption {
                label: strings.t("sysmon.middle")
                active: root.positionChoice === "middle"
                width: (parent.width - 2 * Style.space(6)) / 3
                height: Style.space(26)
                onChosen: root.moveBarPosition("middle")
              }

              PosOption {
                label: strings.t("sysmon.right")
                active: root.positionChoice === "right"
                width: (parent.width - 2 * Style.space(6)) / 3
                height: Style.space(26)
                onChosen: root.moveBarPosition("right")
              }
            }

            Grid {
              id: tileGrid
              width: parent.width
              columns: 3
              spacing: Style.space(6)

              MiniTile {
                width: (tileGrid.width - 2 * Style.space(6)) / 3
                height: Style.space(46)
                label: strings.t("sysmon.cpu")
                value: root.cpuUsage >= 0 ? root.fmtPct(root.cpuUsage) : "–"
                checked: root.showCpu
                onFlipped: root.setShow("showCpu", !root.showCpu)
              }

              MiniTile {
                width: (tileGrid.width - 2 * Style.space(6)) / 3
                height: Style.space(46)
                label: strings.t("sysmon.memory")
                value: root.memPct >= 0 ? root.fmtPct(root.memPct) : "–"
                checked: root.showMem
                onFlipped: root.setShow("showMem", !root.showMem)
              }

              MiniTile {
                width: (tileGrid.width - 2 * Style.space(6)) / 3
                height: Style.space(46)
                label: strings.t("sysmon.network")
                value: root.downRate >= 0 ? root.fmtRate(root.downRate) + "/s" : "–"
                checked: root.showNet
                onFlipped: root.setShow("showNet", !root.showNet)
              }

              MiniTile {
                width: (tileGrid.width - 2 * Style.space(6)) / 3
                height: Style.space(46)
                label: strings.t("sysmon.temperature")
                value: root.cpuTemp > 0 ? root.fmtTemp(root.cpuTemp) : "–"
                checked: root.showTemp
                onFlipped: root.setShow("showTemp", !root.showTemp)
              }

              MiniTile {
                width: (tileGrid.width - 2 * Style.space(6)) / 3
                height: Style.space(46)
                label: strings.t("sysmon.disk")
                value: root.diskPct >= 0 ? root.fmtPct(root.diskPct) : "–"
                checked: root.showDisk
                onFlipped: root.setShow("showDisk", !root.showDisk)
              }

              MiniTile {
                width: (tileGrid.width - 2 * Style.space(6)) / 3
                height: Style.space(46)
                label: strings.t("sysmon.battery")
                value: root.battPct >= 0 ? root.fmtPct(root.battPct) : "–"
                checked: root.showBatt
                onFlipped: root.setShow("showBatt", !root.showBatt)
              }
            }
          }

          // ---- CPU ----
          Column {
            width: parent.width
            spacing: Style.space(8)

            Item {
              width: parent.width
              implicitHeight: cpuHeader.implicitHeight

              PanelSectionHeader {
                id: cpuHeader
                text: strings.t("sysmon.cpu")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                textFormat: Text.PlainText
                text: root.cpuUsage >= 0 ? root.fmtPct(root.cpuUsage) : "–"
                color: root.cpuUsage >= 90 ? Commons.Color.urgent : root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Sparkline { samples: root.cpuHist; height: Style.space(34) }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.load1 >= 0
                ? strings.t("sysmon.load") + " " + Commons.I18n.formatNumber(root.load1, 2)
                : " "
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // ---- Memory ----
          Column {
            width: parent.width
            spacing: Style.space(8)
            visible: root.memTotalB > 0

            Item {
              width: parent.width
              implicitHeight: memHeader.implicitHeight

              PanelSectionHeader {
                id: memHeader
                text: strings.t("sysmon.memory")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                textFormat: Text.PlainText
                text: root.memPct >= 0 ? root.fmtPct(root.memPct) : "–"
                color: root.memPct >= 90 ? Commons.Color.urgent : root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Meter { frac: root.memPct >= 0 ? root.memPct / 100 : 0; warn: root.memPct >= 90 }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.memTotalB > 0
                ? root.fmtSize(root.memUsedB) + " / " + root.fmtSize(root.memTotalB)
                  + (root.swapPct >= 0 ? " · " + strings.t("sysmon.swap") + " " + root.fmtPct(root.swapPct) : "")
                : " "
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // ---- Disk ----
          Column {
            width: parent.width
            spacing: Style.space(8)
            visible: root.diskPct >= 0

            Item {
              width: parent.width
              implicitHeight: diskHeader.implicitHeight

              PanelSectionHeader {
                id: diskHeader
                text: strings.t("sysmon.disk") + " /"
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                textFormat: Text.PlainText
                text: root.diskPct >= 0 ? root.fmtPct(root.diskPct) : "–"
                color: root.diskPct >= 95 ? Commons.Color.urgent : root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Meter { frac: root.diskPct >= 0 ? root.diskPct / 100 : 0; warn: root.diskPct >= 95 }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: {
                var p = []
                if (root.diskTotalB > 0) p.push(root.fmtSize(root.diskUsedB) + " / " + root.fmtSize(root.diskTotalB))
                if (root.diskReadRate >= 0)
                  p.push(strings.t("sysmon.read") + " " + root.fmtRate(root.diskReadRate) + "B/s · " +
                         strings.t("sysmon.write") + " " + root.fmtRate(root.diskWriteRate) + "B/s")
                return p.length > 0 ? p.join(" · ") : " "
              }
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // ---- Network ----
          Column {
            width: parent.width
            spacing: Style.space(8)
            visible: root.downRate >= 0 || root.primaryIface !== ""

            Item {
              width: parent.width
              implicitHeight: netHeader.implicitHeight

              PanelSectionHeader {
                id: netHeader
                text: strings.t("sysmon.network")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                textFormat: Text.PlainText
                text: root.primaryIface
                color: Qt.darker(root.bar.foreground, 1.4)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: root.netDownGlyph
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                width: Style.space(14)
                anchors.verticalCenter: parent.verticalCenter
              }

              Sparkline {
                samples: root.netDownHist
                height: Style.space(18)
                width: parent.width - Style.space(14) - Style.space(8) - downText.width - Style.space(8)
              }

              Text {
                id: downText
                textFormat: Text.PlainText
                text: root.downRate >= 0 ? root.fmtRate(root.downRate) + "B/s" : "–"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: root.netUpGlyph
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                width: Style.space(14)
                anchors.verticalCenter: parent.verticalCenter
              }

              Sparkline {
                samples: root.netUpHist
                height: Style.space(18)
                width: parent.width - Style.space(14) - Style.space(8) - upText.width - Style.space(8)
              }

              Text {
                id: upText
                textFormat: Text.PlainText
                text: root.upRate >= 0 ? root.fmtRate(root.upRate) + "B/s" : "–"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }

          // ---- Temperature ----
          Column {
            width: parent.width
            spacing: Style.space(8)
            visible: root.temps.length > 0

            PanelSectionHeader {
              text: strings.t("sysmon.temperature")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            Repeater {
              model: root.temps

              delegate: Item {
                required property var modelData
                width: panelColumn.width
                implicitHeight: Style.space(16)

                Text {
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: Qt.darker(root.bar.foreground, 1.4)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                Meter {
                  frac: Math.max(0, Math.min(1, (modelData.value - 30) / 60))
                  warn: modelData.value >= 90
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(64)
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(48)
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  textFormat: Text.PlainText
                  text: root.fmtTemp(modelData.value)
                  color: modelData.value >= 90 ? Commons.Color.urgent : root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
            }
          }

          // ---- Battery ----
          Column {
            width: parent.width
            spacing: Style.space(8)
            visible: root.battPct >= 0

            Item {
              width: parent.width
              implicitHeight: battHeader.implicitHeight

              PanelSectionHeader {
                id: battHeader
                text: strings.t("sysmon.battery")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                textFormat: Text.PlainText
                text: root.fmtPct(root.battPct)
                color: (root.battPct <= 15 && !root.battCharging) ? Commons.Color.urgent : root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Meter { frac: root.battPct >= 0 ? root.battPct / 100 : 0; warn: root.battPct <= 15 && !root.battCharging }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.battFull ? strings.t("sysmon.full")
                : (root.battCharging ? strings.t("sysmon.charging") : strings.t("sysmon.discharging"))
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

        }
      }
    }
  }

  // ---- Reusable inline components ----

  // Slim meter: track + fill, theme-colored, urgent when a value is in the
  // danger band. The same shape the audio panel uses for input level.
  component Meter: Rectangle {
    id: meterRoot
    property real frac: 0
    property bool warn: false
    color: Util.alpha(root.bar.foreground, 0.15)
    radius: height / 2
    implicitHeight: Style.space(6)

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: parent.width * Math.max(0, Math.min(1, meterRoot.frac))
      color: meterRoot.warn ? Commons.Color.urgent : root.bar.foreground
      radius: parent.radius
      Behavior on width { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
    }
  }

  // Sixty-column history strip. Samples are 0–100; missing samples sit at a
  // low baseline so the strip fills left to right as data arrives.
  component Sparkline: Item {
    id: sparkRoot
    property var samples: []

    Row {
      id: sparkRow
      anchors.fill: parent
      spacing: 1

      Repeater {
        model: 60

        Rectangle {
          required property int index
          readonly property real v: sparkRoot.samples[index] !== undefined ? sparkRoot.samples[index] : -1
          readonly property real frac: v >= 0 ? Math.max(0.06, Math.min(1, v / 100)) : 0.06
          width: (sparkRow.width - (60 - 1) * sparkRow.spacing) / 60
          height: parent.height * frac
          anchors.bottom: parent.bottom
          color: root.bar.foreground
          opacity: v >= 0 ? 0.85 : 0.18
          radius: 1
        }
      }
    }
  }

  // Compact on/off tile for the bar-icons grid: label + live value left,
  // a small state dot top-right. On = accent border + brighter fill; the
  // whole tile is the button, so no switch inside. Theme-colored.
  component MiniTile: Rectangle {
    id: tile
    property string label: ""
    property string value: "–"
    property bool checked: false
    signal flipped()

    readonly property bool hot: tileArea.containsMouse
    readonly property color line: tile.checked ? Commons.Color.accent : root.bar.foreground

    radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(4)
    color: tile.hot ? Util.alpha(root.bar.foreground, 0.13)
                    : Util.alpha(root.bar.foreground, tile.checked ? 0.09 : 0.04)
    border.width: tile.checked ? 2 : 1
    border.color: Util.alpha(tile.line, tile.checked ? (tile.hot ? 1.0 : 0.85) : (tile.hot ? 0.45 : 0.16))
    Behavior on color { ColorAnimation { duration: Style.duration(80) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(80) } }

    Column {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.margins: Style.space(7)
      spacing: Style.space(2)
      width: parent.width - parent.anchors.margins * 2

      Text {
        textFormat: Text.PlainText
        text: tile.label
        color: root.bar.foreground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        elide: Text.ElideRight
        width: parent.width
      }

      Text {
        textFormat: Text.PlainText
        text: tile.value
        color: Qt.darker(root.bar.foreground, 1.35)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    Rectangle {
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.margins: Style.space(7)
      width: Style.space(7)
      height: Style.space(7)
      radius: width / 2
      color: tile.checked ? Commons.Color.accent : "transparent"
      border.width: 1
      border.color: tile.checked ? Commons.Color.accent : Util.alpha(root.bar.foreground, 0.4)
      Behavior on color { ColorAnimation { duration: Style.duration(80) } }
    }

    MouseArea {
      id: tileArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: tile.flipped()
    }
  }

  // Segmented position picker: one slot per bar side, current one filled.
  component PosOption: CursorSurface {
    id: posOpt
    property string label: ""
    property bool active: false
    signal chosen()

    foreground: root.bar.foreground
    current: posOpt.active
    hasCursor: posHover.hovered

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: posOpt.label
      color: root.bar.foreground
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: posOpt.chosen()
    }

    HoverHandler { id: posHover }
  }
}

