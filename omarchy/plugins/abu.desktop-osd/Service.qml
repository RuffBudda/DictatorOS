// Workspace number tile (Windows 11 style), top right. Appears briefly when a
// screen changes workspace while the top bar is hidden (SUPER+B); the bar
// already shows the number otherwise.
// Every monitor has workspaces 1-10 of its own, in blocks of ten (1-10, 11-20...),
// so the tile shows only on the screen that switched, numbered as in abu.workspaces.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons

Item {
  id: root
  property var shell: null
  property var manifest: null

  readonly property int showFor: 1500   // ms
  readonly property string barOffFlag: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
    + "/omarchy/toggles/bar-off"

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData
      screen: modelData

      // By name from the live list, so it recovers after a hotplug.
      readonly property var monitor: {
        const all = Hyprland.monitors.values
        for (let i = 0; i < all.length; i++)
          if (all[i].name === modelData.name) return all[i]
        return null
      }
      readonly property int workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
      property int lastId: -1
      property bool shown: false

      onWorkspaceIdChanged: {
        if (workspaceId <= 0 || workspaceId === lastId) return
        const first = lastId === -1   // start-up or hotplug, not a switch
        lastId = workspaceId
        if (first) return
        barCheck.running = false
        barCheck.running = true
      }

      Process {
        id: barCheck
        command: ["test", "-e", root.barOffFlag]
        onExited: function(code) {
          if (code !== 0) return   // bar is showing
          panel.shown = true
          hideTimer.restart()
        }
      }

      Timer { id: hideTimer; interval: root.showFor; onTriggered: panel.shown = false }

      visible: shown
      anchors { top: true; right: true }
      margins { top: Style.space(16); right: Style.space(16) }
      implicitWidth: tile.width
      implicitHeight: tile.height
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "abu-desktop-osd"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      mask: Region {}   // clicks pass straight through

      Rectangle {
        id: tile
        width: Style.space(64)
        height: width
        radius: Style.space(10)
        color: Qt.rgba(0.09, 0.09, 0.09, 0.92)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: String(panel.lastId % 10)   // workspace 10 reads "0", as in the bar
          color: Commons.Color.accent
          font.family: Style.font.menuFamily
          font.pixelSize: Style.space(30)
          font.weight: Font.DemiBold
        }
      }
    }
  }
}
