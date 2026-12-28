import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Branch icon left of the clock with the number of branches not merged into main
// on GitHub, across your T3 projects and ~/dotfiles. Dim at 0, hidden while T3 is
// closed. Click: the branches by repo, each with ahead/behind and where it lives.
// Click a repo or branch: its graph in a terminal (bin/git-unmerged graph).
BarWidget {
  id: root
  moduleName: "abu.git-unmerged"
  property bool t3Up: service ? service.t3Up : false
  visible: t3Up
  onT3UpChanged: if (!t3Up) root.close()
  implicitWidth: t3Up ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("abu.git-unmerged") : null
  property int unmerged: service ? service.unmerged : 0
  readonly property var rows: service ? service.rows : []

  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent

  property bool popupOpen: false
  function close() { popupOpen = false }
  onPopupOpenChanged: if (service) service.panelOpen = popupOpen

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
    text: root.unmerged > 0 ? "\u{F062C}  " + Commons.I18n.formatNumber(root.unmerged) : "\u{F062C}"
    active: root.unmerged > 0
    dimmed: root.unmerged === 0
    tooltipText: root.unmerged > 0
      ? strings.tn("tooltip.some", root.unmerged).arg(Commons.I18n.formatNumber(root.unmerged))
      : strings.t("tooltip.none")
    onPressed: function(mouseButton) { root.popupOpen = !root.popupOpen }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(480))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Row {
        spacing: Style.space(8)
        Label {
          anchors.verticalCenter: parent.verticalCenter
          text: "\u{F062C}"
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
        width: parent.width
        visible: root.rows.length === 0
        text: !root.service || !root.service.loaded ? strings.t("popup.loading")
          : root.service.errorText !== "" ? root.service.errorText
          : strings.t("popup.empty")
        opacity: 0.55
        wrapMode: Text.WordWrap
      }

      Flickable {
        id: scroller
        width: parent.width
        visible: root.rows.length > 0
        height: Math.min(list.implicitHeight, Style.space(520))
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // Start at the top every time the popup opens.
        Connections {
          target: root
          function onPopupOpenChanged() { if (root.popupOpen) { scroller.contentY = 0; resetLater.restart() } }
        }
        Timer { id: resetLater; interval: 50; onTriggered: scroller.contentY = 0 }

        Column {
          id: list
          width: scroller.width
          spacing: Style.space(2)

          Repeater {
            model: root.rows
            Rectangle {
              id: row
              required property var modelData
              required property int index
              readonly property bool isRepo: modelData.kind === "repo"
              width: list.width
              height: rowContent.implicitHeight + Style.space(isRepo ? 12 : 8)
              radius: Style.cornerRadius
              color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, rowHover.hovered ? 0.08 : (row.isRepo ? 0.045 : 0))
              HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
              TapHandler { onTapped: { if (root.service) root.service.graph(row.modelData.path); root.close() } }

              opacity: 0
              transform: Translate { id: slide; x: -Style.space(6) }
              Component.onCompleted: appear.start()
              SequentialAnimation {
                id: appear
                PauseAnimation { duration: Style.duration(Math.min(row.index, 10) * 25) }
                ParallelAnimation {
                  NumberAnimation { target: row; property: "opacity"; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
                  NumberAnimation {
                    target: slide; property: "x"; to: 0; duration: Style.duration(180)
                    easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut
                  }
                }
              }

              Row {
                id: rowContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(row.isRepo ? 10 : 26)
                anchors.rightMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                Label {
                  anchors.verticalCenter: parent.verticalCenter
                  width: rowContent.width - meta.width - rowContent.spacing
                  text: row.modelData.repo === "" ? "" : (row.isRepo ? row.modelData.repo : row.modelData.name)
                  font.bold: row.isRepo
                  opacity: row.modelData.bot ? 0.45 : 1
                  elide: Text.ElideMiddle
                }

                Row {
                  id: meta
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(8)
                  Label {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.isRepo
                    text: row.modelData.name.replace(/^origin\//, "") + " · " + Commons.I18n.formatNumber(row.modelData.n)
                      + (row.modelData.bots > 0 ? " · " + strings.tn("repo.bots", row.modelData.bots).arg(Commons.I18n.formatNumber(row.modelData.bots)) : "")
                    opacity: 0.55
                    font.pixelSize: Style.font.caption
                  }
                  Label {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !row.isRepo && (row.modelData.bot || row.modelData.where !== "both")
                    text: row.modelData.bot ? strings.t("tag.bot")
                      : row.modelData.where === "remote" ? strings.t("tag.remote") : strings.t("tag.local")
                    color: row.modelData.where === "local" && !row.modelData.bot ? root.accent : root.fg
                    opacity: row.modelData.where === "local" && !row.modelData.bot ? 1 : 0.55
                    font.pixelSize: Style.font.caption
                  }
                  Label {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !row.isRepo
                    text: "\u2191" + row.modelData.ahead + " \u2193" + row.modelData.behind
                    opacity: 0.7
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }
          }
        }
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
