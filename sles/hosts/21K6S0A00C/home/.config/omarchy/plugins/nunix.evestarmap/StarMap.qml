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

// EVE-like 0.0 star map for the desktop with three zoom levels:
//   0.0  screens as border-coloured zones
//   1.0  workspaces as star systems inside the selected zone
//   2.0  apps as stars around the selected workspace system
// Hovering an app star shows its process resources (direct + process tree
// CPU/MEM) from /proc/ps; right-click opens btop filtered to that process.
Item {
  id: root

  property bool opened: false
  property var shell: null
  property var clients: []
  property var workspaces: []
  property var monitors: []
  property var psmap: ({})
  property var childrenIndex: ({})
  property bool loading: false
  property int dataVersion: 0
  property bool pendingSelect: false

  property int zoomLevel: 0
  property string selectedZone: ""
  property int selectedWorkspaceId: 0
  property int selectedStarIndex: 0
  property string hoverZone: ""
  property real rotationAngle: 0
  property var hoverInfo: null

  // System memory total (for process % of RAM) + CPU/temperature are kept
  // only for the settings/overview? No: the map now uses process metrics only.
  property real memTotalKB: 0

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string scriptPath: decodeURIComponent(String(Qt.resolvedUrl("snapshot.sh")).replace(/^file:\/\//, ""))
  readonly property string btopHelper: root.homeDir + "/.local/bin/eve-btop"
  readonly property int cardWidth: Math.min(Style.space(1220), panel.width - Style.space(56))
  readonly property int cardHeight: Math.min(Style.space(740), panel.height - Style.space(72))
  readonly property int cardPadding: Style.space(14)
  readonly property int hoverWidth: Style.space(278)
  readonly property int headerHeight: Style.space(42)
  readonly property int crumbHeight: Style.space(26)
  readonly property int footerHeight: Style.space(26)
  readonly property var zonePalette: ["#4c98b4", "#d09050", "#8f7bd6", "#6aba90", "#c85555", "#e3c26b"]
  readonly property color shieldColor: "#5fa8bc"
  readonly property color armorColor: "#d09050"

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

  function hexToRgb(hex) {
    var h = String(hex || "").replace("#", "")
    if (h.length !== 6) return { r: 76, g: 152, b: 180 }
    return {
      r: parseInt(h.substring(0, 2), 16) || 0,
      g: parseInt(h.substring(2, 4), 16) || 0,
      b: parseInt(h.substring(4, 6), 16) || 0
    }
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
    var n = Number(v) || 0
    return (n < 10 ? n.toFixed(1) : Math.round(n)) + "%"
  }

  function usableClient(c) {
    return c && c.address && c.mapped !== false && !c.hidden && c.workspace && Number(c.workspace.id) > 0
  }

  // ----------------------------------------------------- process resources
  function buildChildrenIndex(ps) {
    var idx = {}
    for (var key in ps) {
      var p = ps[key]
      if (!p || !p.pid) continue
      var pp = String(p.ppid || 0)
      if (!idx[pp]) idx[pp] = []
      idx[pp].push(String(p.pid))
    }
    return idx
  }

  function processInfo(pid) {
    var key = String(pid || "")
    var p = root.psmap[key]
    if (!p) return null
    var idx = root.childrenIndex || {}
    var seen = {}
    var stack = [key]
    var cpu = 0, rss = 0, threads = 0, count = 0
    while (stack.length > 0) {
      var cur = stack.pop()
      if (seen[cur]) continue
      seen[cur] = true
      var q = root.psmap[cur]
      if (!q) continue
      cpu += Number(q.cpu) || 0
      rss += Number(q.rss) || 0
      threads += Number(q.nlwp) || 0
      count++
      var kids = idx[cur]
      if (kids) for (var i = 0; i < kids.length; i++) stack.push(kids[i])
    }
    var memPct = root.memTotalKB > 0 ? (rss / root.memTotalKB) * 100 : Number(p.pmem || 0)
    return {
      pid: Number(p.pid) || 0,
      ppid: Number(p.ppid) || 0,
      comm: String(p.comm || ""),
      directCpu: Number(p.cpu) || 0,
      directRss: Number(p.rss) || 0,
      directThreads: Number(p.nlwp) || 0,
      cpu: cpu,
      rss: rss,
      threads: threads,
      count: count,
      pmem: Number(p.pmem) || 0,
      memPct: memPct,
      etimes: Number(p.etimes) || 0,
      vsz: Number(p.vsz) || 0
    }
  }

  readonly property var hoverProcess: {
    var info = root.hoverInfo
    if (!info || !info.target) return null
    return root.processInfo(info.target.pid)
  }

  // --------------------------------------------------------------- zones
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
      if (wsList.length === 0 && activeWs)
        wsList.push({ id: activeId, name: String(activeWs.name || activeId), monitor: mname, windows: 0 })
      if (activeId && !wsList.some(function(w) { return Number(w.id) === activeId }))
        wsList.push({ id: activeId, name: String(activeWs.name || activeId), monitor: mname, windows: 0 })
      wsList.sort(function(a, b) { return Number(a.id) - Number(b.id) })

      var workspaces = []
      var totalStars = 0
      for (var wi = 0; wi < wsList.length; wi++) {
        var ws = wsList[wi]
        var wsId = Number(ws.id)
        var apps = (root.clients || []).filter(function(c) {
          return root.usableClient(c) && Number(c.workspace.id) === wsId
        })
        apps.sort(function(a, b) {
          return Number(a.focusHistoryID === undefined ? 9999 : a.focusHistoryID) -
                 Number(b.focusHistoryID === undefined ? 9999 : b.focusHistoryID)
        })
        var stars = []
        for (var ai = 0; ai < apps.length; ai++) {
          var c = apps[ai]
          var cls = c.class || c.initialClass || ""
          var app = root.appNameFor(cls)
          stars.push({
            zone: mname,
            workspaceId: wsId,
            workspaceName: String(ws.name || wsId),
            address: String(c.address),
            title: String(c.title || app),
            app: app,
            letter: String(app || "?").substring(0, 1).toUpperCase(),
            cls: String(cls),
            pid: Number(c.pid || 0),
            color: root.appColorFor(cls),
            active: Number(c.focusHistoryID) === 0,
            angle: apps.length <= 1 ? -Math.PI / 2 : (-Math.PI / 2 + (ai + 0.5) * (2 * Math.PI / apps.length))
          })
        }
        totalStars += stars.length
        workspaces.push({
          id: wsId,
          label: String(ws.name || wsId),
          active: wsId === activeId,
          stars: stars
        })
      }
      var activeLabel = ""
      if (activeWs) {
        var aw = wsList.filter(function(w) { return Number(w.id) === activeId })[0]
        activeLabel = aw ? String(aw.name || aw.id) : String(activeId)
      }
      var activeSubzones = workspaces.filter(function(w) { return w.active || w.stars.length > 0 }).length
      var zcolor = root.zonePalette[mi % root.zonePalette.length]
      var zrgb = root.hexToRgb(zcolor)
      out.push({
        name: mname,
        label: strings.t("zone").arg(mname),
        color: zcolor,
        r: zrgb.r, g: zrgb.g, b: zrgb.b,
        mx: Number(mon.x || 0),
        my: Number(mon.y || 0),
        mw: Number(mon.width || 1920),
        mh: Number(mon.height || 1080),
        focused: !!mon.focused,
        activeLabel: activeLabel,
        activeWorkspaceId: activeId,
        workspaces: workspaces,
        subzones: workspaces.length,
        activeSubzones: activeSubzones,
        starCount: totalStars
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

  // Elliptical 0.0 map: one slice per screen, sized by its active workspaces.
  readonly property var pieSlices: {
    var v = root.dataVersion
    if (zones.length === 0) return []
    var total = 0
    for (var i = 0; i < zones.length; i++)
      total += Math.max(1, Number(zones[i].activeSubzones) || 0)
    if (total <= 0) return []
    var out = []
    var start = -Math.PI / 2
    for (var j = 0; j < zones.length; j++) {
      var z = zones[j]
      var weight = Math.max(1, Number(z.activeSubzones) || 0)
      var span = 2 * Math.PI * weight / total
      out.push({
        zone: z, index: j, weight: weight, start: start, end: start + span,
        mid: start + span / 2, span: span
      })
      start += span
    }
    return out
  }

  readonly property var zoneBounds: {
    if (zones.length === 0) return { x: 0, y: 0, w: 1, h: 1 }
    var minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity
    for (var i = 0; i < zones.length; i++) {
      var z = zones[i]
      minX = Math.min(minX, z.mx)
      minY = Math.min(minY, z.my)
      maxX = Math.max(maxX, z.mx + z.mw)
      maxY = Math.max(maxY, z.my + z.mh)
    }
    if (!isFinite(minX)) return { x: 0, y: 0, w: 1, h: 1 }
    return { x: minX, y: minY, w: Math.max(1, maxX - minX), h: Math.max(1, maxY - minY) }
  }

  function zoneRect(zone, areaW, areaH) {
    var b = root.zoneBounds
    var pad = Style.space(18)
    var scale = Math.min((Math.max(1, areaW - pad * 2)) / b.w,
                         (Math.max(1, areaH - pad * 2)) / b.h)
    var totalW = b.w * scale, totalH = b.h * scale
    var ox = (areaW - totalW) / 2, oy = (areaH - totalH) / 2
    return {
      x: ox + (zone.mx - b.x) * scale,
      y: oy + (zone.my - b.y) * scale,
      w: Math.max(40, zone.mw * scale),
      h: Math.max(30, zone.mh * scale)
    }
  }

  readonly property var selectedZoneData: {
    var v = root.dataVersion
    for (var i = 0; i < zones.length; i++)
      if (zones[i].name === root.selectedZone) return zones[i]
    for (var j = 0; j < zones.length; j++)
      if (zones[j].focused) return zones[j]
    return zones.length > 0 ? zones[0] : null
  }

  readonly property var selectedWorkspaceData: {
    var v = root.dataVersion
    var z = root.selectedZoneData
    if (!z || !z.workspaces || z.workspaces.length === 0) return null
    for (var i = 0; i < z.workspaces.length; i++)
      if (Number(z.workspaces[i].id) === Number(root.selectedWorkspaceId)) return z.workspaces[i]
    for (var j = 0; j < z.workspaces.length; j++)
      if (z.workspaces[j].active) return z.workspaces[j]
    return z.workspaces[0]
  }

  readonly property var selectedStars: root.selectedWorkspaceData ? root.selectedWorkspaceData.stars : []

  function systemPos(index, count, areaW, areaH) {
    if (!count || count <= 1) return { x: areaW / 2, y: areaH / 2 }
    var r = Math.min(areaW, areaH) * 0.31
    var angle = -Math.PI / 2 + index * (2 * Math.PI / count)
    return { x: areaW / 2 + Math.cos(angle) * r, y: areaH / 2 + Math.sin(angle) * r }
  }

  function lineAngle(pos, areaW, areaH) {
    return Math.atan2(pos.y - areaH / 2, pos.x - areaW / 2) * 180 / Math.PI
  }

  function lineLength(pos, areaW, areaH) {
    var dx = pos.x - areaW / 2, dy = pos.y - areaH / 2
    return Math.sqrt(dx * dx + dy * dy)
  }

  function pieGeometry(areaW, areaH) {
    var cx = areaW / 2, cy = areaH / 2
    var ry = Math.min(areaH * 0.40, 285)
    var rx = Math.min(areaW * 0.39, ry * 1.55)
    rx = Math.max(Style.space(120), rx)
    ry = Math.max(Style.space(90), ry)
    return { cx: cx, cy: cy, rx: rx, ry: ry }
  }

  function pieSliceAt(px, py, areaW, areaH) {
    var g = root.pieGeometry(areaW, areaH)
    var dx = (px - g.cx) / g.rx
    var dy = (py - g.cy) / g.ry
    if (dx * dx + dy * dy > 1.03) return null
    var ang = Math.atan2(dy, dx)
    if (ang < -Math.PI / 2) ang += 2 * Math.PI
    var slices = root.pieSlices
    for (var i = 0; i < slices.length; i++) {
      if (ang >= slices[i].start && ang < slices[i].end) return slices[i]
    }
    return slices.length > 0 ? slices[slices.length - 1] : null
  }

  function orbitRadius(index, count, maxR) {
    if (count <= 1) return maxR * 0.60
    return maxR * (0.32 + 0.52 * (index / (count - 1)))
  }

  function orbitAngle(index, count, rotationDeg) {
    var base = -Math.PI / 2 + index * (2 * Math.PI / Math.max(1, count))
    var speed = 0.70 + 0.30 / Math.sqrt(index + 1)
    return base + rotationDeg * (Math.PI / 180) * speed
  }

  function starPos(index, count, areaW, areaH, maxR) {
    var r = root.orbitRadius(index, count, maxR)
    var a = root.orbitAngle(index, count, root.rotationAngle)
    return {
      x: areaW / 2 + Math.cos(a) * r,
      y: areaH / 2 + Math.sin(a) * r,
      r: r,
      angle: a
    }
  }

  // ---------------------------------------------------------- selection
  function syncSelection() {
    if (root.pendingSelect) {
      root.pendingSelect = false
      var z = null
      for (var i = 0; i < root.zones.length; i++)
        if (root.zones[i].focused) { z = root.zones[i]; break }
      if (!z && root.zones.length > 0) z = root.zones[0]
      root.selectedZone = z ? z.name : ""
      root.selectedWorkspaceId = z && z.workspaces && z.workspaces.length > 0
        ? (z.workspaces.filter(function(w) { return w.active })[0] || z.workspaces[0]).id
        : 0
      root.selectedStarIndex = 0
      return
    }
    // Keep the selection valid after snapshots or zoom changes.
    if (!root.selectedZoneData) {
      root.selectedZone = root.zones.length > 0 ? (root.zones.filter(function(z) { return z.focused })[0] || root.zones[0]).name : ""
    } else {
      root.selectedZone = root.selectedZoneData.name
    }
    var zd = root.selectedZoneData
    if (!zd || !zd.workspaces || zd.workspaces.length === 0) {
      root.selectedWorkspaceId = 0
    } else if (!root.selectedWorkspaceData) {
      root.selectedWorkspaceId = (zd.workspaces.filter(function(w) { return w.active })[0] || zd.workspaces[0]).id
    } else {
      root.selectedWorkspaceId = root.selectedWorkspaceData.id
    }
    var n = root.selectedStars.length
    if (n <= 0) root.selectedStarIndex = 0
    else if (root.selectedStarIndex >= n) root.selectedStarIndex = n - 1
    else if (root.selectedStarIndex < 0) root.selectedStarIndex = 0
  }

  function selectZone(name) {
    root.selectedZone = String(name || "")
    var z = root.selectedZoneData
    root.selectedWorkspaceId = z && z.workspaces && z.workspaces.length > 0
      ? (z.workspaces.filter(function(w) { return w.active })[0] || z.workspaces[0]).id
      : 0
    root.selectedStarIndex = 0
  }

  function selectWorkspace(id) {
    root.selectedWorkspaceId = Number(id) || 0
    root.selectedStarIndex = 0
  }

  function selectedStar() {
    var stars = root.selectedStars
    if (!stars || stars.length === 0) return null
    return stars[Math.max(0, Math.min(stars.length - 1, root.selectedStarIndex))] || null
  }

  function zoomIn() {
    root.hoverInfo = null
    if (root.zoomLevel === 0) {
      root.syncSelection()
      root.zoomLevel = 1
    } else if (root.zoomLevel === 1) {
      root.syncSelection()
      root.zoomLevel = 2
    } else {
      var star = root.selectedStar()
      if (star) root.focusWindow(star)
    }
  }

  function zoomOut() {
    root.hoverInfo = null
    if (root.zoomLevel === 2) root.zoomLevel = 1
    else if (root.zoomLevel === 1) root.zoomLevel = 0
  }

  function handleWheel(delta) {
    if (delta > 0) root.zoomIn()
    else if (delta < 0) root.zoomOut()
  }

  function cycleSelection(delta) {
    if (root.zoomLevel === 0) {
      if (root.zones.length === 0) return
      var zi = 0
      for (var i = 0; i < root.zones.length; i++) if (root.zones[i].name === root.selectedZone) zi = i
      zi = (zi + delta + root.zones.length) % root.zones.length
      root.selectZone(root.zones[zi].name)
    } else if (root.zoomLevel === 1) {
      var z = root.selectedZoneData
      if (!z || !z.workspaces || z.workspaces.length === 0) return
      var wi = 0
      for (var j = 0; j < z.workspaces.length; j++) if (Number(z.workspaces[j].id) === Number(root.selectedWorkspaceId)) wi = j
      wi = (wi + delta + z.workspaces.length) % z.workspaces.length
      root.selectWorkspace(z.workspaces[wi].id)
    } else {
      var stars = root.selectedStars
      if (!stars || stars.length === 0) return
      root.selectedStarIndex = (root.selectedStarIndex + delta + stars.length) % stars.length
    }
  }

  function activateSelection() {
    if (root.zoomLevel === 0) {
      root.syncSelection()
      root.zoomLevel = 1
    } else if (root.zoomLevel === 1) {
      root.syncSelection()
      root.zoomLevel = 2
    } else {
      var star = root.selectedStar()
      if (star) root.focusWindow(star)
    }
  }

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
      root.childrenIndex = root.buildChildrenIndex(root.psmap)
      root.dataVersion++
      Qt.callLater(function() { root.syncSelection() })
    } catch (e) {
      console.warn("nunix.evestarmap: bad snapshot:", e)
    }
  }

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(String(payloadJson || "{}")) } catch (e) {}
    if (root.opened) return
    root.opened = true
    root.hoverInfo = null
    root.zoomLevel = 0
    root.pendingSelect = true
    root.refresh()
    if (payload.zone) root.selectedZone = String(payload.zone)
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
    root.selectedStarIndex = root.selectedStars.findIndex(function(s) { return s.address === target.address })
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

  function openBtop(target) {
    if (!target) return
    var p = root.psmap[String(target.pid)] || null
    var comm = p && p.comm ? String(p.comm) : root.cleanClass(target.cls || "")
    if (!comm) comm = "btop"
    root.close()
    Util.execDetached([root.btopHelper, comm, String(target.pid || "")])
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

  // Keep process numbers fresh while the map is idle; paused while hovering
  // so the hover card/star don't get rebuilt under the pointer.
  Timer {
    id: liveRefreshTimer
    interval: 2500
    repeat: true
    running: root.opened && root.hoverInfo === null
    onTriggered: root.refresh()
  }

  // Slow solar-system rotation at level 2; pauses while a star is hovered and
  // respects the theme's reduce-motion toggle.
  Timer {
    id: solarOrbitTimer
    interval: 40
    repeat: true
    running: root.opened && root.zoomLevel === 2 && root.hoverInfo === null && !Style.reduceMotion
    onTriggered: root.rotationAngle = (root.rotationAngle + 0.08) % 360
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
      var star = root.selectedStar()
      return JSON.stringify({
        opened: root.opened,
        zoom: root.zoomLevel,
        zone: root.selectedZone,
        workspace: root.selectedWorkspaceData ? root.selectedWorkspaceData.label : "",
        star: star ? star.app : "",
        starIndex: root.selectedStarIndex,
        zones: root.zoneCount,
        subzones: root.subzoneCount,
        stars: root.starCount,
        hover: root.hoverInfo && root.hoverInfo.target ? root.hoverInfo.target.title : ""
      })
    }
    function refresh(): string { root.refresh(); return "ok" }
    function zoomIn(): string { root.zoomIn(); return String(root.zoomLevel) }
    function zoomOut(): string { root.zoomOut(); return String(root.zoomLevel) }
  }

  // ------------------------------------------------------------ memory total
  Timer {
    id: memTimer
    interval: 1500
    running: root.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: memFile.reload()
  }

  FileView {
    id: memFile
    path: "/proc/meminfo"
    watchChanges: false
    printErrors: false
    onLoaded: {
      var m = Metrics.parseMemInfo(text())
      if (m.totalKB > 0) root.memTotalKB = m.totalKB
    }
  }

  // --------------------------------------------------------------- visuals
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "nunix-eve-starmap"

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.background, 0.46)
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

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: {}
      }

      WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(event) {
          if (event.angleDelta.y !== 0) root.handleWheel(event.angleDelta.y)
        }
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: root.opened
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            root.close(); event.accepted = true
          } else if (event.key === Qt.Key_Backspace || event.key === Qt.Key_Minus || event.key === Qt.Key_Down) {
            root.zoomOut(); event.accepted = true
          } else if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal || event.key === Qt.Key_Up) {
            root.zoomIn(); event.accepted = true
          } else if (event.key === Qt.Key_Left) {
            root.cycleSelection(-1); event.accepted = true
          } else if (event.key === Qt.Key_Right) {
            root.cycleSelection(1); event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root.activateSelection(); event.accepted = true
          } else if (event.key === Qt.Key_B) {
            var star = root.selectedStar()
            if (star) root.openBtop(star)
            event.accepted = true
          }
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
          Layout.preferredHeight: root.headerHeight
          Layout.minimumHeight: root.headerHeight
          Layout.maximumHeight: root.headerHeight
          spacing: Style.space(10)

          Rectangle {
            Layout.preferredWidth: Style.space(4)
            Layout.preferredHeight: Style.space(22)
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
            text: root.zoomLevel === 0
              ? strings.t("level0").arg(root.zoneCount)
              : (root.zoomLevel === 1
                ? strings.t("level1").arg(root.selectedZoneData ? root.selectedZoneData.subzones : 0)
                : strings.t("level2").arg(root.selectedStars.length))
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.letterSpacing: 0.5
          }
        }

        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: 1
          color: Util.alpha(Commons.Color.accent, 0.3)
        }

        // Breadcrumb + zoom level.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: root.crumbHeight
          Layout.minimumHeight: root.crumbHeight
          Layout.maximumHeight: root.crumbHeight
          spacing: Style.space(7)

          Text {
            textFormat: Text.PlainText
            text: strings.t("allScreens")
            color: root.zoomLevel === 0 ? Commons.Color.accent : Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: root.zoomLevel === 0
            font.letterSpacing: 0.4
            MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.zoomLevel = 0; root.hoverInfo = null } }
          }
          Text {
            textFormat: Text.PlainText
            visible: root.zoomLevel >= 1
            text: "›"
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          Text {
            textFormat: Text.PlainText
            visible: root.zoomLevel >= 1
            text: root.selectedZoneData ? root.selectedZoneData.label : ""
            color: root.zoomLevel === 1 ? Commons.Color.accent : Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: root.zoomLevel === 1
            font.letterSpacing: 0.4
            MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.zoomLevel >= 1) { root.zoomLevel = 1; root.hoverInfo = null } }
          }
          Text {
            textFormat: Text.PlainText
            visible: root.zoomLevel >= 2
            text: "›"
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          Text {
            textFormat: Text.PlainText
            visible: root.zoomLevel >= 2
            text: root.selectedWorkspaceData ? strings.t("ws").arg(root.selectedWorkspaceData.label) : ""
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.4
          }
          Item { Layout.fillWidth: true }
          Text {
            textFormat: Text.PlainText
            text: root.zoomLevel === 0 ? strings.t("clickZone")
              : (root.zoomLevel === 1 ? strings.t("clickSystem") : strings.t("clickStar"))
            color: Util.alpha(Commons.Color.muted, 0.8)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.3
          }
        }

        // Map canvas for the active zoom level.
        Item {
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.topMargin: Style.space(8)
          clip: true

          // ============================================== LEVEL 0 · 0.0 PIE MAP
          Item {
            id: level0
            anchors.fill: parent
            visible: root.zoomLevel === 0

            // Faint background star dust.
            Repeater {
              model: 40
              Rectangle {
                required property int index
                width: index % 6 === 0 ? 2 : 1
                height: width
                radius: width / 2
                color: Commons.Color.popups.text
                opacity: 0.08 + ((index * 7) % 5) * 0.03
                x: ((index * 41 + 13) % 97) / 100 * level0.width
                y: ((index * 59 + 19) % 97) / 100 * level0.height
              }
            }

            // Elliptical pie chart: one coloured slice per screen, sized by
            // its number of active workspaces.
            Canvas {
              id: pieCanvas
              anchors.fill: parent
              onWidthChanged: requestPaint()
              onHeightChanged: requestPaint()
              onVisibleChanged: if (visible) requestPaint()
              onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                var g = root.pieGeometry(width, height)
                ctx.save()
                ctx.translate(g.cx, g.cy)
                ctx.scale(g.rx, g.ry)

                ctx.beginPath()
                ctx.arc(0, 0, 1, 0, 2 * Math.PI)
                ctx.fillStyle = "rgba(10,13,17,0.52)"
                ctx.fill()

                var avg = (g.rx + g.ry) / 2
                var slices = root.pieSlices
                for (var i = 0; i < slices.length; i++) {
                  var sl = slices[i]
                  var z = sl.zone
                  var selected = z.name === root.selectedZone
                  var hovered = z.name === root.hoverZone
                  var alpha = selected ? 0.34 : (hovered ? 0.26 : 0.14)
                  ctx.beginPath()
                  ctx.moveTo(0, 0)
                  ctx.arc(0, 0, 0.97, sl.start, sl.end)
                  ctx.closePath()
                  ctx.fillStyle = "rgba(" + z.r + "," + z.g + "," + z.b + "," + alpha + ")"
                  ctx.fill()
                  ctx.lineWidth = (selected ? 3.4 : (hovered ? 2.5 : 1.6)) / avg
                  ctx.strokeStyle = z.color
                  ctx.stroke()
                }

                // Photon orbit rings.
                ctx.beginPath()
                ctx.arc(0, 0, 1, 0, 2 * Math.PI)
                ctx.lineWidth = 1.2 / avg
                ctx.strokeStyle = "rgba(76,152,180,0.42)"
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(0, 0, 0.25, 0, 2 * Math.PI)
                ctx.lineWidth = 1 / avg
                ctx.strokeStyle = "rgba(76,152,180,0.30)"
                ctx.stroke()
                ctx.restore()
              }
            }

            Connections {
              target: root
              function onDataVersionChanged() { if (root.zoomLevel === 0) pieCanvas.requestPaint() }
              function onSelectedZoneChanged() { if (root.zoomLevel === 0) pieCanvas.requestPaint() }
              function onHoverZoneChanged() { if (root.zoomLevel === 0) pieCanvas.requestPaint() }
            }

            Repeater {
              model: root.pieSlices

              Item {
                id: sliceLabel
                required property var modelData
                readonly property var g: root.pieGeometry(level0.width, level0.height)
                readonly property real lx: g.cx + Math.cos(modelData.mid) * g.rx * 0.58
                readonly property real ly: g.cy + Math.sin(modelData.mid) * g.ry * 0.58
                x: lx - width / 2
                y: ly - height / 2
                width: 200
                height: 56

                Column {
                  anchors.centerIn: parent
                  spacing: 1
                  Text {
                    textFormat: Text.PlainText
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: modelData.zone.name
                    color: modelData.zone.name === root.selectedZone || modelData.zone.name === root.hoverZone
                      ? Commons.Color.popups.text : modelData.zone.color
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: true
                    font.letterSpacing: 0.8
                  }
                  Text {
                    textFormat: Text.PlainText
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: strings.t("zoneActive").arg(modelData.zone.activeSubzones).arg(modelData.zone.starCount)
                    color: Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                  Text {
                    textFormat: Text.PlainText
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: modelData.zone.focused
                    text: strings.t("focused")
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.letterSpacing: 0.4
                  }
                }
              }
            }

            // Centre "0.0" hub.
            Rectangle {
              width: Style.space(50); height: width; radius: width / 2
              anchors.centerIn: parent
              color: Util.alpha(Commons.Color.background, 0.92)
              border.width: 1
              border.color: Util.alpha(Commons.Color.accent, 0.65)
            }
            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: "0.0"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              font.letterSpacing: 0.5
            }

            MouseArea {
              id: pieMouse
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton
              property var hoverSlice: null
              cursorShape: hoverSlice ? Qt.PointingHandCursor : Qt.ArrowCursor
              onPositionChanged: function(mouse) {
                var s = root.pieSliceAt(mouse.x, mouse.y, level0.width, level0.height)
                hoverSlice = s
                root.hoverZone = s ? s.zone.name : ""
              }
              onExited: { hoverSlice = null; root.hoverZone = "" }
              onClicked: function(mouse) {
                var s = root.pieSliceAt(mouse.x, mouse.y, level0.width, level0.height)
                if (!s) return
                root.selectZone(s.zone.name)
                root.hoverZone = ""
                root.zoomLevel = 1
                root.hoverInfo = null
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

          // ========================================== LEVEL 1 · SYSTEMS
          Item {
            id: level1
            anchors.fill: parent
            visible: root.zoomLevel === 1

            readonly property var zone: root.selectedZoneData
            readonly property int systemCount: zone && zone.workspaces ? zone.workspaces.length : 0
            readonly property real orbitRadius: Math.min(width, height) * 0.31

            // Subtle zone boundary tinted with the screen's border colour.
            Rectangle {
              anchors.fill: parent
              anchors.margins: Style.space(4)
              color: level1.zone ? Util.alpha(level1.zone.color, 0.025) : "transparent"
              border.width: 1
              border.color: level1.zone ? Util.alpha(level1.zone.color, 0.32) : Util.alpha(Commons.Color.accent, 0.2)
              radius: 2
            }
            Repeater {
              model: 32
              Rectangle {
                required property int index
                width: index % 7 === 0 ? 2 : 1
                height: width
                radius: width / 2
                color: Commons.Color.popups.text
                opacity: 0.07 + ((index * 5) % 4) * 0.025
                x: ((index * 43 + 7) % 97) / 100 * level1.width
                y: ((index * 61 + 23) % 97) / 100 * level1.height
              }
            }

            // Central zone marker + orbit ring.
            Rectangle {
              width: level1.orbitRadius * 2
              height: width
              radius: width / 2
              anchors.centerIn: parent
              color: "transparent"
              border.width: 1
              border.color: level1.zone ? Util.alpha(level1.zone.color, 0.35) : Util.alpha(Commons.Color.accent, 0.3)
            }
            Rectangle {
              width: 42; height: width; radius: width / 2
              anchors.centerIn: parent
              color: level1.zone ? Util.alpha(level1.zone.color, 0.16) : Util.alpha(Commons.Color.accent, 0.14)
              border.width: 1
              border.color: level1.zone ? level1.zone.color : Commons.Color.accent
            }
            Rectangle {
              width: 12; height: width; radius: width / 2
              anchors.centerIn: parent
              color: level1.zone ? level1.zone.color : Commons.Color.accent
            }

            // Spokes from the zone hub to each workspace system.
            Repeater {
              model: level1.systemCount
              Rectangle {
                required property int index
                readonly property var pos: root.systemPos(index, level1.systemCount, level1.width, level1.height)
                x: level1.width / 2
                y: level1.height / 2
                width: root.lineLength(pos, level1.width, level1.height)
                height: 1
                color: level1.zone ? Util.alpha(level1.zone.color, 0.22) : Util.alpha(Commons.Color.accent, 0.2)
                rotation: root.lineAngle(pos, level1.width, level1.height)
                transformOrigin: Item.Left
              }
            }

            // Workspace systems.
            Repeater {
              model: level1.zone ? level1.zone.workspaces : []

              Item {
                id: systemNode
                required property var modelData
                required property int index
                readonly property var pos: root.systemPos(index, level1.systemCount, level1.width, level1.height)
                readonly property bool selected: Number(modelData.id) === Number(root.selectedWorkspaceId)

                x: pos.x - 92
                y: pos.y - 47
                width: 184
                height: 94
                z: 5

                Rectangle {
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Style.space(5)
                  width: 46; height: 46; radius: width / 2
                  color: Util.alpha(level1.zone ? level1.zone.color : Commons.Color.accent, systemMouse.containsMouse ? 0.22 : 0.13)
                  border.width: 1
                  border.color: Util.alpha(level1.zone ? level1.zone.color : Commons.Color.accent, 0.45)
                }
                Rectangle {
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Style.space(14)
                  width: 28; height: 28; radius: width / 2
                  color: systemNode.selected
                    ? Util.alpha(level1.zone ? level1.zone.color : Commons.Color.accent, 0.35)
                    : Util.alpha(Commons.Color.background, 0.7)
                  border.width: systemNode.selected ? 2 : 1
                  border.color: systemNode.modelData.active
                    ? Commons.Color.accent
                    : (level1.zone ? level1.zone.color : Commons.Color.muted)
                }
                Rectangle {
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Style.space(24)
                  width: 8; height: 8; radius: 4
                  color: systemNode.modelData.active ? Commons.Color.accent : Commons.Color.popups.text
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Style.space(55)
                  text: strings.t("ws").arg(modelData.label)
                  color: systemNode.selected ? Commons.Color.popups.text : Util.alpha(Commons.Color.popups.text, 0.85)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: systemNode.selected
                  font.letterSpacing: 0.5
                }
                Text {
                  textFormat: Text.PlainText
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Style.space(71)
                  text: (modelData.active ? strings.t("activeWs") + " · " : "")
                    + strings.t("starsCount").arg(modelData.stars.length)
                  color: modelData.active ? Commons.Color.accent : Commons.Color.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 0.2
                }

                MouseArea {
                  id: systemMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.LeftButton
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.selectWorkspace(systemNode.modelData.id)
                  onClicked: {
                    root.selectWorkspace(systemNode.modelData.id)
                    root.zoomLevel = 2
                    root.hoverInfo = null
                  }
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              visible: level1.systemCount === 0
              text: root.loading ? strings.t("scanning") : strings.t("noSystems")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
          }

          // ===================================== LEVEL 2 · SOLAR SYSTEM
          Item {
            id: level2
            anchors.fill: parent
            visible: root.zoomLevel === 2

            readonly property var ws: root.selectedWorkspaceData
            readonly property var zone: root.selectedZoneData
            readonly property var stars: root.selectedStars
            readonly property real systemMaxR: Math.min(width, height) * 0.36
            readonly property color zoneColor: zone ? zone.color : Commons.Color.accent

            // Background star dust.
            Repeater {
              model: 38
              Rectangle {
                required property int index
                width: index % 6 === 0 ? 2 : 1
                height: width
                radius: width / 2
                color: Commons.Color.popups.text
                opacity: 0.08 + ((index * 5) % 4) * 0.03
                x: ((index * 37 + 17) % 97) / 100 * level2.width
                y: ((index * 53 + 11) % 97) / 100 * level2.height
              }
            }

            // One concentric ring per app/process.
            Repeater {
              model: level2.stars

              Rectangle {
                required property var modelData
                required property int index
                readonly property real r: root.orbitRadius(index, level2.stars.length, level2.systemMaxR)
                readonly property bool hovered: !!root.hoverInfo && root.hoverInfo.target
                  && root.hoverInfo.target.address === modelData.address
                anchors.centerIn: parent
                width: r * 2
                height: width
                radius: width / 2
                color: "transparent"
                border.width: hovered || index === root.selectedStarIndex ? 1.5 : 1
                border.color: hovered
                  ? Util.alpha(Commons.Color.accent, 0.65)
                  : (index === root.selectedStarIndex
                    ? Util.alpha(level2.zoneColor, 0.55)
                    : Util.alpha(level2.zoneColor, 0.22))
              }
            }

            // Central workspace sun.
            Rectangle {
              width: 62; height: width; radius: width / 2
              anchors.centerIn: parent
              color: Util.alpha(level2.zoneColor, 0.10)
            }
            Rectangle {
              width: 44; height: width; radius: width / 2
              anchors.centerIn: parent
              color: Util.alpha(level2.zoneColor, 0.20)
              border.width: 1
              border.color: Util.alpha(level2.zoneColor, 0.55)
            }
            Rectangle {
              width: 16; height: width; radius: width / 2
              anchors.centerIn: parent
              color: level2.zoneColor
            }
            Text {
              textFormat: Text.PlainText
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.verticalCenter: parent.verticalCenter
              anchors.verticalCenterOffset: Style.space(42)
              text: level2.ws ? strings.t("ws").arg(level2.ws.label) : ""
              color: level2.zoneColor
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 0.6
            }

            // Apps/processes as planets on their own rings, slowly rotating.
            Repeater {
              model: level2.stars

              Item {
                id: starNode
                required property var modelData
                required property int index
                readonly property var pos: root.starPos(index, level2.stars.length, level2.width, level2.height, level2.systemMaxR)
                readonly property bool selected: index === root.selectedStarIndex
                readonly property bool hovered: !!root.hoverInfo && root.hoverInfo.target
                  && root.hoverInfo.target.address === modelData.address
                width: 24
                height: 24
                x: pos.x - width / 2
                y: pos.y - height / 2
                z: 10

                Rectangle {
                  anchors.centerIn: parent
                  width: starNode.hovered ? 34 : (starNode.modelData.active || starNode.selected ? 30 : 22)
                  height: width
                  radius: width / 2
                  color: Util.alpha(starNode.modelData.color, starNode.hovered ? 0.28 : (starNode.modelData.active ? 0.20 : 0.12))
                }
                Rectangle {
                  anchors.centerIn: parent
                  width: starNode.modelData.active ? 10 : 7
                  height: width
                  radius: width / 2
                  color: starNode.modelData.color
                  border.width: starNode.modelData.active ? 1 : 0
                  border.color: Commons.Color.popups.text
                }
                Rectangle {
                  visible: starNode.selected
                  anchors.centerIn: parent
                  width: 32
                  height: width
                  radius: width / 2
                  color: "transparent"
                  border.width: 1
                  border.color: Commons.Color.accent
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: parent.height + Style.space(2)
                  width: Style.space(110)
                  horizontalAlignment: Text.AlignHCenter
                  text: starNode.modelData.app
                  color: starNode.selected || starNode.hovered
                    ? Commons.Color.popups.text : Util.alpha(Commons.Color.muted, 0.8)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.LeftButton | Qt.RightButton
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.showHover(starNode.modelData, mapToItem(card, width / 2, height / 2))
                  onExited: root.hideHover(starNode.modelData.address)
                  onClicked: function(mouse) {
                    root.selectedStarIndex = starNode.index
                    if (mouse.button === Qt.RightButton) root.openBtop(starNode.modelData)
                    else root.focusWindow(starNode.modelData)
                  }
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              visible: level2.stars.length === 0
              text: root.loading ? strings.t("scanning") : strings.t("noStars")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
          }
        }

        // Footer hints.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: root.footerHeight
          Layout.minimumHeight: root.footerHeight
          Layout.maximumHeight: root.footerHeight
          Layout.topMargin: Style.space(6)
          Text {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            text: strings.t("hint")
            color: Util.alpha(Commons.Color.muted, 0.85)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideLeft
          }
        }
      }

      // Hover process/resource card.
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
            text: {
              var p = root.hoverProcess
              var t = root.hoverInfo && root.hoverInfo.target ? root.hoverInfo.target : null
              if (!p) return t ? (strings.t("processLine").arg(t.app).arg(t.pid || "–")) : ""
              return strings.t("processLine").arg(p.comm || (t ? t.app : "process")).arg(p.pid)
            }
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: {
              var p = root.hoverProcess
              if (!p) return ""
              if (p.count > 1) return strings.t("processTree").arg(p.count).arg(p.threads)
              return strings.t("processSingle").arg(p.threads)
            }
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Rectangle {
            width: parent.width
            height: 1
            color: Util.alpha(Commons.Color.accent, 0.28)
          }

          // Process-only resources: CPU % and RSS share of RAM (direct + tree).
          Repeater {
            model: {
              var p = root.hoverProcess
              return [
                { key: "cpu", label: strings.t("cpu"), pct: p ? Math.min(100, p.cpu) : 0,
                  color: root.armorColor, value: p ? root.fmtCpu(p.cpu) : "–" },
                { key: "mem", label: strings.t("mem"), pct: p ? Math.min(100, p.memPct) : 0,
                  color: root.shieldColor,
                  value: p ? root.fmtMem(p.rss) + " · " + root.fmtPct(p.memPct) : "–" }
              ]
            }

            Item {
              required property var modelData
              width: parent.width
              height: Style.space(15)

              Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(34)
                text: modelData.label
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
              Item {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(38)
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
                width: Style.space(92)
                horizontalAlignment: Text.AlignRight
                text: modelData.value
                color: modelData.color
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }
          }
        }
      }
    }
  }
}
