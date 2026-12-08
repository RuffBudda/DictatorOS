import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Ui

// Silent one-off alarms. Owns the list and the red overlay; the bar widget only
// reads `alarms` and calls add()/remove(). The list lives in
// ~/.local/state/abu-alarm/alarm.json ({"alarms": [{"id", "at", "note"}]}) so it
// survives shell reloads and restarts, and writing that file from a script works
// too. Nothing repeats: an alarm is removed the moment it rings. While any are
// ringing, every screen is solid red until dismissed or snoozed. No sound.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/abu-alarm"
  readonly property int snoozeMinutes: 5
  readonly property int maxNoteLength: 300
  readonly property int maxAlarms: 50
  // An alarm missed while the machine was off still rings if it is this recent.
  readonly property int missedGraceMs: 6 * 60 * 60 * 1000

  property var alarms: []          // upcoming, sorted by time: [{ id, at, note }]
  property var ringingAlarms: []   // the ones on screen now
  readonly property bool ringing: ringingAlarms.length > 0
  readonly property bool armed: alarms.length > 0
  readonly property var next: armed ? alarms[0] : null

  property bool loaded: false
  property string lastWritten: ""

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function cleanNote(text) {
    return String(text || "").replace(/\s+/g, " ").trim().substring(0, maxNoteLength)
  }

  function sorted(list) {
    return list.slice().sort(function(a, b) { return a.at - b.at })
  }

  function add(epochMs, text) {
    var t = Math.floor(Number(epochMs) || 0)
    if (t <= Date.now() || alarms.length >= maxAlarms) return
    var id = String(Date.now()) + "-" + Math.floor(Math.random() * 1e6)
    alarms = sorted(alarms.concat([{ id: id, at: t, note: cleanNote(text) }]))
    save()
  }

  function remove(id) {
    alarms = alarms.filter(function(a) { return a.id !== id })
    save()
  }

  function dismiss() {
    ringingAlarms = []
  }

  function snooze() {
    var later = Date.now() + snoozeMinutes * 60 * 1000
    var again = ringingAlarms.map(function(a) { return { id: a.id, at: later, note: a.note } })
    ringingAlarms = []
    alarms = sorted(alarms.concat(again))
    save()
  }

  function check() {
    var now = Date.now()
    var due = alarms.filter(function(a) { return a.at <= now })
    if (due.length === 0) return
    alarms = alarms.filter(function(a) { return a.at > now })
    ringingAlarms = ringingAlarms.concat(due)
    save()
  }

  function save() {
    if (!loaded) return
    lastWritten = JSON.stringify({ alarms: alarms }, null, 2) + "\n"
    stateFile.setText(lastWritten)
  }

  function load(raw) {
    loaded = true
    if (raw === lastWritten) return   // our own write coming back
    lastWritten = raw
    var list = []
    try {
      var data = JSON.parse(raw)
      // Version 1 kept a single alarm: {"at", "note"}.
      var src = Array.isArray(data.alarms) ? data.alarms : (data.at ? [data] : [])
      for (var i = 0; i < src.length && list.length < maxAlarms; i++) {
        var t = Math.floor(Number(src[i].at) || 0)
        if (t <= 0 || t < Date.now() - missedGraceMs) continue
        list.push({ id: String(src[i].id || (t + "-" + i)), at: t, note: cleanNote(src[i].note) })
      }
    } catch (e) {
      console.warn("abu.alarm: could not read alarm.json: " + e)
    }
    alarms = sorted(list)
    check()
  }

  function hhmm(ms) { return new Date(ms).toLocaleTimeString(Qt.locale(I18n.formatLocale), "HH:mm") }

  // A once-a-second check while armed, rather than one long timer: wall-clock
  // time keeps moving through suspend, Qt timers don't.
  Timer {
    interval: 1000
    repeat: true
    running: root.armed
    triggeredOnStart: true
    onTriggered: root.check()
  }

  Process {
    running: true
    command: ["mkdir", "-p", root.stateDir]
    onExited: stateFile.reload()
  }

  FileView {
    id: stateFile
    path: root.stateDir + "/alarm.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.load(text())
    onLoadFailed: root.loaded = true
  }

  // ── The red screen ────────────────────────────────────────────────
  Variants {
    model: root.ringing ? Quickshell.screens : []

    PanelWindow {
      id: win
      required property var modelData
      screen: modelData

      // Only one surface can hold exclusive keyboard focus: the focused monitor's.
      readonly property bool primary: {
        var focused = Hyprland.focusedMonitor
        if (focused) return focused.name === modelData.name
        return Quickshell.screens.indexOf(modelData) === 0
      }
      readonly property bool single: root.ringingAlarms.length === 1

      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "abu-alarm"
      WlrLayershell.keyboardFocus: primary ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

      Rectangle {
        anchors.fill: parent
        color: "#d0101c"
        opacity: 0
        Component.onCompleted: opacity = 1
        Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

        // A slow breath of darker red so it reads as "going off", not as a frozen screen.
        Rectangle {
          anchors.fill: parent
          color: "#000000"
          opacity: 0
          SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: Style.duration(1000) > 0
            NumberAnimation { from: 0; to: 0.22; duration: 1400; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.22; to: 0; duration: 1400; easing.type: Easing.InOutSine }
          }
        }

        MouseArea { anchors.fill: parent }   // swallow clicks meant for windows below

        Item {
          anchors.fill: parent
          focus: true
          Component.onCompleted: forceActiveFocus()
          // Only Esc: a stray letter or Enter typed as it appears must not dismiss it.
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) root.dismiss()
            event.accepted = true
          }
        }

        Column {
          anchors.centerIn: parent
          width: parent.width - Style.space(96)
          spacing: Style.space(20)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Style.font.display
            text: strings.t("overlay.title")
            color: "#ffffff"
            font.family: Style.font.family
            font.pixelSize: Math.round(win.height * 0.14)
            font.bold: true
          }

          // What each alarm is for. One alarm: its note, large. Several: one line each, with its time.
          Repeater {
            model: root.ringingAlarms
            Text {
              required property var modelData
              width: parent.width
              textFormat: Text.PlainText
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
              maximumLineCount: win.single ? 4 : 2
              elide: Text.ElideRight
              visible: win.single ? modelData.note !== "" : true
              text: win.single ? modelData.note
                : root.hhmm(modelData.at) + "  ·  " + (modelData.note || strings.t("overlay.noNote"))
              color: "#ffffff"
              font.family: Style.font.family
              font.pixelSize: Math.round(win.height * (win.single ? 0.045 : 0.03))
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            visible: win.single
            text: win.single ? strings.t("overlay.since").arg(root.hhmm(root.ringingAlarms[0].at)) : ""
            color: "#ffffff"
            opacity: 0.75
            font.family: Style.font.family
            font.pixelSize: Style.font.displayLarge
          }

          Item { width: 1; height: Style.space(16) }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(16)

            Button {
              text: strings.t("overlay.dismiss")
              bordered: true
              foreground: "#ffffff"
              accent: "#ffffff"
              background: Qt.rgba(1, 1, 1, 0.14)
              fontSize: Style.font.heading
              horizontalPadding: Style.space(22)
              verticalPadding: Style.space(12)
              onClicked: root.dismiss()
            }
            Button {
              text: strings.t("overlay.snooze").arg(root.snoozeMinutes)
              bordered: true
              foreground: "#ffffff"
              accent: "#ffffff"
              background: Qt.rgba(1, 1, 1, 0.14)
              fontSize: Style.font.heading
              horizontalPadding: Style.space(22)
              verticalPadding: Style.space(12)
              onClicked: root.snooze()
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            text: strings.t("overlay.hint")
            color: "#ffffff"
            opacity: 0.6
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }
      }
    }
  }
}
