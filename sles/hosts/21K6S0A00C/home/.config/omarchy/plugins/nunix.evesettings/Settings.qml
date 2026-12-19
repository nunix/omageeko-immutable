import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Compact Photon settings pane for the EVE UX plugins. Inspired by EVE's
// skill/ship-preview pages: a narrow left category rail and a calm right pane
// of compact rows, each one switch/action. Writes ~/.config/omarchy/eve-ux.json
// through ~/.local/bin/eve-settings so scripts and plugins see changes live.
Item {
  id: root

  property bool opened: false
  property var shell: null
  property string section: "interface"

  // Mirror of ~/.config/omarchy/eve-ux.json.
  property bool sWelcome: true
  property bool sShipComputer: false
  property bool sWarpRumble: true
  property bool sTargetLockBeep: true
  property bool sNotificationChime: true
  property bool sTargetsEnabled: true
  property bool sTargetBrackets: true

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string settingsPath: root.homeDir + "/.config/omarchy/eve-ux.json"
  readonly property string helper: root.homeDir + "/.local/bin/eve-settings"
  readonly property string voiceHelper: root.homeDir + "/.local/bin/eve-voice"
  readonly property int cardWidth: Math.min(Style.space(820), panel.width - Style.space(64))
  readonly property int cardHeight: Math.min(Style.space(540), panel.height - Style.space(84))
  readonly property int cardPadding: Style.space(14)
  readonly property var sections: [
    { key: "interface", label: strings.t("interface"), glyph: "▣" },
    { key: "targets", label: strings.t("targets"), glyph: "⌖" },
    { key: "comms", label: strings.t("comms"), glyph: "✉" },
    { key: "ship", label: strings.t("ship"), glyph: "◈" },
    { key: "starmap", label: strings.t("starmap"), glyph: "✦" }
  ]

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ------------------------------------------------------------ components
  component EveToggle: Item {
    id: toggle
    property bool checked: false
    width: Style.space(38)
    height: Style.space(20)

    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: toggle.checked
        ? Util.alpha(Commons.Color.accent, 0.35)
        : Util.alpha(Commons.Color.popups.text, 0.10)
      border.width: 1
      border.color: toggle.checked
        ? Commons.Color.accent
        : Util.alpha(Commons.Color.popups.border, 0.45)
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

      Rectangle {
        width: Style.space(14)
        height: width
        radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        x: toggle.checked ? parent.width - width - Style.space(3) : Style.space(3)
        color: toggle.checked ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.55)
        Behavior on x {
          NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
        }
      }
    }
  }

  component SettingRow: Rectangle {
    id: row
    property string title: ""
    property string description: ""
    property bool checked: false
    property bool showToggle: true
    property string actionText: ""
    signal activated()
    signal action()

    implicitHeight: Style.space(46)
    radius: 2
    color: rowMouse.containsMouse ? Util.alpha(Commons.Color.accent, 0.06) : "transparent"
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.border, 0.12)

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton
      onClicked: if (row.showToggle) row.activated()
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)
        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          text: row.title
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }
        Text {
          textFormat: Text.PlainText
          visible: row.description !== ""
          Layout.fillWidth: true
          text: row.description
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
        }
      }

      Button {
        visible: row.actionText !== ""
        text: row.actionText
        bordered: true
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(3)
        onClicked: row.action()
      }

      EveToggle {
        visible: row.showToggle
        checked: row.checked
      }
    }
  }

  component KeyRow: Rectangle {
    id: keyRow
    property string keys: ""
    property string label: ""
    implicitHeight: Style.space(32)
    Layout.fillWidth: true
    radius: 2
    color: "transparent"
    border.width: 1
    border.color: Util.alpha(Commons.Color.popups.border, 0.12)

    RowLayout {
      id: keyLayout
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(10)
      Rectangle {
        id: keyCap
        Layout.preferredWidth: keyRow.keys.length * Math.ceil(Style.font.caption * 0.66) + Style.space(16)
        Layout.preferredHeight: Style.space(20)
        radius: 2
        color: Util.alpha(Commons.Color.background, 0.6)
        border.width: 1
        border.color: Util.alpha(Commons.Color.accent, 0.45)
        Text {
          textFormat: Text.PlainText
          anchors.fill: parent
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          wrapMode: Text.NoWrap
          text: keyRow.keys
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.4
        }
      }
      Text {
        textFormat: Text.PlainText
        Layout.fillWidth: true
        text: keyRow.label
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
    }
  }

  component PaneTitle: ColumnLayout {
    id: paneTitleRoot
    property string title: ""
    property string description: ""
    Layout.fillWidth: true
    spacing: Style.space(3)
    Text {
      textFormat: Text.PlainText
      text: paneTitleRoot.title
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: true
      font.letterSpacing: 0.5
    }
    Text {
      textFormat: Text.PlainText
      Layout.fillWidth: true
      text: paneTitleRoot.description
      color: Commons.Color.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      wrapMode: Text.WordWrap
      maximumLineCount: 3
    }
    Rectangle {
      Layout.fillWidth: true
      Layout.topMargin: Style.space(3)
      height: 1
      color: Util.alpha(Commons.Color.accent, 0.28)
    }
  }

  // ------------------------------------------------------------- settings
  function applySettings(text) {
    var cfg = {}
    try { cfg = JSON.parse(String(text || "{}")) } catch (e) {}
    var v = cfg && cfg.voices && typeof cfg.voices === "object" ? cfg.voices : {}
    var s = cfg && cfg.sounds && typeof cfg.sounds === "object" ? cfg.sounds : {}
    var t = cfg && cfg.targets && typeof cfg.targets === "object" ? cfg.targets : {}
    root.sWelcome = v.welcome === undefined ? true : v.welcome === true
    root.sShipComputer = v.shipComputer === true
    root.sWarpRumble = s.warpRumble === undefined ? true : s.warpRumble === true
    root.sTargetLockBeep = s.targetLockBeep === undefined ? true : s.targetLockBeep === true
    root.sNotificationChime = s.notificationChime === undefined ? true : s.notificationChime === true
    root.sTargetsEnabled = t.enabled === undefined ? true : t.enabled === true
    root.sTargetBrackets = t.brackets === undefined ? true : t.brackets === true
  }

  function writeSetting(key, value) {
    Util.execDetached([root.helper, "set", key, value ? "true" : "false"])
  }

  function toggleSetting(key) {
    switch (key) {
    case "voices.welcome":
      root.sWelcome = !root.sWelcome
      root.writeSetting(key, root.sWelcome)
      break
    case "voices.shipComputer":
      root.sShipComputer = !root.sShipComputer
      root.writeSetting(key, root.sShipComputer)
      break
    case "sounds.warpRumble":
      root.sWarpRumble = !root.sWarpRumble
      root.writeSetting(key, root.sWarpRumble)
      break
    case "sounds.targetLockBeep":
      root.sTargetLockBeep = !root.sTargetLockBeep
      root.writeSetting(key, root.sTargetLockBeep)
      break
    case "sounds.notificationChime":
      root.sNotificationChime = !root.sNotificationChime
      root.writeSetting(key, root.sNotificationChime)
      break
    case "targets.enabled":
      root.sTargetsEnabled = !root.sTargetsEnabled
      root.writeSetting(key, root.sTargetsEnabled)
      break
    case "targets.brackets":
      root.sTargetBrackets = !root.sTargetBrackets
      root.writeSetting(key, root.sTargetBrackets)
      break
    }
  }

  FileView {
    id: settingsFile
    path: root.settingsPath
    watchChanges: true
    printErrors: false
    onLoaded: root.applySettings(text())
    onFileChanged: reload()
    onLoadFailed: root.applySettings("")
  }

  // ---------------------------------------------------------- lifecycle
  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(String(payloadJson || "{}")) } catch (e) {}
    root.opened = true
    if (payload.section && root.sectionIndex(payload.section) >= 0) root.section = payload.section
    settingsFile.reload()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() { root.opened = false }

  function toggle(payloadJson) {
    if (root.opened) root.close()
    else root.open(payloadJson || "{}")
  }

  function sectionIndex(key) {
    for (var i = 0; i < root.sections.length; i++)
      if (root.sections[i].key === key) return i
    return -1
  }

  function moveSection(delta) {
    var i = root.sectionIndex(root.section)
    var n = root.sections.length
    root.section = root.sections[(i + delta + n) % n].key
  }

  function openPlugin(command) {
    root.close()
    Util.execDetached(command)
  }

  onOpenedChanged: if (opened) settingsFile.reload()

  ShellIpc {
    target: "nunix.evesettings"
    function open(payloadJson: string): string { root.open(payloadJson || "{}"); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string {
      return JSON.stringify({
        opened: root.opened,
        section: root.section,
        settings: {
          welcome: root.sWelcome, shipComputer: root.sShipComputer,
          warpRumble: root.sWarpRumble, targetLockBeep: root.sTargetLockBeep,
          notificationChime: root.sNotificationChime,
          targetsEnabled: root.sTargetsEnabled, brackets: root.sTargetBrackets
        }
      })
    }
  }

  // --------------------------------------------------------------- visuals
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "nunix-eve-settings"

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
          if (event.key === Qt.Key_Escape) {
            root.close(); event.accepted = true
          } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            root.moveSection(-1); event.accepted = true
          } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
            root.moveSection(1); event.accepted = true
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

        // Header.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(42)
          Layout.minimumHeight: Style.space(42)
          Layout.maximumHeight: Style.space(42)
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
            text: "META+ALT+E"
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.5
          }
        }

        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: 1
          Layout.bottomMargin: Style.space(10)
          color: Util.alpha(Commons.Color.accent, 0.3)
        }

        // Left category rail + right pane.
        RowLayout {
          Layout.fillWidth: true
          Layout.fillHeight: true
          spacing: Style.space(12)

          // Category rail, like an EVE skill group list.
          Rectangle {
            Layout.preferredWidth: Style.space(168)
            Layout.fillHeight: true
            Layout.maximumWidth: Style.space(168)
            color: Util.alpha(Commons.Color.background, 0.42)
            border.width: 1
            border.color: Util.alpha(Commons.Color.popups.border, 0.22)
            radius: 2

            Column {
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(2)

              Repeater {
                model: root.sections

                Rectangle {
                  required property var modelData
                  readonly property bool active: root.section === modelData.key
                  width: parent.width
                  height: Style.space(44)
                  radius: 2
                  color: active ? Util.alpha(Commons.Color.accent, 0.16) : (catMouse.containsMouse ? Util.alpha(Commons.Color.accent, 0.06) : "transparent")
                  border.width: 1
                  border.color: active ? Util.alpha(Commons.Color.accent, 0.65) : "transparent"

                  Rectangle {
                    visible: parent.active
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Style.space(2)
                    color: Commons.Color.accent
                  }

                  Row {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(8)
                    Text {
                      textFormat: Text.PlainText
                      anchors.verticalCenter: parent.verticalCenter
                      text: modelData.glyph
                      color: parent.parent.active ? Commons.Color.accent : Commons.Color.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body
                    }
                    Text {
                      textFormat: Text.PlainText
                      anchors.verticalCenter: parent.verticalCenter
                      text: modelData.label
                      color: parent.parent.active ? Commons.Color.popups.text : Commons.Color.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      font.bold: parent.parent.active
                      elide: Text.ElideRight
                      width: Style.space(108)
                    }
                  }

                  MouseArea {
                    id: catMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.section = modelData.key
                  }
                }
              }
            }
          }

          // Right content pane.
          Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            // Interface / Overview.
            ColumnLayout {
              anchors.fill: parent
              visible: root.section === "interface"
              spacing: Style.space(6)

              PaneTitle { title: strings.t("interface.title"); description: strings.t("interface.desc") }

              KeyRow { keys: "SUPER + TAB"; label: strings.t("key.overview") }
              KeyRow { keys: "SUPER + ALT + O"; label: strings.t("key.overviewExtra") }
              KeyRow { keys: "SUPER + ALT + J"; label: strings.t("key.chat") }
              KeyRow { keys: "SUPER + ALT + M"; label: strings.t("key.starmap") }
              KeyRow { keys: "SUPER + ALT + E"; label: strings.t("key.settings") }

              RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Style.space(4)
                spacing: Style.space(8)
                Button {
                  text: strings.t("action.openOverview")
                  bordered: true
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(10)
                  verticalPadding: Style.space(5)
                  onClicked: root.openPlugin(["omarchy-shell", "-q", "shell", "summon", "nunix.eveoverview", "{}"])
                }
                Button {
                  text: strings.t("action.openStarMap")
                  bordered: true
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(10)
                  verticalPadding: Style.space(5)
                  onClicked: root.openPlugin(["omarchy-shell", "-q", "shell", "summon", "nunix.evestarmap", "{}"])
                }
                Item { Layout.fillWidth: true }
              }
            }

            // Targets.
            ColumnLayout {
              anchors.fill: parent
              visible: root.section === "targets"
              spacing: Style.space(6)

              PaneTitle { title: strings.t("targets.title"); description: strings.t("targets.desc") }

              SettingRow {
                Layout.fillWidth: true
                title: strings.t("row.targetsEnabled.title")
                description: strings.t("row.targetsEnabled.desc")
                checked: root.sTargetsEnabled
                onActivated: root.toggleSetting("targets.enabled")
              }
              SettingRow {
                Layout.fillWidth: true
                title: strings.t("row.brackets.title")
                description: strings.t("row.brackets.desc")
                checked: root.sTargetBrackets
                onActivated: root.toggleSetting("targets.brackets")
              }
              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                Layout.topMargin: Style.space(4)
                text: strings.t("note.parked")
                color: Util.alpha(Commons.Color.muted, 0.8)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
              Item { Layout.fillHeight: true }
            }

            // Comms / Local chat.
            ColumnLayout {
              anchors.fill: parent
              visible: root.section === "comms"
              spacing: Style.space(6)

              PaneTitle { title: strings.t("comms.title"); description: strings.t("comms.desc") }

              KeyRow { keys: "SUPER + ALT + J"; label: strings.t("key.chat") }
              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: strings.t("note.pilots")
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: strings.t("note.notifications")
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
              RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Style.space(4)
                Button {
                  text: strings.t("action.openChat")
                  bordered: true
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(10)
                  verticalPadding: Style.space(5)
                  onClicked: root.openPlugin(["omarchy-shell", "notifications", "showHistory"])
                }
                Item { Layout.fillWidth: true }
              }
              Item { Layout.fillHeight: true }
            }

            // Ship computer / audio.
            ColumnLayout {
              anchors.fill: parent
              visible: root.section === "ship"
              spacing: Style.space(5)

              PaneTitle { title: strings.t("ship.title"); description: strings.t("ship.desc") }

              SettingRow {
                Layout.fillWidth: true
                title: strings.t("row.welcome.title")
                description: strings.t("row.welcome.desc")
                checked: root.sWelcome
                actionText: strings.t("action.test")
                onActivated: root.toggleSetting("voices.welcome")
                onAction: Util.execDetached([root.voiceHelper, "--force", "welcome"])
              }
              SettingRow {
                Layout.fillWidth: true
                title: strings.t("row.voices.title")
                description: strings.t("row.voices.desc")
                checked: root.sShipComputer
                onActivated: root.toggleSetting("voices.shipComputer")
              }
              SettingRow {
                Layout.fillWidth: true
                title: strings.t("row.warpSound.title")
                description: strings.t("row.warpSound.desc")
                checked: root.sWarpRumble
                onActivated: root.toggleSetting("sounds.warpRumble")
              }
              SettingRow {
                Layout.fillWidth: true
                title: strings.t("row.lockSound.title")
                description: strings.t("row.lockSound.desc")
                checked: root.sTargetLockBeep
                onActivated: root.toggleSetting("sounds.targetLockBeep")
              }
              SettingRow {
                Layout.fillWidth: true
                title: strings.t("row.notifySound.title")
                description: strings.t("row.notifySound.desc")
                checked: root.sNotificationChime
                onActivated: root.toggleSetting("sounds.notificationChime")
              }
            }

            // Star map.
            ColumnLayout {
              anchors.fill: parent
              visible: root.section === "starmap"
              spacing: Style.space(6)

              PaneTitle { title: strings.t("starmap.title"); description: strings.t("starmap.desc") }

              KeyRow { keys: "SUPER + ALT + M"; label: strings.t("key.starmap") }
              RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Style.space(4)
                Button {
                  text: strings.t("action.openStarMap")
                  bordered: true
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(10)
                  verticalPadding: Style.space(5)
                  onClicked: root.openPlugin(["omarchy-shell", "-q", "shell", "summon", "nunix.evestarmap", "{}"])
                }
                Item { Layout.fillWidth: true }
              }
              Item { Layout.fillHeight: true }
            }
          }
        }

        // Footer hints.
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: Style.space(26)
          Layout.minimumHeight: Style.space(26)
          Layout.maximumHeight: Style.space(26)
          Layout.topMargin: Style.space(6)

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
    }
  }
}
