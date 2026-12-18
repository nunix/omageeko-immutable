import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// omageeko: staged-snapshot reboot indicator (SLES Immutable).
// Nightly transactional-update stages SLE updates without rebooting (REBOOT_METHOD=none);
// this icon appears beside the clock while the boot default differs from the booted
// snapshot, and lets the user choose when to restart (like Aeon's reboot notice).
BarWidget {
  id: root
  moduleName: "nunix.reboot"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property string pendingSnapshot: ""
  property bool popupOpen: false

  readonly property string script: decodeURIComponent(String(Qt.resolvedUrl("reboot-pending")).replace(/^file:\/\//, ""))

  function refresh() {
    if (!checkProc.running) checkProc.running = true
  }

  function close() { popupOpen = false }

  visible: pendingSnapshot !== "" || popupOpen
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  ShellIpc {
    target: "nunix.reboot"

    function refresh(): void {
      root.broadcast("refresh")
    }
  }

  Process {
    id: checkProc
    command: [root.script]
    stdout: StdioCollector {
      id: checkOut
      waitForEnd: true
    }
    onExited: function(exitCode) {
      var snap = exitCode === 0 ? String(checkOut.text || "").trim() : ""
      var next = /^[0-9]+$/.test(snap) ? snap : ""
      root.pendingSnapshot = next
      if (next === "") root.close()
    }
  }

  // A nightly snapshot lands while the session may stay open; check on start
  // and every five minutes (same cadence as session restore).
  Timer {
    interval: 300000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰜉"
    slotSize: Style.bar.statusSlot
    tooltipText: root.popupOpen ? "" : strings.t("tooltip").arg(root.pendingSnapshot)

    onPressed: function(b) {
      if (root.popupOpen) root.close()
      else if (b === Qt.LeftButton) root.popupOpen = true
      else root.refresh()
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      anchors.fill: parent
      spacing: Style.space(10)

      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: root.bar ? root.bar.foreground : Commons.Color.foreground
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
        width: parent.width
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("body").arg(root.pendingSnapshot)
        color: Qt.darker(root.bar ? root.bar.foreground : Commons.Color.foreground, 1.3)
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
        width: parent.width
        wrapMode: Text.Wrap
      }

      Row {
        spacing: Style.space(6)

        Button {
          text: strings.t("action.reboot")
          bordered: true
          onClicked: {
            root.close()
            if (root.bar) root.bar.run("omarchy-system reboot")
          }
        }

        Button {
          text: strings.t("action.later")
          bordered: true
          onClicked: root.close()
        }
      }
    }
  }
}
