import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Bar button beside the clock. No alarms: a dim alarm glyph. Some: the glyph,
// the next alarm's time and how many more, in the urgent color. Click opens a
// panel listing the upcoming alarms (each one can be deleted) above a form for
// a new one: what it is for, a time, Enter adds it. Alarms are one-off; the
// service rings them and drops them.
BarWidget {
  id: root
  moduleName: "abu.alarm"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("abu.alarm") : null
  readonly property var alarms: service ? service.alarms : []
  readonly property var nextAlarm: alarms.length > 0 ? alarms[0] : null
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)

  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent

  property bool popupOpen: false
  property int pickHour: 0
  property int pickMinute: 0
  property int presetMinutes: 0   // the quick choice last used, for its highlight
  property real now: Date.now()

  function close() { popupOpen = false }
  function hhmm(ms) { return new Date(ms).toLocaleTimeString(root.locale, "HH:mm") }
  function pad(n) { return (n < 10 ? "0" : "") + n }

  function setPick(ms) {
    var d = new Date(ms)
    pickHour = d.getHours()
    pickMinute = d.getMinutes()
  }

  function openPanel() {
    now = Date.now()
    // Default: half an hour from now, rounded up to five minutes.
    var d = new Date(now + 30 * 60 * 1000)
    d.setMinutes(Math.ceil(d.getMinutes() / 5) * 5, 0, 0)
    setPick(d.getTime())
    presetMinutes = 0
    noteField.text = ""
    popupOpen = true
  }

  // Next occurrence of the picked time: today, or tomorrow if it has passed.
  function pickedEpoch() {
    var d = new Date(now)
    d.setHours(pickHour, pickMinute, 0, 0)
    if (d.getTime() <= now) d.setDate(d.getDate() + 1)
    return d.getTime()
  }

  function isTomorrow(ms) { return new Date(ms).getDate() !== new Date(now).getDate() }

  function timeLeft(ms) {
    var mins = Math.max(1, Math.ceil((ms - now) / 60000))
    if (mins < 60) return strings.tn("left.min", mins).arg(Commons.I18n.formatNumber(mins))
    return strings.t("left.hm").arg(Commons.I18n.formatNumber(Math.floor(mins / 60)))
      .arg(Commons.I18n.formatNumber(mins % 60))
  }

  function usePreset(minutes) {
    now = Date.now()
    setPick(now + minutes * 60 * 1000)
    presetMinutes = minutes
  }

  function addAlarm() {
    now = Date.now()
    var at = presetMinutes > 0 ? now + presetMinutes * 60 * 1000 : pickedEpoch()
    if (service) service.add(at, noteField.text)
    noteField.text = ""
    presetMinutes = 0
    close()
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Timer {
    interval: 10000
    repeat: true
    running: root.popupOpen
    onTriggered: root.now = Date.now()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: !root.nextAlarm ? "\u{F0020}"
      : "\u{F0020} " + root.hhmm(root.nextAlarm.at) + (root.alarms.length > 1 ? " +" + (root.alarms.length - 1) : "")
    active: !!root.nextAlarm
    dimmed: !root.nextAlarm
    tooltipText: !root.nextAlarm ? strings.t("tooltip.off")
      : strings.t("tooltip.next").arg(root.hhmm(root.nextAlarm.at))
        + (root.nextAlarm.note ? "\n" + root.nextAlarm.note : "")
    onPressed: function(mouseButton) {
      if (root.popupOpen) root.close()
      else root.openPanel()
    }
  }

  // ── Pieces ─────────────────────────────────────────────────────────
  component Label: Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component Spinner: Column {
    id: spin
    property int value: 0
    property int modulo: 60
    property int step: 1
    signal picked(int value)
    function bump(delta) { spin.picked(((spin.value + delta) % spin.modulo + spin.modulo) % spin.modulo) }

    spacing: 0
    PanelActionButton {
      anchors.horizontalCenter: parent.horizontalCenter
      iconText: "\u{F0143}"
      foreground: root.fg
      onClicked: spin.bump(spin.step)
    }
    Label {
      anchors.horizontalCenter: parent.horizontalCenter
      text: root.pad(spin.value)
      font.pixelSize: Style.font.display
      font.bold: true
      WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(event) { spin.bump(event.angleDelta.y > 0 ? 1 : -1) }
      }
    }
    PanelActionButton {
      anchors.horizontalCenter: parent.horizontalCenter
      iconText: "\u{F0140}"
      foreground: root.fg
      onClicked: spin.bump(-spin.step)
    }
  }

  // ── Panel ──────────────────────────────────────────────────────────
  KeyboardPanel {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: noteField
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(12)

      Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: root.popupOpen
        onActivated: root.close()
      }

      // Header
      Item {
        width: parent.width
        height: Math.max(titleRow.implicitHeight, countLabel.implicitHeight)
        Row {
          id: titleRow
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)
          Label {
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{F0020}"
            color: root.accent
            font.pixelSize: Style.font.heading
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("popup.title")
            font.pixelSize: Style.font.title
            font.bold: true
          }
        }
        Label {
          id: countLabel
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: root.alarms.length > 0
            ? strings.tn("popup.count", root.alarms.length).arg(Commons.I18n.formatNumber(root.alarms.length))
            : ""
          opacity: 0.55
          font.pixelSize: Style.font.caption
        }
      }

      // Upcoming alarms
      Label {
        width: parent.width
        visible: root.alarms.length === 0
        text: strings.t("popup.empty")
        opacity: 0.55
        wrapMode: Text.WordWrap
      }

      Column {
        width: parent.width
        spacing: Style.space(6)
        visible: root.alarms.length > 0

        Repeater {
          model: root.alarms
          Rectangle {
            id: alarmRow
            required property var modelData
            width: parent.width
            height: rowContent.implicitHeight + Style.space(16)
            radius: Style.cornerRadius
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, rowHover.hovered ? 0.08 : 0.045)
            HoverHandler { id: rowHover }

            Row {
              id: rowContent
              anchors.left: parent.left
              anchors.right: deleteButton.left
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(14)

              Column {
                id: timeCol
                width: Style.space(100)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)
                Label {
                  text: root.hhmm(alarmRow.modelData.at)
                  font.pixelSize: Style.font.heading
                  font.bold: true
                }
                Label {
                  text: root.timeLeft(alarmRow.modelData.at)
                  opacity: 0.55
                  font.pixelSize: Style.font.caption
                }
              }

              Label {
                anchors.verticalCenter: parent.verticalCenter
                width: rowContent.width - timeCol.width - rowContent.spacing
                text: alarmRow.modelData.note || strings.t("popup.noNote")
                opacity: alarmRow.modelData.note ? 0.9 : 0.4
                font.italic: !alarmRow.modelData.note
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }
            }

            PanelActionButton {
              id: deleteButton
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              iconText: "\u{F0156}"
              tooltipText: strings.t("popup.delete")
              foreground: root.fg
              hoverColor: root.urgent
              opacity: rowHover.hovered ? 1 : 0.45
              onClicked: if (root.service) root.service.remove(alarmRow.modelData.id)
            }
          }
        }
      }

      PanelSeparator { width: parent.width; foreground: root.fg }

      // New alarm
      PanelSectionHeader {
        text: strings.t("popup.new")
        foreground: root.fg
      }

      TextField {
        id: noteField
        width: parent.width
        placeholderText: strings.t("popup.note")
        foreground: root.fg
        font.family: Style.font.family
        maximumLength: 300
        onAccepted: root.addAlarm()
      }

      Item {
        width: parent.width
        height: Math.max(picker.implicitHeight, presets.implicitHeight)

        Row {
          id: picker
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)
          Spinner {
            value: root.pickHour
            modulo: 24
            onPicked: function(v) { root.pickHour = v; root.presetMinutes = 0 }
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            text: ":"
            opacity: 0.5
            font.pixelSize: Style.font.display
            font.bold: true
          }
          Spinner {
            value: root.pickMinute
            step: 5
            onPicked: function(v) { root.pickMinute = v; root.presetMinutes = 0 }
          }
        }

        Grid {
          id: presets
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          columns: 2
          spacing: Style.space(6)
          Repeater {
            model: [15, 30, 60, 120]
            Button {
              required property int modelData
              width: Style.space(64)
              text: modelData < 60
                ? strings.t("preset.min").arg(Commons.I18n.formatNumber(modelData))
                : strings.t("preset.hour").arg(Commons.I18n.formatNumber(modelData / 60))
              bordered: true
              selected: root.presetMinutes === modelData
              foreground: root.fg
              fontSize: Style.font.caption
              onClicked: root.usePreset(modelData)
            }
          }
        }
      }

      Label {
        width: parent.width
        readonly property real at: root.presetMinutes > 0 ? root.now + root.presetMinutes * 60000 : root.pickedEpoch()
        text: strings.t(root.isTomorrow(at) ? "popup.ringsTomorrow" : "popup.rings")
          .arg(root.hhmm(at)).arg(root.timeLeft(at))
        opacity: 0.6
        font.pixelSize: Style.font.caption
        horizontalAlignment: Text.AlignHCenter
      }

      Button {
        width: parent.width
        text: strings.t("popup.add")
        iconText: "\u{F0415}"
        bordered: true
        selected: true
        foreground: root.fg
        onClicked: root.addAlarm()
      }
    }
  }
}
