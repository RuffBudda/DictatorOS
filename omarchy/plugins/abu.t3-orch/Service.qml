import QtQuick
import Quickshell
import Quickshell.Io

// Polls bin/t3-orch. While the panel is closed: a cheap count every 10 s for the
// bar. While it is open: the running threads every 3 s (`tree --running`). Rows
// are flattened here so the widget only draws them, and replaced only when they
// change, so rows don't redraw (and re-animate) on every poll.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property int maxRows: 30
  property bool panelOpen: false
  property int running: 0
  property var rows: []          // [{ id, title, model, status, depth, more }]
  property int hiddenRows: 0
  property string errorText: ""
  property bool loaded: false

  function poll() {
    if (panelOpen) { if (!tree.running) tree.running = true }
    else if (!counter.running) counter.running = true
  }

  function open(id) {
    if (typeof id !== "string" || id.length === 0 || id.length > 300) return
    opener.command = ["t3-window", id]
    opener.running = true
  }

  function flatten(nodes, depth, out) {
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      out.push({ id: String(n.id || ""), title: String(n.title || ""), model: String(n.model || ""),
                 status: String(n.status || ""), depth: depth, more: 0 })
      flatten(n.children || [], depth + 1, out)
      if (n.more > 0) out.push({ id: "", title: "", model: "", status: "", depth: depth + 1, more: n.more })
    }
    return out
  }

  onPanelOpenChanged: poll()

  Timer {
    interval: root.panelOpen ? 3000 : 10000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.poll()
  }

  Process {
    id: counter
    command: ["t3-orch", "count"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var r = JSON.parse(this.text)
          root.running = r.error ? 0 : Math.max(0, Number(r.running) || 0)
        } catch (e) { root.running = 0 }
      }
    }
  }

  Process {
    id: tree
    command: ["t3-orch", "tree", "--running"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var r = JSON.parse(this.text)
          if (r.error) { root.errorText = String(r.error); root.rows = []; return }
          root.running = Math.max(0, Number(r.running) || 0)
          var all = root.flatten(r.roots || [], 0, [])
          if (r.more > 0) all.push({ id: "", title: "", model: "", status: "", depth: 0, more: r.more })
          root.hiddenRows = Math.max(0, all.length - root.maxRows)
          var next = all.slice(0, root.maxRows)
          if (JSON.stringify(next) !== JSON.stringify(root.rows)) root.rows = next
          root.errorText = ""
        } catch (e) { root.errorText = "Couldn't read T3's threads" }
        root.loaded = true
      }
    }
  }

  Process { id: opener }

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
