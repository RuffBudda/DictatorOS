import QtQuick
import qs.Commons
import qs.Ui

// Telegram logo for Away mode. Lit: away, Claude's finished turns go to
// Telegram. Dim: at the laptop, Telegram stays quiet. Hidden while T3 is closed.
// Click switches it; the service holds the state.
BarWidget {
  id: root
  moduleName: "abu.telegram-away"
  property bool t3Up: service ? service.t3Up : false
  visible: t3Up
  implicitWidth: t3Up ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("abu.telegram-away") : null
  property bool away: service ? service.away : false

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F2C6}"
    active: root.away
    dimmed: !root.away
    tooltipText: root.away ? strings.t("tooltip.on") : strings.t("tooltip.off")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton && root.service) root.service.toggle()
    }
  }
}
