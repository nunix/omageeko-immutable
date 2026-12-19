import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// EVE Online ship-computer callouts driven by system events:
//  - lock/unlock  -> "Docking permission requested." / "Undocking."
//  - notification -> "Cynosural field detected." (with synthesized chime)
// Target-locked callouts live in nunix.evetargets where focus is tracked.
Item {
  id: root

  property var shell: null
  property bool initializedLockState: false
  property bool lastLocked: false
  property double lastNotifyAt: 0
  property double lastLockSoundAt: 0

  readonly property string voiceHelper: (Quickshell.env("HOME") || "") + "/.local/bin/eve-voice"

  function play(name) {
    if (!name) return
    Quickshell.execDetached([root.voiceHelper, name])
  }

  // ---------------------------------------------------------- lock state
  // Poll once a second with Omarchy's own lock-state probe (cheap, exit 0/1/2).
  Timer {
    interval: 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!lockProc.running) lockProc.running = true
  }

  Process {
    id: lockProc
    command: ["omarchy-hyprland-session-locked"]
    onExited: function(exitCode) {
      if (exitCode !== 0 && exitCode !== 1) return
      var locked = exitCode === 0
      if (!root.initializedLockState) {
        root.initializedLockState = true
        root.lastLocked = locked
        return
      }
      if (locked === root.lastLocked) return
      root.lastLocked = locked
      root.play(locked ? "docking-permission-requested" : "undocking")
    }
  }

  // ------------------------------------------------------- notifications
  // Listen for org.freedesktop.Notifications.Notify method calls on the
  // session bus; the daemon itself stays untouched.
  Process {
    id: notifyMonitor
    command: ["dbus-monitor", "--session", "interface='org.freedesktop.Notifications',member='Notify'"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        if (String(line).indexOf("member=Notify") === -1) return
        var now = Date.now()
        if (now - root.lastNotifyAt < 1800) return
        root.lastNotifyAt = now
        root.play("cynosural-field-detected")
      }
    }
    onExited: monitorRestart.restart()
  }

  Timer {
    id: monitorRestart
    interval: 2000
    repeat: false
    onTriggered: if (!notifyMonitor.running) notifyMonitor.running = true
  }

  ShellIpc {
    target: "nunix.evevoice"
    function ping(): string { return "ok" }
    function test(clip: string): string {
      var allowed = ["warp-drive-active", "undocking", "docking-permission-requested", "target-locked", "cynosural-field-detected", "welcome-captain"]
      if (allowed.indexOf(String(clip)) === -1) return "unknown"
      root.play(String(clip))
      return "ok"
    }
    function state(): string {
      return JSON.stringify({ lockStateInitialized: root.initializedLockState, locked: root.lastLocked })
    }
  }
}
