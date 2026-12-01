import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Google Meet in the bar.
//
// Left click starts a new meeting in a Meet web app and puts its link on the
// clipboard. Right click opens a panel: window position, up to 3 favorite
// meetings, the last few meetings, and a Google sign-in button.
//
// The `meet` script next to this file does the work (browser, window
// placement, clipboard, history); this file only shows its state file.
Panel {
  id: root
  moduleName: "nunix.meet"
  ipcTarget: "nunix.meet"
  manageIpc: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property string script: decodeURIComponent(String(Qt.resolvedUrl("meet")).replace(/^file:\/\//, ""))
  readonly property string stateFile: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/nunix-meet/sessions.json"
  readonly property var codePattern: /^[a-z]{3}-[a-z]{4}-[a-z]{3}$/
  readonly property int maxFavorites: 3

  // ---- Settings (this widget's shell.json entry) ----
  readonly property string position: {
    var p = setting("position", "tiled")
    return (p === "float" || p === "corner") ? p : "tiled"
  }
  readonly property int recentCount: Math.max(3, Math.min(5, Number(setting("recentCount", 5)) || 5))

  function saveSetting(key, value) {
    var entry = { id: root.moduleName }
    for (var k in root.settings) if (k !== "id") entry[k] = root.settings[k]
    entry[key] = value
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  // ---- State from the script ----
  property string status: "idle"
  property string message: ""
  property var sessions: []
  readonly property var favorites: sessions.filter(function(s) { return s.favorite })
  readonly property var recent: sessions.filter(function(s) { return !s.favorite }).slice(0, recentCount)
  readonly property bool favoritesFull: favorites.length >= maxFavorites

  function parseState(text) {
    var data = {}
    try { data = JSON.parse(text || "{}") } catch (e) { data = {} }
    var st = String(data.status || "idle")
    root.status = ["idle", "starting", "ok", "login", "error"].indexOf(st) >= 0 ? st : "idle"
    var msg = String(data.message || "")
    root.message = codePattern.test(msg) ? msg : ""
    var list = []
    var raw = Array.isArray(data.sessions) ? data.sessions.slice(0, 50) : []
    for (var i = 0; i < raw.length; i++) {
      var s = raw[i]
      if (!s || !codePattern.test(String(s.code))) continue
      list.push({
        code: String(s.code),
        lastUsed: Number(s.lastUsed) || 0,
        favorite: s.favorite === true
      })
    }
    list.sort(function(a, b) { return b.lastUsed - a.lastUsed })
    root.sessions = list
  }

  FileView {
    id: stateView
    path: root.stateFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseState(text())
    onLoadFailed: root.parseState("")
  }

  // The state file may not exist before the first run, and a watch can't
  // follow a file that isn't there yet: poll briefly after each action.
  property int pollTicks: 0
  Timer {
    interval: 500
    repeat: true
    running: root.pollTicks > 0
    onTriggered: {
      stateView.reload()
      root.pollTicks = root.status === "starting" || root.pollTicks > 1 ? root.pollTicks - 1 : 0
    }
  }

  function run(args) {
    Quickshell.execDetached([root.script].concat(args))
    root.pollTicks = 80
  }

  function newMeeting() {
    if (root.status === "starting") return
    root.status = "starting"
    run(["new", root.position])
    close()
  }
  function openMeeting(code) { run(["open", code, root.position]); close() }
  function copyLink(code) { run(["copy", code]) }
  function toggleFavorite(s) {
    if (!s.favorite && root.favoritesFull) return
    run(["fav", s.code])
  }
  function forget(code) { run(["forget", code]) }
  function login() { run(["login"]); close() }
  function setPosition(p) {
    saveSetting("position", p)
    run(["position", p])
  }

  // ---- Formatting ----
  function whenText(ts) {
    if (!ts) return ""
    var d = new Date(ts * 1000)
    var loc = Qt.locale(Commons.I18n.formatLocale)
    var time = d.toLocaleTimeString(loc, Locale.ShortFormat)
    var today = new Date(); today.setHours(0, 0, 0, 0)
    var day = new Date(d); day.setHours(0, 0, 0, 0)
    var diff = Math.round((today - day) / 86400000)
    if (diff === 0) return strings.t("meet.today").arg(time)
    if (diff === 1) return strings.t("meet.yesterday").arg(time)
    return d.toLocaleDateString(loc, "ddd d MMM") + " " + time
  }

  readonly property string statusText: {
    if (status === "starting") return strings.t("meet.status.starting")
    if (status === "login") return strings.t("meet.status.login")
    if (status === "error") return strings.t("meet.status.error")
    if (status === "ok" && message !== "") return strings.t("meet.status.ok").arg(message)
    return strings.t("meet.status.idle")
  }

  // ---- Keyboard cursor: new, favorites, recent, sign in ----
  readonly property var cursorItems: {
    var items = [{ kind: "new" }]
    for (var i = 0; i < favorites.length; i++) items.push({ kind: "session", session: favorites[i] })
    for (var j = 0; j < recent.length; j++) items.push({ kind: "session", session: recent[j] })
    items.push({ kind: "login" })
    return items
  }
  property int cursorIndex: 0
  property bool cursorActive: false

  function indexOfSession(code) {
    for (var i = 0; i < cursorItems.length; i++)
      if (cursorItems[i].kind === "session" && cursorItems[i].session.code === code) return i
    return -1
  }
  function currentItem() {
    return cursorItems[Math.max(0, Math.min(cursorIndex, cursorItems.length - 1))]
  }
  function moveCursor(dy) {
    if (!cursorActive) { cursorActive = true; return }
    cursorIndex = Math.max(0, Math.min(cursorItems.length - 1, cursorIndex + dy))
  }
  function activateCursor() {
    var it = currentItem()
    if (!it) return
    if (it.kind === "new") newMeeting()
    else if (it.kind === "login") login()
    else openMeeting(it.session.code)
  }

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (opened) {
    cursorActive = false
    cursorIndex = 0
    stateView.reload()
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }
  onCursorItemsChanged: if (cursorIndex >= cursorItems.length) cursorIndex = cursorItems.length - 1

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function newMeeting(): string { root.newMeeting(); return "ok" }
    function login(): string { root.login(); return "ok" }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰕧"
    active: root.status === "login" || root.status === "error"
    opacity: root.status === "starting" ? 0.55 : 1.0
    tooltipText: root.status === "idle" || root.status === "ok"
      ? strings.t("meet.tooltip") : root.statusText
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.toggle()
      else if (buttonCode === Qt.LeftButton) root.newMeeting()
    }

    Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(620))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveCursor(dy) }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onDeleteRequested: {
        var it = root.currentItem()
        if (root.cursorActive && it && it.kind === "session") root.forget(it.session.code)
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        var it = root.currentItem()
        var onSession = root.cursorActive && it && it.kind === "session"
        if (t === "n" || t === "N") root.newMeeting()
        else if (t === "l" || t === "L") root.login()
        else if (t === "1") root.setPosition("tiled")
        else if (t === "2") root.setPosition("float")
        else if (t === "3") root.setPosition("corner")
        else if ((t === "c" || t === "y") && onSession) root.copyLink(it.session.code)
        else if ((t === "f" || t === "s") && onSession) root.toggleFavorite(it.session)
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(12)

          PanelHero {
            width: parent.width
            title: strings.t("meet.title")
            meta: root.statusText
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: "󰕧"
                color: root.status === "login" || root.status === "error" ? root.urgent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
          }

          ActionRow {
            width: parent.width
            itemIndex: 0
            glyph: "󰐕"
            title: strings.t("meet.new")
            subtitle: strings.t("meet.newHelp")
            onActivated: root.newMeeting()
          }

          PanelSeparator { foreground: root.foreground }

          Column {
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: strings.t("meet.window")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            ButtonGroup {
              focusable: false
              foreground: root.foreground
              fontFamily: root.fontFamily
              value: root.position
              options: [
                { value: "tiled", label: strings.t("meet.pos.tiled"), icon: "󰕰" },
                { value: "float", label: strings.t("meet.pos.float"), icon: "󰖲" },
                { value: "corner", label: strings.t("meet.pos.corner"), icon: "󰊓" }
              ]
              onChanged: function(v) { root.setPosition(v) }
            }
          }

          PanelSeparator {
            visible: root.favorites.length > 0
            foreground: root.foreground
          }

          Column {
            visible: root.favorites.length > 0
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: strings.t("meet.favorites")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.favorites
              SessionRow {
                required property var modelData
                width: column.width
                session: modelData
              }
            }
          }

          PanelSeparator { foreground: root.foreground }

          Column {
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: strings.t("meet.recent")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Text {
              visible: root.recent.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t("meet.noRecent")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
            }

            Repeater {
              model: root.recent
              SessionRow {
                required property var modelData
                width: column.width
                session: modelData
              }
            }
          }

          PanelSeparator { foreground: root.foreground }

          ActionRow {
            width: parent.width
            itemIndex: root.cursorItems.length - 1
            glyph: "󰌋"
            title: strings.t("meet.login")
            subtitle: root.status === "login" ? strings.t("meet.loginNeeded") : strings.t("meet.loginHelp")
            emphasis: root.status === "login"
            onActivated: root.login()
          }
        }
      }
    }
  }

  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: root.fontFamily
    elide: Text.ElideRight
  }

  component ActionRow: CursorSurface {
    id: actionRow
    property int itemIndex: 0
    property string glyph: ""
    property string title: ""
    property string subtitle: ""
    property bool emphasis: false
    signal activated()

    hasCursor: root.cursorActive && root.cursorIndex === itemIndex
    foreground: root.foreground
    bordered: emphasis
    implicitHeight: actionContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: { root.cursorActive = true; root.cursorIndex = actionRow.itemIndex }
      onClicked: actionRow.activated()
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(10)

      PlainText {
        text: actionRow.glyph
        color: actionRow.emphasis ? root.urgent : root.foreground
        font.pixelSize: Style.font.heading
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        id: actionContent
        Layout.fillWidth: true
        spacing: Style.space(1)

        PlainText {
          Layout.fillWidth: true
          text: actionRow.title
          color: root.foreground
          font.pixelSize: Style.font.body
        }
        PlainText {
          Layout.fillWidth: true
          text: actionRow.subtitle
          color: actionRow.emphasis ? root.urgent : root.dim
          font.pixelSize: Style.font.caption
        }
      }
    }
  }

  component SessionRow: CursorSurface {
    id: sessionRow
    property var session: ({ code: "", lastUsed: 0, favorite: false })
    readonly property int itemIndex: root.indexOfSession(session.code)
    readonly property bool canStar: session.favorite || !root.favoritesFull

    hasCursor: root.cursorActive && root.cursorIndex === itemIndex
    foreground: root.foreground
    implicitHeight: sessionContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: { root.cursorActive = true; root.cursorIndex = sessionRow.itemIndex }
      onClicked: root.openMeeting(sessionRow.session.code)
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(8)

      PlainText {
        text: sessionRow.session.favorite ? "󰓎" : "󰕧"
        color: root.foreground
        font.pixelSize: Style.font.icon
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        id: sessionContent
        Layout.fillWidth: true
        spacing: Style.space(1)

        PlainText {
          Layout.fillWidth: true
          text: sessionRow.session.code
          color: root.foreground
          font.pixelSize: Style.font.body
        }
        PlainText {
          Layout.fillWidth: true
          text: root.whenText(sessionRow.session.lastUsed)
          color: root.dim
          font.pixelSize: Style.font.caption
        }
      }

      PanelActionButton {
        iconText: "󰆏"
        tooltipText: strings.t("meet.copy")
        foreground: root.foreground
        fontFamily: root.fontFamily
        Layout.alignment: Qt.AlignVCenter
        onClicked: root.copyLink(sessionRow.session.code)
      }
      PanelActionButton {
        iconText: sessionRow.session.favorite ? "󰓎" : "󰓒"
        tooltipText: sessionRow.session.favorite ? strings.t("meet.unfavorite")
          : (sessionRow.canStar ? strings.t("meet.favorite") : strings.t("meet.favoritesFull"))
        enabled: sessionRow.canStar
        foreground: root.foreground
        fontFamily: root.fontFamily
        Layout.alignment: Qt.AlignVCenter
        onClicked: root.toggleFavorite(sessionRow.session)
      }
      PanelActionButton {
        iconText: "󰅖"
        tooltipText: strings.t("meet.forget")
        foreground: root.foreground
        hoverColor: root.urgent
        fontFamily: root.fontFamily
        Layout.alignment: Qt.AlignVCenter
        onClicked: root.forget(sessionRow.session.code)
      }
    }
  }
}
