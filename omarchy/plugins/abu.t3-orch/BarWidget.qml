import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Robot in the bar: lit with a number while T3 delegates are running, dim when
// none are. Click opens today's threads with their delegates nested under them,
// each with its model and status; click a row to open that thread in its own
// window (bin/t3-window). Data comes from the service (bin/t3-orch).
BarWidget {
  id: root
  moduleName: "abu.t3-orch"
  implicitWidth: button.implicitWidth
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
    text: root.running > 0 ? "\u{F06A9} " + Commons.I18n.formatNumber(root.running) : "\u{F06A9}"
    active: root.running > 0
    dimmed: root.running === 0
    tooltipText: root.running > 0
      ? strings.tn("tooltip.running", root.running).arg(Commons.I18n.formatNumber(root.running))
      : strings.t("tooltip.none")
    onPressed: function(mouseButton) { root.popupOpen = !root.popupOpen }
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
            text: "\u{F06A9}"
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
                  text: row.modelData.status ? strings.t("status." + row.modelData.status) : ""
                  color: root.statusColor(row.modelData.status)
                  opacity: row.modelData.status === "running" || row.modelData.status === "failed" ? 1 : 0.55
                  font.pixelSize: Style.font.caption
                }
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: row.modelData.status === "running"
                  width: Style.space(6)
                  height: width
                  radius: width / 2
                  color: root.accent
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
