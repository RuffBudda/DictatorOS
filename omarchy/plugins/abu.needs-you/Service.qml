import QtQuick
import Quickshell.Io

// Asks bin/needs-you every 3 s what is waiting for you. The script also sends the
// notification, once per item, so it stays right across shell restarts.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property var items: []   // [{ id, label, title, message }]

  function refresh() { if (!reader.running) reader.running = true }
  function run(args) {
    if (action.running) return
    action.command = ["needs-you"].concat(args)
    action.running = true
  }

  Timer {
    interval: 3000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Process {
    id: reader
    command: ["needs-you", "list", "--notify"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const next = JSON.parse(this.text).items
          if (JSON.stringify(next) !== JSON.stringify(root.items)) root.items = next
        } catch (e) { root.items = [] }
      }
    }
  }

  Process { id: action; onExited: root.refresh() }
}
