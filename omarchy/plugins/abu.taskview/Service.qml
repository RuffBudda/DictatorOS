pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons as Commons
import qs.Ui

Item {
  id: root
  property var shell: null
  property var manifest: null

  property bool shown: false
  property string keyboardScreen: ""
  property string selectedAddress: ""
  readonly property int slots: 10
  readonly property int gap: Commons.Style.space(12)
  readonly property int inset: Commons.Style.space(24)
  readonly property var outputs: Quickshell.screens
  readonly property string focusScreen: {
    for (const screen of root.outputs) {
      if (screen.name === root.keyboardScreen) return screen.name
    }
    return root.focusedScreenName()
  }

  function focusedScreenName(): string {
    const monitor = Hyprland.focusedMonitor
    for (const screen of root.outputs) {
      if (monitor && screen.name === monitor.name) return screen.name
    }
    return root.outputs.length ? root.outputs[0].name : ""
  }

  function slotOf(id: int): int {
    return (id - 1) % root.slots + 1
  }

  // The workspace's monitor is where its windows are displayed, including
  // workspaces that Omarchy temporarily moved after a monitor disconnected.
  readonly property var windows: {
    if (!root.shown) return []
    const groups = Array.from({ length: root.slots }, function() { return [] })
    const screenNames = root.outputs.map(function(screen) { return screen.name })
    for (const window of Hyprland.toplevels.values) {
      const workspace = window.workspace
      if (!workspace || workspace.id <= 0) continue
      const monitor = workspace.monitor || window.monitor
      if (!monitor || !screenNames.includes(monitor.name)) continue
      const slot = root.slotOf(workspace.id)
      groups[slot - 1].push({ window: window, address: window.address, monitor: monitor.name, slot: slot })
    }
    // (No Array.flatMap in this QML engine.)
    let all = []
    for (const group of groups) {
      group.sort(function(a, b) { return screenNames.indexOf(a.monitor) - screenNames.indexOf(b.monitor) })
      all = all.concat(group)
    }
    return all
  }

  function desktopsFor(monitorName: string, currentSlot: int): var {
    const desktops = Array.from({ length: root.slots }, function(_, index) {
      return { slot: index + 1, occupied: false, windows: [] }
    })
    for (const entry of root.windows) {
      const desktop = desktops[entry.slot - 1]
      desktop.occupied = true
      if (entry.monitor === monitorName) desktop.windows.push(entry)
    }
    return desktops.filter(function(desktop) { return desktop.occupied || desktop.slot === currentSlot })
  }

  readonly property var selection: {
    const selected = root.windows.find(function(entry) { return entry.address === root.selectedAddress })
    return selected || root.windows.find(function(entry) { return entry.monitor === root.focusScreen })
      || root.windows[0] || null
  }

  function open(): void {
    if (root.shown) return
    root.keyboardScreen = root.focusedScreenName()
    root.selectedAddress = Hyprland.activeToplevel?.address || ""
    root.shown = true
    root.refresh()
  }

  function close(): void {
    root.shown = false
    refreshTimer.stop()
  }

  function refresh(): void {
    Hyprland.refreshMonitors()
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  Connections {
    target: Hyprland
    enabled: root.shown
    function onRawEvent(event) {
      const name = event.name
      if (["monitoradded", "monitoraddedv2", "monitorremoved", "workspacev2",
           "moveworkspacev2", "changeworkspaceid"].includes(name)) refreshTimer.restart()
    }
  }

  Timer {
    id: refreshTimer
    interval: 50
    onTriggered: root.refresh()
  }

  function thumbnailColumns(screenWidth: int): int {
    return screenWidth >= Commons.Style.space(640) ? 2 : 1
  }

  function moveSelection(delta: int, vertical: bool): void {
    const current = root.selection
    if (!current) return
    const items = root.windows
    const index = items.indexOf(current)
    const screen = root.outputs.find(function(output) { return output.name === current.monitor })
    const rowStep = vertical && screen ? root.thumbnailColumns(screen.width) : 1
    const nextRow = items[index + delta * rowStep]
    const sameDesktop = nextRow && nextRow.slot === current.slot && nextRow.monitor === current.monitor
    const nextIndex = vertical && sameDesktop ? index + delta * rowStep : (index + delta + items.length) % items.length
    root.selectedAddress = items[nextIndex].address
  }

  function activate(slot: int, monitorName: string, address: string): void {
    if (!root.shown || slot < 1 || slot > root.slots) return
    const target = /^[a-zA-Z0-9_.:-]+$/.test(monitorName) ? '"' + monitorName + '"' : "nil"
    const hex = address.replace(/^0x/i, "")
    const windowSelector = /^[0-9a-f]+$/i.test(hex) ? '"address:0x' + hex + '"' : "nil"
    root.close()

    // Omarchy supplies the slot switch for one monitor. Apply it in one Lua
    // dispatch, ending on the chosen monitor so a tile click leaves focus there.
    Hyprland.dispatch(`(function()
      local target = ${target} or (hl.get_active_monitor() or {}).name
      local function focus_slot(name)
        hl.dispatch(o.workspaces.focus(${slot}, name))
      end
      for _, monitor in ipairs(hl.get_monitors()) do
        if not monitor.is_mirror and monitor.name ~= target then focus_slot(monitor.name) end
      end
      local monitor = target and hl.get_monitor(target)
      if monitor and not monitor.is_mirror then focus_slot(target) end
      local selector = ${windowSelector}
      local window = selector and hl.get_window(selector)
      if window then
        hl.dispatch(hl.dsp.focus({ window = window }))
        hl.dispatch(hl.dsp.window.bring_to_top())
      end
    end)`.replace(/\n\s*/g, " "))
  }

  function handleKey(event: var): bool {
    switch (event.key) {
    case Qt.Key_Escape:
      root.close()
      return true
    case Qt.Key_Return:
    case Qt.Key_Enter:
      if (root.selection) root.activate(root.selection.slot, root.selection.monitor, root.selection.address)
      return true
    case Qt.Key_Tab:
      root.moveSelection(event.modifiers & Qt.ShiftModifier ? -1 : 1, false)
      return true
    case Qt.Key_Backtab:
    case Qt.Key_Left:
      root.moveSelection(-1, false)
      return true
    case Qt.Key_Right:
      root.moveSelection(1, false)
      return true
    case Qt.Key_Up:
      root.moveSelection(-1, true)
      return true
    case Qt.Key_Down:
      root.moveSelection(1, true)
      return true
    default:
      if (event.key < Qt.Key_0 || event.key > Qt.Key_9) return false
      root.activate(event.key - Qt.Key_0 || root.slots, root.focusScreen, "")
      return true
    }
  }

  function iconFor(appId: string): url {
    const entry = appId ? DesktopEntries.heuristicLookup(appId) : null
    const icon = Quickshell.iconPath(entry?.icon || appId, true)
    return icon || Quickshell.iconPath("application-x-executable", true)
  }

  IpcHandler {
    target: "taskview"
    function toggle(): string {
      if (root.shown) root.close()
      else root.open()
      return "ok"
    }
    function open(): string { root.open(); return "ok" }
    function close(): string { root.close(); return "ok" }
  }

  Variants {
    model: root.shown ? root.outputs : []

    PanelWindow {
      id: panel
      required property var modelData
      readonly property string monitorName: modelData?.name || ""
      readonly property var monitor: Hyprland.monitors.values.find(function(candidate) {
        return candidate.name === panel.monitorName
      }) || null
      readonly property int activeId: monitor?.activeWorkspace?.id || 1
      readonly property int activeSlot: activeId > 0 ? root.slotOf(activeId) : 1
      readonly property bool takesKeyboard: monitorName === root.focusScreen
      readonly property var desktops: root.desktopsFor(monitorName, activeSlot)
      readonly property int columns: Math.max(1, Math.min(4, desktops.length,
        Math.floor((width - 2 * root.inset + root.gap) / (Commons.Style.space(270) + root.gap))))
      readonly property real tileWidth: Math.max(1, Math.min(Commons.Style.space(450),
        (width - 2 * root.inset - (columns - 1) * root.gap) / columns))

      screen: modelData
      visible: root.shown
      anchors { top: true; bottom: true; left: true; right: true }
      color: Commons.Color.menu.scrim
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "abu-taskview"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: takesKeyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

      Flickable {
        id: view
        anchors.fill: parent
        contentWidth: width
        contentHeight: Math.max(height, desktopGrid.implicitHeight + 2 * root.inset)
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        focus: panel.takesKeyboard
        Keys.onPressed: function(event) { event.accepted = root.handleKey(event) }

        MouseArea {
          width: view.contentWidth
          height: view.contentHeight
          onClicked: root.close()
        }

        Grid {
          id: desktopGrid
          columns: panel.columns
          spacing: root.gap
          x: (view.width - implicitWidth) / 2
          y: (view.contentHeight - implicitHeight) / 2
          verticalItemAlignment: Grid.AlignTop

          Repeater {
            model: panel.desktops

            BorderSurface {
              id: desktop
              required property var modelData
              readonly property bool current: modelData.slot === panel.activeSlot
              width: panel.tileWidth
              height: Math.max(Commons.Style.space(76), title.height + thumbs.implicitHeight + 3 * desktop.padding)
              padding: Commons.Style.space(12)
              radius: Commons.Style.cornerRadius
              color: Commons.Color.menu.background
              borderSpec: Commons.Border.surfaceSpec("menu", "border",
                current ? Commons.Color.menu.selectedText : Commons.Color.menu.border,
                Math.max(1, Commons.Style.space(current ? 2 : 1)))

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.activate(desktop.modelData.slot, panel.monitorName, "")
              }

              Text {
                id: title
                x: desktop.padding
                y: desktop.padding
                textFormat: Text.PlainText
                text: String(desktop.modelData.slot) + (desktop.current ? " · Current" : "")
                color: desktop.current ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                font.family: Commons.Style.font.menuFamily
                font.pixelSize: Commons.Style.font.title
              }

              Grid {
                id: thumbs
                x: desktop.padding
                y: title.y + title.height + desktop.padding
                columns: Math.max(1, Math.min(desktop.modelData.windows.length, root.thumbnailColumns(panel.width)))
                spacing: Commons.Style.space(8)

                Repeater {
                  model: desktop.modelData.windows

                  Rectangle {
                    id: card
                    required property var modelData
                    readonly property var window: modelData.window
                    readonly property var ipc: window?.lastIpcObject
                    readonly property string appId: window?.wayland?.appId || ipc?.["class"] || ipc?.initialClass || ""
                    readonly property bool selected: root.selection?.address === modelData.address
                    readonly property int margin: Commons.Style.space(6)
                    width: Math.max(1, (desktop.width - 2 * desktop.padding - (thumbs.columns - 1) * thumbs.spacing) / thumbs.columns)
                    height: Math.max(Commons.Style.space(80), Math.min(Commons.Style.space(170), width * 0.65))
                    radius: Commons.Style.cornerRadius
                    color: selected ? Commons.Color.menu.selectedBackground : "transparent"
                    border.width: selected ? Math.max(1, Commons.Style.space(2)) : 0
                    border.color: Commons.Color.menu.selectedText
                    clip: true

                    function reveal(): void {
                      if (!card.selected) return
                      const top = card.mapToItem(view.contentItem, 0, 0).y
                      if (top < view.contentY) view.contentY = top
                      else if (top + card.height > view.contentY + view.height)
                        view.contentY = top + card.height - view.height
                    }
                    onSelectedChanged: if (selected) Qt.callLater(card.reveal)
                    Component.onCompleted: if (selected) Qt.callLater(card.reveal)

                    ScreencopyView {
                      id: thumbnail
                      anchors { top: parent.top; left: parent.left; right: parent.right; bottom: caption.top; margins: card.margin }
                      captureSource: card.window?.wayland || null
                      live: true
                      opacity: hasContent ? 1 : 0
                    }

                    Item {
                      id: caption
                      x: card.margin
                      width: card.width - 2 * card.margin
                      y: thumbnail.hasContent ? card.height - height - card.margin : (card.height - height) / 2
                      height: Math.max(icon.height, windowTitle.implicitHeight)

                      Image {
                        id: icon
                        anchors.verticalCenter: parent.verticalCenter
                        width: Commons.Style.space(18)
                        height: width
                        source: root.iconFor(card.appId)
                        sourceSize.width: 64
                        sourceSize.height: 64
                        fillMode: Image.PreserveAspectFit
                      }

                      Text {
                        id: windowTitle
                        anchors { left: icon.right; right: parent.right; verticalCenter: parent.verticalCenter }
                        anchors.leftMargin: card.margin
                        textFormat: Text.PlainText
                        text: card.window?.title || card.ipc?.title || card.appId
                        color: card.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                        font.family: Commons.Style.font.menuFamily
                        font.pixelSize: Commons.Style.font.title
                        elide: Text.ElideRight
                      }
                    }

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.activate(card.modelData.slot, card.modelData.monitor, card.modelData.address)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
