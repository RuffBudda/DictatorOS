import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Tree icon left of the clock: lit with a number, gently breathing, while T3
// delegates are running; dim when none are. Click opens the running threads with
// their running delegates nested under them, each with its model and a pulsing
// dot; click a row to open that thread in its own window (bin/t3-window). Data
// comes from the service (bin/t3-orch tree --running).
BarWidget {
  id: root
  moduleName: "abu.t3-orch"
  property bool t3Up: service ? service.t3Up : false
  visible: t3Up
  onT3UpChanged: if (!t3Up) root.close()
  implicitWidth: t3Up ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("abu.t3-orch") : null
  property int running: service ? service.running : 0
  readonly property var rows: service ? service.rows : []

  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent

  property bool popupOpen: false
  function close() { popupOpen = false }
  onPopupOpenChanged: if (service) service.panelOpen = popupOpen

  function statusColor(s) {
    if (s === "running") return root.accent
    if (s === "failed") return root.urgent
    return root.fg
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.running > 0 ? "\u{F04AA}   " + Commons.I18n.formatNumber(root.running) : "\u{F04AA}"
    active: root.running > 0
    dimmed: root.running === 0
    tooltipText: root.running > 0
      ? strings.tn("tooltip.running", root.running).arg(Commons.I18n.formatNumber(root.running))
      : strings.t("tooltip.none")
    onPressed: function(mouseButton) { root.popupOpen = !root.popupOpen }

    // Breathe while something runs. Constant motion, so linear-ish sine easing;
    // off when animations are off (Style.duration returns 0).
    SequentialAnimation on opacity {
      running: root.running > 0 && Style.duration(1000) > 0
      loops: Animation.Infinite
      onRunningChanged: if (!running) button.opacity = 1
      NumberAnimation { to: 0.5; duration: 1100; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: 1100; easing.type: Easing.InOutSine }
    }
  }

  component PulseDot: Rectangle {
    width: Style.space(7)
    height: width
    radius: width / 2
    color: root.accent
    SequentialAnimation on opacity {
      running: Style.duration(1000) > 0
      loops: Animation.Infinite
      NumberAnimation { to: 0.25; duration: 700; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
    }
    SequentialAnimation on scale {
      running: Style.duration(1000) > 0
      loops: Animation.Infinite
      NumberAnimation { to: 0.7; duration: 700; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(460))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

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
            text: "\u{F04AA}"
            color: root.accent
            font.pixelSize: Style.font.heading
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("popup.title")
            font.pixelSize: Style.font.title
            font.bold: true
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("popup.subtitle")
            opacity: 0.55
            font.pixelSize: Style.font.caption
          }
        }
        Label {
          id: countLabel
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: root.running > 0 ? strings.tn("popup.running", root.running).arg(Commons.I18n.formatNumber(root.running)) : ""
          color: root.accent
          font.pixelSize: Style.font.caption
        }
      }

      Label {
        width: parent.width
        visible: root.rows.length === 0
        text: !root.service || !root.service.loaded ? strings.t("popup.loading")
          : root.service.errorText !== "" ? root.service.errorText
          : strings.t("popup.empty")
        opacity: 0.55
        wrapMode: Text.WordWrap
      }

      Column {
        width: parent.width
        spacing: Style.space(2)
        visible: root.rows.length > 0

        Repeater {
          model: root.rows
          Rectangle {
            id: row
            required property var modelData
            readonly property bool isMore: modelData.more > 0
            width: parent.width
            height: rowContent.implicitHeight + Style.space(10)
            radius: Style.cornerRadius
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b,
                           !row.isMore && rowHover.hovered ? 0.08 : (row.modelData.depth === 0 ? 0.045 : 0))
            HoverHandler { id: rowHover; cursorShape: row.isMore ? Qt.ArrowCursor : Qt.PointingHandCursor }

            // A row that appears fades in and slides a few pixels, staggered by position.
            required property int index
            opacity: 0
            transform: Translate { id: slide; x: -Style.space(6) }
            Component.onCompleted: appear.start()
            ParallelAnimation {
              id: appear
              SequentialAnimation {
                PauseAnimation { duration: Style.duration(Math.min(row.index, 10) * 25) }
                ParallelAnimation {
                  NumberAnimation { target: row; property: "opacity"; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
                  NumberAnimation {
                    target: slide; property: "x"; to: 0; duration: Style.duration(180)
                    easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut
                  }
                }
              }
            }
            TapHandler {
              enabled: !row.isMore
              onTapped: { if (root.service) root.service.open(row.modelData.id); root.close() }
            }

            Row {
              id: rowContent
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: Style.space(10) + row.modelData.depth * Style.space(16)
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              Label {
                id: branch
                anchors.verticalCenter: parent.verticalCenter
                text: row.modelData.depth > 0 ? "└" : ""
                visible: row.modelData.depth > 0
                opacity: 0.35
              }

              Label {
                anchors.verticalCenter: parent.verticalCenter
                width: rowContent.width - (branch.visible ? branch.width + rowContent.spacing : 0)
                  - meta.width - rowContent.spacing
                text: row.isMore
                  ? strings.tn("popup.more", row.modelData.more).arg(Commons.I18n.formatNumber(row.modelData.more))
                  : row.modelData.title
                opacity: row.isMore ? 0.45 : (row.modelData.status === "done" || row.modelData.status === "stopped" ? 0.7 : 1)
                font.bold: row.modelData.depth === 0 && !row.isMore
                elide: Text.ElideRight
              }

              Row {
                id: meta
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)
                visible: !row.isMore
                Label {
                  anchors.verticalCenter: parent.verticalCenter
                  text: row.modelData.model
                  opacity: 0.55
                  font.pixelSize: Style.font.caption
                }
                Label {
                  anchors.verticalCenter: parent.verticalCenter
                  text: row.modelData.status === "running" ? strings.t("status.running") : ""   // only running matters here
                  color: root.statusColor(row.modelData.status)
                  opacity: row.modelData.status === "running" || row.modelData.status === "failed" ? 1 : 0.55
                  font.pixelSize: Style.font.caption
                }
                PulseDot {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: row.modelData.status === "running"
                }
              }
            }
          }
        }
      }

      Label {
        width: parent.width
        visible: root.service ? root.service.hiddenRows > 0 : false
        text: root.service ? strings.tn("popup.more", root.service.hiddenRows).arg(Commons.I18n.formatNumber(root.service.hiddenRows)) : ""
        opacity: 0.45
        font.pixelSize: Style.font.caption
      }

      Label {
        width: parent.width
        visible: root.rows.length > 0
        text: strings.t("popup.open")
        opacity: 0.45
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }
}
