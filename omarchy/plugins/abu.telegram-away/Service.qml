import QtQuick
import Quickshell
import Quickshell.Io

// Telegram Away mode. The state is one file, ~/.local/state/telegram-notify/away
// (exists = on), owned by bin/telegram-away. This service only reads it: once on
// load, and again when `telegram-away` calls `omarchy-shell telegramAway refresh`.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string stateFile: Quickshell.env("HOME") + "/.local/state/telegram-notify/away"
  property bool away: false
  property bool recheck: false   // a refresh came in while a check was running

  function refresh() {
    if (check.running) recheck = true
    else check.running = true
  }
  function toggle() { toggler.running = true }

  Component.onCompleted: refresh()

  Process {
    id: check
    command: ["test", "-e", root.stateFile]
    onExited: function(exitCode) {
      root.away = exitCode === 0
      if (root.recheck) { root.recheck = false; check.running = true }
    }
  }

  // The command writes the state, notifies and refreshes this service over IPC.
  Process {
    id: toggler
    command: ["telegram-away", "toggle"]
    onExited: root.refresh()
  }

  IpcHandler {
    target: "telegramAway"
    function refresh(): string { root.refresh(); return "ok" }
  }

  // T3 Code's server lives inside the desktop app, so 127.0.0.1:3773 listening
  // means T3 is open. The bar widget hides itself while it isn't.
  property bool t3Up: false
  Timer {
    interval: 5000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!t3Probe.running) t3Probe.running = true
  }
  Process {
    id: t3Probe
    command: ["sh", "-c", "ss -Htln 'sport = :3773' | grep -q ."]
    onExited: function(exitCode) { root.t3Up = exitCode === 0 }
  }
}
