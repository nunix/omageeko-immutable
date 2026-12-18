import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Metrics.js" as Metrics

// One screen's EVE ship dock. The central circular HUD is the capacitor:
//   speed        = total I/O throughput (network + disk)
//   shield ring  = memory usage
//   armor ring   = CPU usage
//   hull ring    = temperature
// App slots orbit the capacitor like fitted module slots; click launches or
// focuses, right click opens the app menu, drag reorders the dock.
PanelWindow {
  id: window
  visible: window.present

  Binding { target: window.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: window.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

  property var dock: null

  readonly property var monitor: Hyprland.monitorFor(screen)
  readonly property var workspace: monitor ? monitor.activeWorkspace : null
  readonly property int workspaceId: workspace ? workspace.id : -1

  function currentFullscreenMode() {
    var mode = 0
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i]
      if (!toplevel.workspace || toplevel.workspace.id !== workspaceId) continue
      var ipc = toplevel.lastIpcObject
      mode = Math.max(mode, ipc && ipc.fullscreen ? ipc.fullscreen : 0)
    }
    return mode
  }
  readonly property int fullscreenMode: currentFullscreenMode()

  function currentOccupied() {
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (toplevels[i].workspace && toplevels[i].workspace.id === workspaceId) return true
    }
    return false
  }
  readonly property bool occupied: currentOccupied()

  readonly property bool present: !!dock && dock.visibility !== "off"
  readonly property bool shown: present && fullscreenMode < 2
  readonly property bool autohide: !!dock && (dock.visibility === "hidden" || fullscreenMode === 1 || (dock.visibility === "first-app" && occupied))

  property bool revealed: false
  property bool holdOpen: false
  readonly property bool menuOpen: menuItem !== null
  readonly property bool tucked: autohide && !(revealed || menuOpen || holdOpen)
  readonly property bool contentShown: shown && !tucked

  // ------------------------------------------------------------- geometry
  readonly property real uiScale: Math.max(0.85, Math.min(1.35, Style.fontScale))
  // Half-circle HUD: a dome of radius hudRadius with its flat base above the
  // bottom edge. Segmented shield/armour/hull bars follow the upper arc.
  readonly property real hudRadius: Math.round(132 * uiScale)
  readonly property int hudDiameter: Math.round(hudRadius * 2)
  readonly property int slotOuter: Math.round(46 * uiScale)
  readonly property int iconSize: Math.round(29 * uiScale)
  readonly property int topMargin: Math.round(6 * uiScale)
  readonly property int gap: Style.spacing.xs
  readonly property int menuRoom: Math.round(210 * uiScale)

  readonly property int slotCount: dock ? dock.itemModel.count : 0
  readonly property int bottomMargin: slotCount > 0 ? Math.round(slotOuter * 0.5 + 8 * uiScale) : Math.round(10 * uiScale)
  readonly property real baseOrbit: hudRadius + slotOuter * 0.5 + Math.round(8 * uiScale)
  readonly property real neededOrbit: {
    if (slotCount <= 1) return baseOrbit
    return (slotOuter + 4) / (2 * Math.sin(Math.PI / (2 * (slotCount - 1))))
  }
  readonly property real slotOrbit: Math.max(baseOrbit, neededOrbit)
  readonly property real slotSpacing: Math.max(slotOuter + 4, slotOrbit * Math.PI / Math.max(1, slotCount - 1))

  readonly property real bodyWidth: Math.max(hudDiameter + 16, slotCount > 0 ? 2 * (slotOrbit + slotOuter / 2) + 24 : 0)
  readonly property real bodyHeight: slotCount > 0
    ? topMargin + bottomMargin + slotOrbit + slotOuter / 2
    : topMargin + bottomMargin + hudRadius
  readonly property real hudCenterX: bodyWidth / 2
  readonly property real hudCenterY: bodyHeight - bottomMargin

  // Drag reorder state
  property int dragIndex: -1
  property int dropIndex: -1
  property real dragOffset: 0
  readonly property bool dragging: dragIndex >= 0

  // Context menu state
  property var menuItem: null
  property Item menuSlot: null

  function openMenu(item, slot) {
    window.menuItem = item
    window.menuSlot = slot
  }

  function closeMenu() {
    window.menuItem = null
    window.menuSlot = null
    if (window.autohide) hideTimer.restart()
  }

  onWorkspaceIdChanged: {
    if (window.shown && window.autohide) window.revealed = false
  }
  onShownChanged: {
    if (shown) return
    window.closeMenu()
    window.revealed = false
  }
  onFullscreenModeChanged: window.closeMenu()
  onDockChanged: window.closeMenu()

  Timer {
    id: hideTimer
    interval: 150
    onTriggered: {
      if (!bodyHover.hovered && !edgeHover.hovered && !window.menuOpen && !window.dragging && !window.holdOpen)
        window.revealed = false
    }
  }

  color: "transparent"
  WlrLayershell.namespace: "omarchy-dock"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: 0

  anchors {
    top: false
    bottom: true
    left: true
    right: true
  }

  implicitHeight: window.bodyHeight + window.menuRoom

  mask: Region {
    item: window.contentShown ? body : null
    Region { item: window.shown && window.autohide ? edgeTrigger : null }
    Region { item: menu.visible ? menu : null }
  }

  // The strip along the bottom edge that brings a hidden dock back.
  Item {
    id: edgeTrigger

    readonly property int margin: Math.round((window.slotOuter + window.gap) / 2)
    readonly property int depth: window.tucked ? Math.round(14 * window.uiScale) : window.bodyHeight + 20
    readonly property int length: window.bodyWidth + margin * 2

    visible: window.shown && window.autohide
    x: body.x - margin
    y: window.height - depth
    width: length
    height: depth
    z: 0

    HoverHandler {
      id: edgeHover
      onHoveredChanged: {
        if (hovered) window.revealed = true
        else hideTimer.restart()
      }
    }
  }

  HyprlandFocusGrab {
    active: window.menuOpen
    windows: [window]
    onCleared: window.closeMenu()
  }

  Item {
    id: body

    readonly property real tuckTarget: window.tucked ? window.bodyHeight + 8 : 0
    property real tuck: 0

    function placeTuck() {
      tuckMotion.stop()
      tuckMotion.to = tuckTarget
      tuckMotion.start()
    }

    width: window.bodyWidth
    height: window.bodyHeight
    x: Math.round((window.width - width) / 2)
    y: window.height - height + tuck
    z: 1

    onTuckTargetChanged: placeTuck()
    Component.onCompleted: tuck = tuckTarget
    onHeightChanged: if (tuck > tuckTarget) tuck = tuckTarget

    NumberAnimation {
      id: tuckMotion
      target: body
      property: "tuck"
      duration: Style.duration(tuckMotion.to > 0 ? 156 : 180)
      easing.type: Easing.OutCubic
    }

    HoverHandler {
      id: bodyHover
      onHoveredChanged: if (!hovered && window.autohide) hideTimer.restart()
    }

    // Orbit rail and ticks behind the slots.
    Canvas {
      id: backdropCanvas
      anchors.fill: parent
      z: 0
      renderStrategy: Canvas.Cooperative
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        if (window.slotCount <= 0) return
        var cx = window.hudCenterX
        var cy = window.hudCenterY
        var R = window.slotOrbit
        var accent = Commons.Color.accent
        var rOuter = R + window.slotOuter / 2 + Math.round(4 * window.uiScale)

        ctx.beginPath()
        ctx.arc(cx, cy, R, Math.PI, 2 * Math.PI)
        ctx.lineWidth = 1
        ctx.strokeStyle = Util.alpha(accent, 0.24)
        ctx.stroke()

        ctx.beginPath()
        ctx.arc(cx, cy, rOuter, Math.PI, 2 * Math.PI)
        ctx.lineWidth = 1
        ctx.strokeStyle = Util.alpha(accent, 0.10)
        ctx.stroke()

        // Ticks along the rail between the slots.
        for (var i = 0; i <= 24; i++) {
          var a = Math.PI + (i / 24) * Math.PI
          var long = i % 6 === 0
          var r1 = R + window.slotOuter / 2 + 2
          var r2 = r1 + (long ? 6 : 3) * window.uiScale
          ctx.beginPath()
          ctx.moveTo(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1)
          ctx.lineTo(cx + Math.cos(a) * r2, cy + Math.sin(a) * r2)
          ctx.lineWidth = 1
          ctx.strokeStyle = Util.alpha(accent, long ? 0.32 : 0.18)
          ctx.stroke()
        }
      }

      Connections {
        target: window
        function onSlotCountChanged() { backdropCanvas.requestPaint() }
      }
      Connections {
        target: Commons.Color
        function onAccentChanged() { backdropCanvas.requestPaint() }
      }
    }

    Repeater {
      id: appRepeater
      model: window.dock ? window.dock.itemModel : null
      delegate: AppSlot {}
    }

    // ------------------------------------------------------------- HUD
    Item {
      id: hud
      width: window.hudDiameter
      height: window.hudRadius
      x: window.hudCenterX - window.hudRadius
      y: window.hudCenterY - window.hudRadius
      z: 3
      scale: hudMouse.containsMouse ? 1.02 : 1
      transformOrigin: Item.Center

      Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

      Canvas {
        id: gaugeCanvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        function hullColor() {
          var t = window.dock ? window.dock.cpuTemp : -1
          if (t < 0) return "#6aba90"
          if (t >= 82) return "#c85555"
          if (t >= 68) return "#d8b36a"
          return "#6aba90"
        }

        function roundedRect(ctx, x, y, w, h, r) {
          r = Math.min(r, w / 2, h / 2)
          ctx.beginPath()
          ctx.moveTo(x + r, y)
          ctx.lineTo(x + w - r, y)
          ctx.quadraticCurveTo(x + w, y, x + w, y + r)
          ctx.lineTo(x + w, y + h - r)
          ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h)
          ctx.lineTo(x + r, y + h)
          ctx.quadraticCurveTo(x, y + h, x, y + h - r)
          ctx.lineTo(x, y + r)
          ctx.quadraticCurveTo(x, y, x + r, y)
          ctx.closePath()
        }

        // A ring of small rounded-rectangle segments along the upper arc.
        function drawSegments(ctx, cx, cy, radius, pct, color, thickness, count) {
          var gap = Math.round(3.2 * window.uiScale * 10) / 10
          var pitch = Math.PI * radius / count
          var len = Math.max(2.5, pitch - gap)
          var clamped = Math.max(0, Math.min(100, pct)) / 100
          var corner = Math.min(Math.round(1.5 * window.uiScale * 10) / 10, thickness / 2)
          for (var i = 0; i < count; i++) {
            var a = Math.PI + ((i + 0.5) / count) * Math.PI
            var active = ((i + 0.5) / count) <= clamped
            ctx.save()
            ctx.translate(cx + Math.cos(a) * radius, cy + Math.sin(a) * radius)
            ctx.rotate(a + Math.PI / 2)
            roundedRect(ctx, -len / 2, -thickness / 2, len, thickness, corner)
            ctx.fillStyle = Util.alpha(color, active ? 0.96 : 0.18)
            ctx.fill()
            ctx.restore()
          }
        }

        onPaint: {
          var ctx = getContext("2d")
          ctx.reset()
          var w = width
          var h = height
          var cx = w / 2
          var cy = h
          var r = window.hudRadius
          var s = window.uiScale
          var accent = Commons.Color.accent
          var fg = Commons.Color.foreground
          var bg = "#0a0d11"

          // Half-disc capacitor plate.
          ctx.beginPath()
          ctx.arc(cx, cy, r - 2, Math.PI, 2 * Math.PI)
          ctx.closePath()
          ctx.fillStyle = Util.alpha(bg, 0.84)
          ctx.fill()

          // Dome rim arc.
          ctx.beginPath()
          ctx.arc(cx, cy, r - 2, Math.PI, 2 * Math.PI)
          ctx.lineWidth = 1.5
          ctx.strokeStyle = Util.alpha(accent, 0.62)
          ctx.stroke()

          // Flat base line.
          ctx.beginPath()
          ctx.moveTo(cx - r + Math.round(7 * s), cy)
          ctx.lineTo(cx + r - Math.round(7 * s), cy)
          ctx.lineWidth = 1.5
          ctx.strokeStyle = Util.alpha(accent, 0.42)
          ctx.stroke()

          // Inner bevel arc.
          ctx.beginPath()
          ctx.arc(cx, cy, r - Math.round(7 * s), Math.PI, 2 * Math.PI)
          ctx.lineWidth = 1
          ctx.strokeStyle = Util.alpha(accent, 0.15)
          ctx.stroke()

          // Compass ticks along the rim.
          for (var i = 0; i <= 12; i++) {
            var a = Math.PI + (i / 12) * Math.PI
            var long = i % 3 === 0
            var r1 = r - 2
            var r2 = r1 - (long ? 6 : 3) * s
            ctx.beginPath()
            ctx.moveTo(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1)
            ctx.lineTo(cx + Math.cos(a) * r2, cy + Math.sin(a) * r2)
            ctx.lineWidth = 1
            ctx.strokeStyle = Util.alpha(accent, long ? 0.62 : 0.30)
            ctx.stroke()
          }

          // Three segmented arcs: shield (memory), armour (CPU), hull (temp).
          var dock = window.dock
          var thickness = Math.max(3, Math.round(4.5 * s))
          drawSegments(ctx, cx, cy, r - 15 * s, dock ? dock.shieldPct : 0, "#5fa8bc", thickness, 30)
          drawSegments(ctx, cx, cy, r - 28 * s, dock ? dock.armorPct : 0, "#d09050", thickness, 30)
          drawSegments(ctx, cx, cy, r - 41 * s, dock ? dock.hullPct : 0, hullColor(), thickness, 30)

          // Top index marker.
          ctx.beginPath()
          ctx.moveTo(cx, cy - r + 3 * s)
          ctx.lineTo(cx - 4 * s, cy - r + 9 * s)
          ctx.lineTo(cx + 4 * s, cy - r + 9 * s)
          ctx.closePath()
          ctx.fillStyle = Util.alpha(fg, 0.85)
          ctx.fill()
        }

        Connections {
          target: window.dock
          function onShieldPctChanged() { gaugeCanvas.requestPaint() }
          function onArmorPctChanged() { gaugeCanvas.requestPaint() }
          function onHullPctChanged() { gaugeCanvas.requestPaint() }
          function onCpuUsageChanged() { gaugeCanvas.requestPaint() }
          function onMemPctChanged() { gaugeCanvas.requestPaint() }
          function onCpuTempChanged() { gaugeCanvas.requestPaint() }
        }
        Connections {
          target: Commons.Color
          function onAccentChanged() { gaugeCanvas.requestPaint() }
          function onForegroundChanged() { gaugeCanvas.requestPaint() }
        }
      }

      MouseArea {
        id: hudMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          window.closeMenu()
          if (window.dock) window.dock.openApps()
        }
      }

      // Text overlay in the half-circle capacitor.
      Item {
        id: hudText
        anchors.fill: parent

        readonly property string modeLabel: window.dock && window.dock.speedMode === "disk"
          ? strings.t("hud.disk") : strings.t("hud.net")
        readonly property var speedParts: {
          var rate = window.dock ? window.dock.selectedRate : 0
          var mb = Math.max(0, rate) / (1024 * 1024)
          return {
            value: Commons.I18n.formatNumber(mb, mb < 10 ? 2 : 1),
            unit: "MB/s"
          }
        }
        readonly property color hullTextColor: {
          var t = window.dock ? window.dock.cpuTemp : -1
          if (t < 0 || t < 68) return "#6aba90"
          if (t < 82) return "#d8b36a"
          return "#c85555"
        }
        MouseArea {
          id: speedToggleArea
          x: Math.round(hudText.width / 2 - 85 * window.uiScale)
          y: Math.round(window.hudRadius * 0.33)
          width: Math.round(170 * window.uiScale)
          height: Math.round(window.hudRadius * 0.42)
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton
          cursorShape: Qt.PointingHandCursor
          onClicked: if (window.dock) window.dock.toggleSpeedMode()
        }

        Text {
          id: speedCaption
          anchors.horizontalCenter: parent.horizontalCenter
          y: Math.round(window.hudRadius * 0.386)
          textFormat: Text.PlainText
          text: "‹ " + hudText.modeLabel + " ›"
          color: speedToggleArea.containsMouse ? Commons.Color.foreground : Util.alpha(Commons.Color.accent, 0.96)
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Math.round(10 * window.uiScale))
          font.letterSpacing: 1.0
          font.bold: true
        }

        Item {
          id: speedGroup
          anchors.horizontalCenter: parent.horizontalCenter
          y: Math.round(window.hudRadius * 0.492)
          width: valueText.implicitWidth + Math.round(3 * window.uiScale) + unitText.implicitWidth
          height: valueText.implicitHeight

          Text {
            id: valueText
            x: 0
            y: 0
            textFormat: Text.PlainText
            text: hudText.speedParts.value
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Math.max(18, Math.round(26 * window.uiScale))
            font.bold: true
          }
          Text {
            id: unitText
            x: valueText.implicitWidth + Math.round(3 * window.uiScale)
            anchors.baseline: valueText.baseline
            textFormat: Text.PlainText
            text: hudText.speedParts.unit
            color: Util.alpha(Commons.Color.foreground, 0.80)
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Math.round(10 * window.uiScale))
          }
        }

        Item {
          id: statsBox
          anchors.horizontalCenter: parent.horizontalCenter
          y: Math.round(window.hudRadius * 0.76)
          width: Math.max(topStatsRow.implicitWidth, tempStatsRow.implicitWidth)
          height: topStatsRow.implicitHeight + Math.round(1 * window.uiScale) + tempStatsRow.implicitHeight

          Row {
            id: topStatsRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Math.round(10 * window.uiScale)
            Text {
              textFormat: Text.PlainText
              text: "MEM " + (window.dock ? window.dock.fmtPct(window.dock.memPct) : "–")
              color: "#7cc0d2"
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Math.round(10 * window.uiScale))
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: "CPU " + (window.dock ? window.dock.fmtPct(window.dock.cpuUsage) : "–")
              color: "#e3a564"
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Math.round(10 * window.uiScale))
              font.bold: true
            }
          }
          Row {
            id: tempStatsRow
            anchors.horizontalCenter: parent.horizontalCenter
            y: topStatsRow.implicitHeight + Math.round(1 * window.uiScale)
            Text {
              textFormat: Text.PlainText
              text: "TEMP " + (window.dock ? window.dock.fmtTemp(window.dock.cpuTemp) : "–")
              color: hudText.hullTextColor
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Math.round(10 * window.uiScale))
              font.bold: true
            }
          }
        }
      }
    }
  }

  // ------------------------------------------------------------ app slots
  component Slot: Item {
    id: slot
    property bool hovered: mouse.containsMouse
    property alias mouse: mouse

    width: window.slotOuter
    height: window.slotOuter

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    }
  }

  component AppSlot: Slot {
    id: appSlot

    required property int index
    required property string key
    readonly property var modelData: window.dock ? window.dock.itemFor(key) : null
    readonly property bool launching: !!window.dock && window.dock.isLaunching(key)
    readonly property bool running: !!modelData && modelData.windows.length > 0
    readonly property bool activeWin: {
      if (!modelData) return false
      for (var i = 0; i < modelData.windows.length; i++) {
        if (modelData.windows[i].toplevel.activated) return true
      }
      return false
    }
    readonly property bool lifted: window.dragIndex === index
    property point pressPoint
    property bool dragged: false
    property real pulse: 1

    readonly property real angleDeg: window.slotCount <= 1 ? 270 : 180 + index * 180 / Math.max(1, window.slotCount - 1)
    readonly property real angleRad: angleDeg * Math.PI / 180

    x: Math.round(window.hudCenterX + window.slotOrbit * Math.cos(angleRad) - width / 2 + (lifted ? window.dragOffset : 0))
    y: Math.round(window.hudCenterY + window.slotOrbit * Math.sin(angleRad) - height / 2)
    z: lifted ? 6 : 2

    function bodyPoint(event) {
      return appSlot.mapToItem(body, event.x, event.y)
    }

    mouse.onPressed: function(event) {
      appSlot.dragged = false
      if (event.button === Qt.LeftButton) appSlot.pressPoint = appSlot.bodyPoint(event)
    }

    mouse.onPositionChanged: function(event) {
      if (!(appSlot.mouse.pressedButtons & Qt.LeftButton)) return
      var point = appSlot.bodyPoint(event)
      var dx = point.x - appSlot.pressPoint.x
      if (!appSlot.dragged && Math.abs(dx) > Style.space(5)) {
        appSlot.dragged = true
        window.closeMenu()
        window.dragIndex = appSlot.index
        window.dropIndex = appSlot.index
      }
      if (!appSlot.dragged || !appSlot.lifted) return
      window.dragOffset = dx
      window.dropIndex = Math.max(0, Math.min(window.slotCount - 1, appSlot.index + Math.round(dx / window.slotSpacing)))
    }

    mouse.onReleased: function(event) {
      if (!appSlot.dragged || !appSlot.lifted) return
      var from = window.dragIndex
      var to = window.dropIndex
      window.dragIndex = -1
      window.dropIndex = -1
      window.dragOffset = 0
      if (window.dock) window.dock.moveItem(from, to)
    }

    mouse.onCanceled: {
      window.dragIndex = -1
      window.dropIndex = -1
      window.dragOffset = 0
    }

    mouse.onClicked: function(event) {
      if (appSlot.dragged) {
        appSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openMenu(appSlot.modelData, appSlot)
        return
      }
      window.closeMenu()
      if (event.button === Qt.MiddleButton) window.dock.launch(appSlot.modelData)
      else window.dock.activate(appSlot.modelData)
    }

    Canvas {
      id: socketCanvas
      anchors.fill: parent
      renderStrategy: Canvas.Cooperative
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()

      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var s = Math.min(width, height)
        var cx = s / 2
        var cy = s / 2
        var rad = s / 2 - 2
        var accent = Commons.Color.accent

        ctx.beginPath()
        ctx.arc(cx, cy, rad, 0, 2 * Math.PI)
        ctx.fillStyle = Util.alpha("#0a0d11", 0.78)
        ctx.fill()

        // Base socket ring.
        ctx.lineWidth = 1.4
        ctx.strokeStyle = Util.alpha(accent, appSlot.hovered || appSlot.lifted ? 0.95 : 0.36)
        ctx.stroke()

        ctx.beginPath()
        ctx.arc(cx, cy, rad - 4.5, 0, 2 * Math.PI)
        ctx.lineWidth = 1
        ctx.strokeStyle = Util.alpha(accent, appSlot.hovered ? 0.45 : 0.18)
        ctx.stroke()

        // Module socket notches at 8 compass points.
        for (var i = 0; i < 8; i++) {
          var a = i * Math.PI / 4
          ctx.beginPath()
          ctx.moveTo(cx + Math.cos(a) * (rad - 3), cy + Math.sin(a) * (rad - 3))
          ctx.lineTo(cx + Math.cos(a) * (rad - 0.5), cy + Math.sin(a) * (rad - 0.5))
          ctx.lineWidth = 1
          ctx.strokeStyle = Util.alpha(accent, appSlot.hovered ? 0.8 : 0.38)
          ctx.stroke()
        }

        // SUSE green rim around open apps; brighter and thicker when active.
        if (appSlot.running) {
          ctx.beginPath()
          ctx.arc(cx, cy, rad - 1.2, 0, 2 * Math.PI)
          ctx.lineWidth = appSlot.activeWin ? 2.9 : 2.1
          ctx.strokeStyle = Util.alpha("#30ba78", appSlot.activeWin ? 1.0 : (appSlot.hovered ? 0.95 : 0.86))
          ctx.stroke()
        }
      }

      Connections {
        target: appSlot
        function onHoveredChanged() { socketCanvas.requestPaint() }
        function onRunningChanged() { socketCanvas.requestPaint() }
        function onActiveWinChanged() { socketCanvas.requestPaint() }
        function onLiftedChanged() { socketCanvas.requestPaint() }
      }
      Connections {
        target: Commons.Color
        function onAccentChanged() { socketCanvas.requestPaint() }
      }
    }

    AppIcon {
      anchors.centerIn: parent
      width: window.iconSize
      height: window.iconSize
      source: window.dock && appSlot.modelData ? window.dock.iconFor(appSlot.modelData) : ""
      opacity: appSlot.launching ? appSlot.pulse : 1
      scale: appSlot.hovered || appSlot.lifted ? 1.13 : 1

      Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }

    SequentialAnimation {
      running: appSlot.launching && !Style.reduceMotion
      loops: Animation.Infinite
      onRunningChanged: if (!running) appSlot.pulse = 1

      NumberAnimation { target: appSlot; property: "pulse"; from: 1; to: 0.7; duration: Style.duration(500); easing.type: Easing.InOutSine }
      NumberAnimation { target: appSlot; property: "pulse"; to: 1; duration: Style.duration(500); easing.type: Easing.InOutSine }
    }
  }

  component AppIcon: Item {
    id: appIcon

    property url source

    function reveal() {
      if (current.status !== Image.Loading && previous.source.toString() !== "") fadeIn.restart()
    }

    onSourceChanged: {
      fadeIn.stop()
      if (current.status === Image.Ready) previous.source = current.source
      current.opacity = previous.source.toString() !== "" ? 0 : 1
      current.source = appIcon.source
      appIcon.reveal()
    }
    Component.onCompleted: current.source = appIcon.source

    Image {
      id: previous
      anchors.fill: parent
      sourceSize: current.sourceSize
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
    }

    Image {
      id: current
      anchors.fill: parent
      sourceSize: Qt.size(window.iconSize * 2, window.iconSize * 2)
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
      onStatusChanged: appIcon.reveal()
    }

    NumberAnimation {
      id: fadeIn
      target: current
      property: "opacity"
      to: 1
      duration: Style.duration(250)
      easing.type: Easing.OutCubic
      onFinished: previous.source = ""
    }
  }

  // ------------------------------------------------------------ app menu
  BorderSurface {
    id: menu

    readonly property var item: window.menuItem
    readonly property bool hasEntry: !!item && !!window.dock && !!window.dock.entryFor(item)
    readonly property bool running: !!item && item.windows.length > 0

    visible: window.contentShown && !!window.menuItem
    width: Math.max(Style.space(150), menuColumn.implicitWidth) + padding * 2
    height: menuColumn.implicitHeight + padding * 2
    x: {
      var center = window.menuSlot
        ? window.menuSlot.mapToItem(window.contentItem, window.menuSlot.width / 2, 0).x
        : window.width / 2
      return Math.max(Style.spacing.lg, Math.min(window.width - width - Style.spacing.lg, center - width / 2))
    }
    y: Math.max(Style.spacing.sm, body.y - height - Style.spacing.xs)
    z: 10
    radius: Style.cornerRadius
    color: Commons.Color.popups.background
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
    padding: Style.spacing.sm

    Column {
      id: menuColumn
      x: menu.contentLeftInset
      y: menu.contentTopInset
      width: menu.width - menu.contentLeftInset - menu.contentRightInset

      PopupMenuRow {
        visible: menu.hasEntry && menu.running
        text: Commons.I18n.t("dock.newWindow")
        onTriggered: {
          window.dock.launch(menu.item)
          window.closeMenu()
        }
      }

      PopupMenuRow {
        visible: menu.hasEntry
        text: menu.item && menu.item.pinned ? Commons.I18n.t("dock.removeFromDock") : Commons.I18n.t("dock.keepInDock")
        onTriggered: {
          window.dock.setPinned(menu.item.key, !menu.item.pinned)
          window.closeMenu()
        }
      }

      PopupMenuRow {
        visible: menu.running
        text: Commons.I18n.t("dock.quit")
        onTriggered: {
          window.dock.quit(menu.item)
          window.closeMenu()
        }
      }
    }
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }
}
