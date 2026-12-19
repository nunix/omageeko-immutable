import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// EVE Online "Overview" switcher: a frosted Photon table over the live windows,
// workspaces and recent targets. Summoned with Super+Tab; click or Enter focuses.
Item {
  id: root

  property bool opened: false
  property var shell: null
  property string activeTab: "windows"
  property int selectedIndex: 0
  property var clients: []
  property var workspaces: []
  property var monitors: []
  property var psmap: ({})
  property bool loading: false
  property bool pendingSelect: false
  property var contextMenu: null
  property int hoveredIndex: -1
  property int refreshSerial: 0
  property int dataVersion: 0

  readonly property string scriptPath: decodeURIComponent(String(Qt.resolvedUrl("snapshot.sh")).replace(/^file:\/\//, ""))
  readonly property int cardPadding: Style.space(14)
  readonly property int rowHeight: Math.max(Style.space(34), Style.font.body + Style.space(18))
  readonly property int headerRowHeight: Style.space(28)
  readonly property int chatHeaderHeight: Style.space(44)
  readonly property int tabsHeight: Style.space(34)
  readonly property int footerHeight: Style.space(28)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---------------------------------------------------------------- data
  function workspaceById(id) {
    for (var i = 0; i < root.workspaces.length; i++)
      if (Number(root.workspaces[i].id) === Number(id)) return root.workspaces[i]
    return null
  }

  function monitorById(id) {
    for (var i = 0; i < root.monitors.length; i++)
      if (Number(root.monitors[i].id) === Number(id)) return root.monitors[i]
    return null
  }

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

  function entryFor(cls) {
    try {
      return DesktopEntries.heuristicLookup(String(cls || ""))
    } catch (e) {
      return null
    }
  }

  function appNameFor(cls) {
    var entry = entryFor(cls)
    if (entry && entry.name) return String(entry.name)
    var c = cleanClass(cls)
    if (c === "brave-browser" || c === "brave") return "Brave"
    if (c === "gmail") return "Gmail"
    if (c === "whatsapp") return "WhatsApp"
    if (c === "linkedin") return "LinkedIn"
    return prettyName(c)
  }

  function iconFor(cls) {
    var entry = entryFor(cls)
    if (!entry || !entry.icon) return ""
    try {
      return Quickshell.iconPath(entry.icon, true)
    } catch (e) {
      return ""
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

  function windowRows() {
    var list = (root.clients || []).filter(function(c) {
      return c && c.mapped !== false && c.address
    })
    list.sort(function(a, b) {
      var wa = a.workspace && a.workspace.id ? Number(a.workspace.id) : 0
      var wb = b.workspace && b.workspace.id ? Number(b.workspace.id) : 0
      if (wa !== wb) return wa - wb
      return Number(a.focusHistoryID || 9999) - Number(b.focusHistoryID || 9999)
    })
    return list.map(function(c, index) {
      return windowRow(c, index)
    })
  }

  function recentRows() {
    var list = (root.clients || []).filter(function(c) {
      return c && c.mapped !== false && c.address
    })
    list.sort(function(a, b) {
      return Number(a.focusHistoryID || 9999) - Number(b.focusHistoryID || 9999)
    })
    return list.slice(0, 16).map(function(c, index) {
      return windowRow(c, index)
    })
  }

  function windowRow(c, index) {
    var ws = c.workspace || {}
    var label = ws.name ? String(ws.name) : (ws.id ? String(ws.id) : "?")
    var p = root.psmap[String(c.pid)] || null
    var cls = c.class || c.initialClass || ""
    return {
      kind: "window",
      key: String(c.address),
      tab: String(index + 1).padStart(2, "0"),
      title: String(c.title || root.appNameFor(cls) || "Untitled"),
      app: root.appNameFor(cls),
      icon: root.iconFor(cls),
      letter: String(root.appNameFor(cls) || "?").substring(0, 1).toUpperCase(),
      workspace: strings.t("ws").arg(label),
      type: root.prettyName(root.cleanClass(cls)).toUpperCase(),
      cpu: p ? root.fmtCpu(p.cpu) : "–",
      mem: p ? root.fmtMem(p.rss) : "–",
      active: Number(c.focusHistoryID) === 0,
      address: String(c.address),
      workspaceId: ws.id || 0
    }
  }

  function workspaceRows() {
    var list = (root.workspaces || []).slice()
    list.sort(function(a, b) {
      var ma = String(a.monitor || ""), mb = String(b.monitor || "")
      if (ma !== mb) return ma.localeCompare(mb)
      return Number(a.id) - Number(b.id)
    })
    var activeIds = {}
    for (var m = 0; m < root.monitors.length; m++) {
      var mon = root.monitors[m]
      if (mon && mon.activeWorkspace && mon.activeWorkspace.id !== undefined)
        activeIds[Number(mon.activeWorkspace.id)] = true
    }
    return list.map(function(ws, index) {
      var count = Number(ws.windows || 0)
      var active = !!activeIds[Number(ws.id)]
      var full = !!ws.hasfullscreen
      return {
        kind: "workspace",
        key: "ws-" + String(ws.id),
        tab: String(index + 1).padStart(2, "0"),
        title: "Workspace " + String(ws.name || ws.id),
        app: "Workspace",
        icon: "",
        letter: "W",
        workspace: String(ws.monitor || "?"),
        type: full ? strings.t("type.fullscreen") : strings.t("type.workspace"),
        cpu: active ? strings.t("type.active") : strings.t("windows").arg(count),
        mem: strings.t("pilots").arg(count),
        active: active,
        address: "",
        workspaceId: ws.id
      }
    })
  }

  readonly property var rows: {
    var version = root.dataVersion
    if (root.activeTab === "workspaces") return root.workspaceRows()
    if (root.activeTab === "recent") return root.recentRows()
    return root.windowRows()
  }

  function clampSelection() {
    var count = root.rows.length
    if (count === 0) root.selectedIndex = 0
    else if (root.selectedIndex >= count) root.selectedIndex = count - 1
    else if (root.selectedIndex < 0) root.selectedIndex = 0
  }

  readonly property int focusedWorkspaceId: {
    for (var i = 0; i < root.monitors.length; i++) {
      var mon = root.monitors[i]
      if (mon && mon.focused && mon.activeWorkspace)
        return Number(mon.activeWorkspace.id || 0)
    }
    return 0
  }

  function selectActiveRow() {
    var rows = root.rows
    var found = -1
    if (root.activeTab === "workspaces") {
      for (var w = 0; w < rows.length; w++) {
        if (Number(rows[w].workspaceId) === root.focusedWorkspaceId) { found = w; break }
      }
    }
    if (found < 0) {
      for (var i = 0; i < rows.length; i++) {
        if (rows[i].active) { found = i; break }
      }
    }
    root.selectedIndex = found >= 0 ? found : 0
    root.scrollToSelection()
  }

  function scrollToSelection() {
    Qt.callLater(function() {
      if (root.opened && listView.count > 0 && root.selectedIndex >= 0)
        listView.positionViewAtIndex(root.selectedIndex, ListView.Contain)
    })
  }

  function refresh(selectAfter) {
    root.pendingSelect = !!selectAfter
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
      if (root.pendingSelect) {
        root.pendingSelect = false
        root.selectActiveRow()
      } else {
        root.clampSelection()
      }
    } catch (e) {
      console.warn("nunix.eveoverview: bad snapshot:", e)
    }
  }

  // ------------------------------------------------------------- lifecycle
  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(String(payloadJson || "{}")) } catch (e) {}
    if (root.opened) {
      if (payload.advance === true) root.advance(payload.direction === "prev" ? -1 : 1)
      if (payload.tab && root.tabIndex(payload.tab) >= 0) root.setTab(payload.tab)
      return
    }
    root.opened = true
    root.contextMenu = null
    root.activeTab = root.tabIndex(payload.tab) >= 0 ? payload.tab : "windows"
    root.selectedIndex = 0
    root.refresh(true)
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    root.contextMenu = null
    root.hoveredIndex = -1
  }

  function toggle(payloadJson) {
    if (root.opened) root.close()
    else root.open(payloadJson || "{}")
  }

  function tabList() { return ["windows", "workspaces", "recent"] }

  function tabIndex(tab) {
    return ["windows", "workspaces", "recent"].indexOf(String(tab || ""))
  }

  function setTab(tab) {
    var idx = root.tabIndex(tab)
    if (idx < 0) return
    root.activeTab = tab
    root.contextMenu = null
    root.selectedIndex = 0
    Qt.callLater(function() { root.selectActiveRow() })
  }

  function cycleTab(direction) {
    var tabs = root.tabList()
    var idx = tabs.indexOf(root.activeTab)
    root.setTab(tabs[(idx + (direction || 1) + tabs.length) % tabs.length])
  }

  function select(delta) {
    var count = root.rows.length
    if (count === 0) return
    root.contextMenu = null
    root.selectedIndex = (root.selectedIndex + delta + count) % count
    root.scrollToSelection()
  }

  function advance(direction) {
    root.select(direction || 1)
  }

  function selectedRow() {
    return root.rows[root.selectedIndex] || null
  }

  function focusRow(row) {
    if (!row) return
    if (row.kind === "workspace") {
      root.close()
      Hyprland.dispatch('hl.dsp.focus({ workspace = "' + String(row.workspaceId) + '" })')
      return
    }
    if (!/^0x[0-9a-f]+$/i.test(String(row.address || ""))) return
    root.close()
    Hyprland.dispatch('hl.dsp.focus({ window = hl.get_window("address:' + row.address + '") })')
  }

  function minimizeRow(row) {
    if (!row || row.kind !== "window") return
    root.contextMenu = null
    Util.execDetached(["omarchy-hyprland-window-minimize", row.address])
    Qt.callLater(function() { root.refresh(false) })
  }

  function closeRow(row) {
    if (!row || row.kind !== "window") return
    root.contextMenu = null
    if (!/^0x[0-9a-f]+$/i.test(String(row.address || ""))) return
    Hyprland.dispatch('hl.dsp.window.close({ window = "address:' + row.address + '" })')
    Qt.callLater(function() { root.refresh(false) })
  }

  function openContextMenu(row, index, point) {
    if (!row) return
    root.selectedIndex = index
    root.contextMenu = {
      index: index,
      row: row,
      x: Math.max(root.cardPadding, Math.min(root.cardWidth - root.contextMenuWidth - root.cardPadding, point.x)),
      y: Math.max(root.cardPadding, Math.min(root.cardHeight - root.contextMenuHeight - root.cardPadding, point.y))
    }
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function closeContextMenu() {
    root.contextMenu = null
  }

  readonly property int cardWidth: Math.min(Style.space(1120), panel.width - Style.space(64))
  readonly property int cardHeight: Math.min(Style.space(680), panel.height - Style.space(80))
  readonly property int contextMenuWidth: Style.space(170)
  readonly property int contextMenuHeight: Style.space(104)

  onOpenedChanged: if (!opened) { contextMenu = null; hoveredIndex = -1 }

  // Refresh while the overview stays on screen if windows/workspaces move.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.opened) return
      switch (event.name) {
      case "openwindow": case "closewindow": case "movewindowv2": case "createworkspace":
      case "destroyworkspace": case "workspacev2": case "renameworkspace":
        refreshTimer.restart()
        break
      }
    }
  }

  Timer {
    id: refreshTimer
    interval: 180
    repeat: false
    onTriggered: if (root.opened) root.refresh(false)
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
      else if (root.pendingSelect) {
        root.pendingSelect = false
        root.selectActiveRow()
      }
    }
  }

  ShellIpc {
    target: "nunix.eveoverview"
    function open(payloadJson: string): string { root.open(payloadJson || "{}"); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return JSON.stringify({ opened: root.opened, tab: root.activeTab, selected: root.selectedIndex, rows: root.rows.length }) }
    function refresh(): string { root.refresh(false); return "ok" }
  }

  // --------------------------------------------------------------- visuals
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "nunix-eveoverview"

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.background, 0.42)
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
      color: Util.alpha(Commons.Color.popups.background, 0.94)
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(1)))
      padding: root.cardPadding

      // Block clicks from falling through to the scrim.
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.closeContextMenu()
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: root.opened
        z: 40

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (root.contextMenu) {
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Left) {
              root.closeContextMenu(); event.accepted = true; return
            }
          }
          if (event.key === Qt.Key_Escape) {
            root.close(); event.accepted = true
          } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            root.select(-1); event.accepted = true
          } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
            root.select(1); event.accepted = true
          } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Right) {
            root.cycleTab((event.modifiers & Qt.ShiftModifier) ? -1 : 1); event.accepted = true
          } else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Left) {
            root.cycleTab(-1); event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root.focusRow(root.selectedRow()); event.accepted = true
          } else if (event.key === Qt.Key_M) {
            root.minimizeRow(root.selectedRow()); event.accepted = true
          } else if (event.key === Qt.Key_PageUp) {
            root.select(-6); event.accepted = true
          } else if (event.key === Qt.Key_PageDown) {
            root.select(6); event.accepted = true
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

        // Photon window header: title, local system, pilot count, and status.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: root.chatHeaderHeight
          Layout.minimumHeight: root.chatHeaderHeight
          Layout.maximumHeight: root.chatHeaderHeight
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
            Layout.alignment: Qt.AlignVCenter
          }

          Item { Layout.fillWidth: true }

          Text {
            textFormat: Text.PlainText
            text: strings.t("pilots").arg(root.clients.filter(function(c) { return c && c.mapped !== false }).length)
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.letterSpacing: 0.6
          }
        }

        // Chat-style tabs.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: root.tabsHeight
          Layout.minimumHeight: root.tabsHeight
          Layout.maximumHeight: root.tabsHeight
          spacing: Style.space(2)

          Repeater {
            model: [
              { key: "windows", label: strings.t("tab.windows") },
              { key: "workspaces", label: strings.t("tab.workspaces") },
              { key: "recent", label: strings.t("tab.recent") }
            ]

            Rectangle {
              required property var modelData
              readonly property bool active: root.activeTab === modelData.key
              Layout.preferredWidth: tabLabel.implicitWidth + Style.space(22)
              Layout.fillHeight: true
              color: active ? Util.alpha(Commons.Color.accent, 0.16) : "transparent"
              border.width: 1
              border.color: active ? Commons.Color.accent : Util.alpha(Commons.Color.popups.border, 0.35)
              radius: 2

              Text {
                id: tabLabel
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: modelData.label
                color: active ? Commons.Color.accent : Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: active
                font.letterSpacing: 0.8
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setTab(modelData.key)
              }
            }
          }

          Item { Layout.fillWidth: true }

          Rectangle {
            visible: root.loading
            Layout.preferredWidth: loadingText.implicitWidth + Style.space(12)
            Layout.preferredHeight: Style.space(20)
            color: Util.alpha(Commons.Color.accent, 0.12)
            radius: 2
            Text {
              id: loadingText
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: strings.t("waiting")
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }

        // Photon table column header.
        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: root.headerRowHeight
          Layout.minimumHeight: root.headerRowHeight
          Layout.maximumHeight: root.headerRowHeight
          color: Util.alpha(Commons.Color.background, 0.55)
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.border, 0.25)

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(8)

            Text { textFormat: Text.PlainText; text: strings.t("col.tab"); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; Layout.preferredWidth: Style.space(40) }
            Text { textFormat: Text.PlainText; text: strings.t("col.icon"); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; Layout.preferredWidth: Style.space(38) }
            Text { textFormat: Text.PlainText; text: strings.t("col.name"); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; Layout.fillWidth: true }
            Text { textFormat: Text.PlainText; text: strings.t("col.workspace"); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; Layout.preferredWidth: Style.space(118) }
            Text { textFormat: Text.PlainText; text: strings.t("col.type"); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; Layout.preferredWidth: Style.space(128) }
            Text { textFormat: Text.PlainText; text: strings.t("col.resources"); color: Commons.Color.muted; font.family: Style.font.family; font.pixelSize: Style.font.caption; Layout.preferredWidth: Style.space(150); horizontalAlignment: Text.AlignRight }
          }
        }

        // Rows.
        Item {
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.minimumHeight: Style.space(120)
          clip: true

          ListView {
            id: listView
            anchors.fill: parent
            model: root.rows
            spacing: 1
            interactive: true
            boundsBehavior: Flickable.StopAtBounds
            visible: count > 0

            delegate: Rectangle {
              id: rowItem
              required property var modelData
              required property int index

              readonly property bool selected: index === root.selectedIndex
              readonly property bool hovered: index === root.hoveredIndex

              width: listView.width
              height: root.rowHeight
              color: selected
                ? Util.alpha(Commons.Color.accent, 0.18)
                : (hovered ? Util.alpha(Commons.Color.popups.text, 0.055)
                           : (index % 2 === 0 ? Util.alpha(Commons.Color.background, 0.25) : "transparent"))
              border.width: selected ? 1 : 0
              border.color: Util.alpha(Commons.Color.accent, 0.55)

              Rectangle {
                visible: rowItem.selected
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Style.space(2)
                color: Commons.Color.accent
              }

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(8)

                RowLayout {
                  Layout.preferredWidth: Style.space(40)
                  spacing: Style.space(4)
                  Rectangle {
                    visible: rowItem.modelData.active
                    width: Style.space(5); height: width; radius: width / 2
                    color: Commons.Color.accent
                    Layout.alignment: Qt.AlignVCenter
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: rowItem.modelData.tab
                    color: rowItem.modelData.active ? Commons.Color.accent : Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                Rectangle {
                  Layout.preferredWidth: Style.space(26)
                  Layout.preferredHeight: Style.space(26)
                  radius: 2
                  color: Util.alpha(Commons.Color.accent, 0.12)
                  border.width: 1
                  border.color: Util.alpha(Commons.Color.accent, 0.45)

                  Image {
                    id: appIcon
                    anchors.fill: parent
                    anchors.margins: Style.space(3)
                    source: rowItem.modelData.icon || ""
                    visible: status === Image.Ready
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    sourceSize.width: Style.space(22) * Screen.devicePixelRatio
                    sourceSize.height: Style.space(22) * Screen.devicePixelRatio
                  }

                  Text {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    visible: !appIcon.visible
                    text: rowItem.modelData.letter
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }
                }

                Text {
                  textFormat: Text.PlainText
                  Layout.fillWidth: true
                  text: rowItem.modelData.title
                  color: rowItem.selected ? Commons.Color.popups.text : Util.alpha(Commons.Color.popups.text, 0.88)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  elide: Text.ElideRight
                }

                Text {
                  textFormat: Text.PlainText
                  Layout.preferredWidth: Style.space(118)
                  text: rowItem.modelData.workspace
                  color: Commons.Color.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }

                Text {
                  textFormat: Text.PlainText
                  Layout.preferredWidth: Style.space(128)
                  text: rowItem.modelData.type
                  color: Commons.Color.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }

                Text {
                  textFormat: Text.PlainText
                  Layout.preferredWidth: Style.space(150)
                  horizontalAlignment: Text.AlignRight
                  text: rowItem.modelData.cpu + " · " + rowItem.modelData.mem
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.hoveredIndex = rowItem.index
                onExited: if (root.hoveredIndex === rowItem.index) root.hoveredIndex = -1
                onClicked: function(mouse) {
                  if (mouse.button === Qt.RightButton) {
                    var point = mapToItem(card, mouse.x, mouse.y)
                    root.openContextMenu(rowItem.modelData, rowItem.index, point)
                    return
                  }
                  root.focusRow(rowItem.modelData)
                }
                onDoubleClicked: function(mouse) {
                  if (mouse.button === Qt.LeftButton) root.focusRow(rowItem.modelData)
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            visible: listView.count === 0 && !root.loading
            text: strings.t("empty")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }

        // Photon status line with key hints.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: root.footerHeight
          Layout.minimumHeight: root.footerHeight
          Layout.maximumHeight: root.footerHeight
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            text: strings.t("hint")
            color: Util.alpha(Commons.Color.muted, 0.85)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideLeft
            horizontalAlignment: Text.AlignRight
          }
        }
      }

      // Right-click actions popup (Focus / Minimize / Close).
      BorderSurface {
        id: contextCard
        visible: root.contextMenu !== null
        z: 100
        x: root.contextMenu ? root.contextMenu.x : 0
        y: root.contextMenu ? root.contextMenu.y : 0
        width: root.contextMenuWidth
        height: root.contextMenuHeight
        radius: 2
        color: Util.alpha(Commons.Color.popups.background, 0.98)
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.accent, Math.max(1, Style.space(1)))

        Column {
          anchors.fill: parent
          anchors.margins: Style.space(4)
          spacing: 1

          Repeater {
            model: [
              { key: "focus", label: strings.t("action.focus") },
              { key: "minimize", label: strings.t("action.minimize") },
              { key: "close", label: strings.t("action.close") }
            ]

            Rectangle {
              required property var modelData
              readonly property bool enabledAction: !(modelData.key !== "focus" && root.contextMenu && root.contextMenu.row && root.contextMenu.row.kind !== "window")
              width: parent.width
              height: Style.space(30)
              color: actionMouse.containsMouse && enabledAction ? Util.alpha(Commons.Color.accent, 0.2) : "transparent"
              opacity: enabledAction ? 1 : 0.35

              Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Style.space(10)
                text: modelData.label
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              MouseArea {
                id: actionMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: parent.enabledAction
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  var ctx = root.contextMenu
                  if (!ctx) return
                  if (modelData.key === "focus") root.focusRow(ctx.row)
                  else if (modelData.key === "minimize") root.minimizeRow(ctx.row)
                  else if (modelData.key === "close") root.closeRow(ctx.row)
                }
              }
            }
          }
        }
      }
    }
  }
}
