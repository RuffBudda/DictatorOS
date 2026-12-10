import QtQuick
import Quickshell
import Quickshell.Io

// Polls bin/git-unmerged: `count` every minute, `fetch` (GitHub) every 10 minutes,
// `list` while the popup is open. Rows are flattened here: a header row per repo,
// then its branches. Replaced only when they change, so rows don't re-animate.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool panelOpen: false
  property int unmerged: 0
  property var rows: []          // [{ kind: "repo"|"branch", repo, path, name, ahead, behind, where, n, bots, bot }]
  property string errorText: ""
  property bool loaded: false

  function count() { if (!counter.running && !fetcher.running) counter.running = true }
  function list() { if (!lister.running) lister.running = true }

  function graph(path) {
    if (typeof path !== "string" || path.length === 0) return
    opener.command = ["xdg-terminal-exec", "--app-id=dictatoros.git-unmerged", "git-unmerged", "graph", path]
    opener.running = true
  }

  function readCount(text) {
    try {
      var r = JSON.parse(text)
      root.unmerged = r.error ? 0 : Math.max(0, Number(r.unmerged) || 0)
    } catch (e) { root.unmerged = 0 }
  }

  onPanelOpenChanged: if (panelOpen) list()

  Timer { interval: 60000; running: root.t3Up; repeat: true; triggeredOnStart: true; onTriggered: root.count() }
  Timer {
    interval: 600000; running: root.t3Up; repeat: true; triggeredOnStart: true
    onTriggered: if (!fetcher.running) fetcher.running = true
  }
  Timer { interval: 15000; running: root.panelOpen; repeat: true; onTriggered: root.list() }

  Process {
    id: counter
    command: ["git-unmerged", "count"]
    stdout: StdioCollector { onStreamFinished: root.readCount(this.text) }
  }

  Process {
    id: fetcher
    command: ["git-unmerged", "fetch"]
    stdout: StdioCollector { onStreamFinished: root.readCount(this.text) }
    onExited: if (root.panelOpen) root.list()
  }

  Process {
    id: lister
    command: ["git-unmerged", "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var r = JSON.parse(this.text)
          if (r.error) { root.errorText = String(r.error); root.rows = []; root.loaded = true; return }
          root.unmerged = Math.max(0, Number(r.unmerged) || 0)
          var out = []
          var repos = r.repos || []
          for (var i = 0; i < repos.length; i++) {
            var p = repos[i]
            // Real branches first, update-bot branches (not counted) after them.
            var bs = (p.branches || []).filter(function(b) { return !b.bot })
              .concat((p.branches || []).filter(function(b) { return b.bot }))
            var bots = (p.branches || []).length - (p.branches || []).filter(function(b) { return !b.bot }).length
            out.push({ kind: "repo", repo: String(p.name || ""), path: String(p.path || ""), name: String(p.default || ""),
                       ahead: 0, behind: 0, where: "", n: bs.length - bots, bots: bots, bot: false })
            for (var j = 0; j < bs.length; j++)
              out.push({ kind: "branch", repo: String(p.name || ""), path: String(p.path || ""), name: String(bs[j].name || ""),
                         ahead: Number(bs[j].ahead) || 0, behind: Number(bs[j].behind) || 0, where: String(bs[j].where || ""),
                         n: 0, bots: 0, bot: bs[j].bot === true })
          }
          if (JSON.stringify(out) !== JSON.stringify(root.rows)) root.rows = out
          root.errorText = ""
        } catch (e) { root.errorText = "Couldn't read your repos" }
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
