import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "DockModel.js" as DockModel
import "Metrics.js" as Metrics

// EVE Online ship dock service.
//
// A standalone replacement for omarchy.dock. It reads the same dock settings
// from ~/.config/omarchy/shell.json (pinned, visibility) directly because a
// third-party service plugin's shell facade does not expose shellConfig or
// appLibrary. Apps launch through Omarchy's own launchers.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  // ------------------------------------------------------------ config
  property var userConfig: ({})
  property var defaultsConfig: ({})

  function parseConfig(raw) {
    if (!raw) return ({})
    try {
      var parsed = JSON.parse(String(raw))
      return Util.isPlainObject(parsed) ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }

  property FileView shellConfigFile: FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.userConfig = root.parseConfig(text())
    onFileChanged: reload()
    onLoadFailed: root.userConfig = ({})
  }

  property FileView defaultsConfigFile: FileView {
    path: (root.omarchyPath || Quickshell.env("OMARCHY_PATH") || (Quickshell.env("HOME") + "/.local/share/omarchy")) + "/config/omarchy/shell.json"
    watchChanges: false
    printErrors: false
    onLoaded: root.defaultsConfig = root.parseConfig(text())
    onLoadFailed: root.defaultsConfig = ({})
  }

  readonly property var shellConfig: Object.keys(userConfig).length > 0 ? userConfig : defaultsConfig
  readonly property var dockConfig: shellConfig && Util.isPlainObject(shellConfig.dock) ? shellConfig.dock : ({})
  readonly property var defaultDockConfig: defaultsConfig && Util.isPlainObject(defaultsConfig.dock) ? defaultsConfig.dock : ({})
  readonly property string visibility: DockModel.normalizeVisibility(dockConfig.visibility, dockConfig.autohide)
  readonly property string position: DockModel.normalizePosition(dockConfig.position)

  // ------------------------------------------------------------ app model
  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0)
        out.push({ id: entry.id, execString: entry.execString, command: entry.command, runInTerminal: entry.runInTerminal })
    }
    return out
  }

  readonly property var webAppEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (String(entry.startupClass || "").indexOf("chrome-") === 0)
        out.push({ id: entry.id, startupClass: entry.startupClass })
    }
    return out
  }

  function entryForAppId(appId) {
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = DockModel.claimingEntryId(appId, root.terminalEntries) || DockModel.webAppEntryId(appId, root.webAppEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  property var order: []
  property var pendingPins: null

  readonly property var pinnedKeys: root.pendingPins || DockModel.pinnedIds(root.dockConfig, root.defaultDockConfig)

  onDockConfigChanged: {
    if (!pendingPins && !DockModel.orderKeepsPins(order, DockModel.pinnedIds(dockConfig, defaultDockConfig))) order = []
    pendingPins = null
  }

  readonly property var items: {
    var appsRevision = DesktopEntries.applications.values.length
    var pinned = (root.pendingPins || DockModel.pinnedIds(root.dockConfig, root.defaultDockConfig)).filter(function(id) {
      return !!DesktopEntries.byId(id)
    })

    var windows = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i].wayland
      if (!toplevel || !toplevel.appId) continue
      var workspace = toplevels[i].workspace
      var minimized = !!workspace && DockModel.isMinimizedWorkspace(workspace.name)
      if (toplevel.parent && !minimized) continue
      var entry = root.entryForAppId(toplevel.appId)
      windows.push({
        key: entry ? DockModel.standInKey(entry.id, entry.categories, pinned) : toplevel.appId,
        hasEntry: !!entry && !entry.noDisplay,
        workspaceId: workspace ? workspace.id : -1,
        minimized: minimized,
        address: toplevels[i].address,
        toplevel: toplevel
      })
    }

    return DockModel.orderItems(DockModel.buildItems(pinned, windows), root.order)
  }

  readonly property var itemsByKey: {
    var byKey = {}
    for (var i = 0; i < root.items.length; i++) byKey[root.items[i].key] = root.items[i]
    return byKey
  }

  function itemFor(key) {
    return root.itemsByKey[key] || null
  }

  property alias itemModel: itemModel

  ListModel { id: itemModel }

  onItemsChanged: syncItemModel()

  function shownKeys() {
    return root.items.map(function(item) { return item.key })
  }

  function syncItemModel() {
    var keys = root.items.map(function(item) { return item.key })
    for (var i = 0; i < keys.length; i++) {
      if (i < itemModel.count && itemModel.get(i).key === keys[i]) continue
      var found = -1
      for (var j = i + 1; j < itemModel.count; j++) {
        if (itemModel.get(j).key === keys[i]) { found = j; break }
      }
      if (found >= 0) itemModel.move(found, i, 1)
      else itemModel.insert(i, { key: keys[i] })
    }
    if (itemModel.count > keys.length) itemModel.remove(keys.length, itemModel.count - keys.length)
    root.settleLaunches()
  }

  // ------------------------------------------------------------ launches
  property var launches: ({})
  readonly property int launchTimeout: 10000

  function isLaunching(key) {
    return root.launches[key] !== undefined
  }

  function settleLaunches() {
    var next = {}
    var changed = false
    var now = Date.now()
    for (var key in root.launches) {
      var launch = root.launches[key]
      var item = root.itemsByKey[key]
      var windows = item ? item.windows.length : 0
      if (windows > launch.windows || now - launch.at > root.launchTimeout) changed = true
      else next[key] = launch
    }
    if (changed) root.launches = next
  }

  Timer {
    interval: 1000
    repeat: true
    running: Object.keys(root.launches).length > 0
    onTriggered: root.settleLaunches()
  }

  function entryFor(item) {
    return item ? DesktopEntries.byId(item.key) : null
  }

  function iconFor(item) {
    var entry = entryFor(item)
    var candidates = DockModel.iconCandidates(entry ? entry.icon : "", item ? item.key : "")
    for (var i = 0; i < candidates.length; i++) {
      var themed = Quickshell.iconPath(candidates[i], true)
      if (themed.length > 0) return themed
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function launch(item) {
    var entry = entryFor(item)
    if (!entry) return
    var next = Object.assign({}, root.launches)
    next[item.key] = { at: Date.now(), windows: item.windows.length }
    root.launches = next
    root.launchEntry(entry)
  }

  function launchEntry(entry) {
    if (!entry) return
    if (entry.runInTerminal) {
      var command = (entry.command || []).filter(function(word) { return !/^%[a-zA-Z]$/.test(String(word)) })
      if (command.length > 0) {
        Util.execArgv(["omarchy-launch-tui"].concat(command))
        return
      }
    }
    Util.execArgv(["omarchy-launch-app", "--", "gtk-launch", "--", String(entry.id) + ".desktop"])
  }

  function activate(item) {
    if (!item) return
    var monitor = Hyprland.focusedMonitor
    var workspaceId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    var index = DockModel.pickClickWindow("", item.windows.map(function(window) {
      return { workspaceId: window.workspaceId, minimized: window.minimized, activated: window.toplevel.activated }
    }), workspaceId)
    if (index < 0) {
      root.launch(item)
      return
    }
    root.bringForward(item.windows[index])
  }

  property var pendingNoAnimUnsets: []

  function scheduleNoAnimUnset(address) {
    if (pendingNoAnimUnsets.indexOf(address) < 0)
      pendingNoAnimUnsets = pendingNoAnimUnsets.concat([address])
    noAnimUnsetTimer.restart()
  }

  function flushNoAnimUnsets() {
    noAnimUnsetTimer.stop()
    var addresses = pendingNoAnimUnsets
    pendingNoAnimUnsets = []
    for (var i = 0; i < addresses.length; i++)
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", window = \"address:" + addresses[i] + "\" })")
  }

  Component.onDestruction: flushNoAnimUnsets()

  Timer {
    id: noAnimUnsetTimer
    interval: 400
    repeat: false
    onTriggered: root.flushNoAnimUnsets()
  }

  function bringForward(window) {
    var address = String(window.address || "").trim()
    if (address && address.indexOf("0x") !== 0) address = "0x" + address
    if (!/^0x[0-9a-f]+$/i.test(address)) {
      window.toplevel.activate()
      return
    }
    var target = "window = \"address:" + address + "\""
    if (window.minimized) {
      var monitor = Hyprland.focusedMonitor
      var workspace = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
      if (!(workspace >= 1)) return
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", " + target + " })")
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + workspace + "\", " + target + " })")
      scheduleNoAnimUnset(address)
    }
    Hyprland.dispatch("hl.dsp.focus({ " + target + " })")
    Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })")
  }

  function quit(item) {
    if (!item) return
    var windows = item.windows.slice()
    for (var i = 0; i < windows.length; i++) windows[i].toplevel.close()
  }

  function openApps() {
    Util.execArgv(["omarchy-menu", "toggle"])
  }

  function isPinned(key) {
    return root.pinnedKeys.indexOf(key) >= 0
  }

  function placeAt(key, index) {
    if (!key) return
    root.order = DockModel.orderWithKeyAt(root.shownKeys(), key, index)
    var pinned = {}
    root.pinnedKeys.forEach(function(other) { pinned[other] = true })
    pinned[key] = true
    root.savePins(DockModel.pinsInOrder(root.order, pinned, root.pinnedKeys))
  }

  function savePins(pins) {
    root.pendingPins = pins
    Util.execDetached("omarchy-dock pinned " + pins.map(function(id) { return Util.shellQuote(id) }).join(" "))
  }

  function moveItem(fromIndex, toIndex) {
    if (fromIndex !== toIndex) root.placeAt(root.shownKeys()[fromIndex], toIndex)
  }

  function setPinned(key, pinned) {
    if (!key) return
    if (pinned) {
      root.placeAt(key, root.shownKeys().length)
    } else {
      root.pendingPins = root.pinnedKeys.filter(function(other) { return other !== key })
      Util.execDetached("omarchy-dock unpin " + Util.shellQuote(key))
    }
  }

  // ------------------------------------------------------------ ship HUD metrics
  property real cpuUsage: -1
  property var cpuPrev: null

  property real memPct: -1
  property real memUsedB: 0
  property real memTotalB: 0

  property real downRate: -1
  property real upRate: -1
  property var prevNet: ({})
  property real prevNetTime: 0

  property real diskReadRate: -1
  property real diskWriteRate: -1
  property var diskPrev: null
  property real prevDiskTime: 0

  property string tempPath: ""
  property real cpuTemp: -1

  readonly property real netRate: Math.max(0,
    (root.downRate > 0 ? root.downRate : 0)
    + (root.upRate > 0 ? root.upRate : 0))

  readonly property real diskRate: Math.max(0,
    (root.diskReadRate > 0 ? root.diskReadRate : 0)
    + (root.diskWriteRate > 0 ? root.diskWriteRate : 0))

  readonly property string configuredSpeedMode: {
    var plugins = root.shellConfig && Array.isArray(root.shellConfig.plugins) ? root.shellConfig.plugins : []
    for (var i = 0; i < plugins.length; i++) {
      var entry = plugins[i]
      if (entry && entry.id === "nunix.evedock" && entry.speedMode === "disk") return "disk"
    }
    return "net"
  }

  property string speedModeOptimistic: ""
  readonly property string speedMode: root.speedModeOptimistic !== "" ? root.speedModeOptimistic : root.configuredSpeedMode
  readonly property real selectedRate: root.speedMode === "disk" ? root.diskRate : root.netRate

  function setSpeedMode(mode) {
    if (mode !== "net" && mode !== "disk") return
    root.speedModeOptimistic = mode
    if (root.shell && typeof root.shell.updateEntryInline === "function")
      root.shell.updateEntryInline("nunix.evedock", { id: "nunix.evedock", speedMode: mode })
  }

  function toggleSpeedMode() {
    root.setSpeedMode(root.speedMode === "disk" ? "net" : "disk")
  }

  readonly property real shieldPct: root.memPct >= 0 ? Metrics.clampPercent(root.memPct) : 0
  readonly property real armorPct: root.cpuUsage >= 0 ? Metrics.clampPercent(root.cpuUsage) : 0
  readonly property real hullPct: root.cpuTemp > 0 ? Metrics.clampPercent((root.cpuTemp - 20) / 75 * 100) : 0

  function fmtPct(v) {
    if (!(v >= 0)) return "–"
    return Commons.I18n.formatNumber(Math.round(Math.max(0, Math.min(100, v)))) + "%"
  }

  function fmtTemp(v) {
    if (!(v > 0)) return "–"
    return Commons.I18n.formatNumber(Math.round(v)) + "°"
  }

  function fmtRate(b) {
    if (!(b >= 0)) return "–"
    var s = Metrics.splitBytes(b)
    return Commons.I18n.formatNumber(s[0], s[0] < 10 ? 1 : 0) + s[1] + "B/s"
  }

  function fmtShortRate(b) {
    if (!(b >= 0)) return "–"
    var s = Metrics.splitBytes(b)
    return Commons.I18n.formatNumber(s[0], s[0] < 10 ? 1 : 0) + s[1] + "/s"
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
      netFile.reload()
      diskstatsFile.reload()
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
      root.memTotalB = m.totalKB * 1024
      root.memUsedB = Math.max(0, m.totalKB - m.availKB) * 1024
      root.memPct = Math.max(0, m.totalKB - m.availKB) / m.totalKB * 100
    }
  }

  FileView {
    id: netFile
    path: "/proc/net/dev"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var ifaces = Metrics.parseNetDev(text())
      if (ifaces.length === 0) return
      var now = Date.now()
      var cur = {}
      for (var i = 0; i < ifaces.length; i++) cur[ifaces[i].name] = { rx: ifaces[i].rx, tx: ifaces[i].tx }
      if (root.prevNetTime > 0) {
        var dt = (now - root.prevNetTime) / 1000
        if (dt > 0) {
          var rxDelta = 0, txDelta = 0
          for (var name in cur) {
            var prev = root.prevNet[name]
            if (!prev) continue
            rxDelta += Math.max(0, cur[name].rx - prev.rx)
            txDelta += Math.max(0, cur[name].tx - prev.tx)
          }
          root.downRate = rxDelta / dt
          root.upRate = txDelta / dt
        }
      }
      root.prevNet = cur
      root.prevNetTime = now
    }
  }

  FileView {
    id: diskstatsFile
    path: "/proc/diskstats"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var next = Metrics.parseDiskTotals(text())
      var now = Date.now()
      if (root.diskPrev && root.prevDiskTime > 0) {
        var dt = (now - root.prevDiskTime) / 1000
        if (dt > 0) {
          root.diskReadRate = Math.max(0, next.read - root.diskPrev.read) / dt
          root.diskWriteRate = Math.max(0, next.written - root.diskPrev.written) / dt
        }
      }
      root.diskPrev = next
      root.prevDiskTime = now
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

  Component.onCompleted: {
    hwmonProc.running = true
  }

  ShellIpc {
    target: "omarchy.dock"
    function refresh(): void {}
    function apps(): void { root.openApps() }
    function speedMode(mode: string): void {
      if (mode === "net" || mode === "disk") root.setSpeedMode(mode)
      else root.toggleSpeedMode()
    }
  }

  Variants {
    id: docks
    model: Quickshell.screens

    delegate: Component {
      DockWindow {
        required property var modelData
        screen: modelData
        dock: root
      }
    }
  }
}
