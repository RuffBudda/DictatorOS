import QtQuick
import qs.Commons
import qs.Ui

// Bell for Telegram Away mode. Lit: away, Claude's finished turns go to
// Telegram. Dim and crossed out: at the laptop, Telegram stays quiet.
// Click switches it; the service holds the state.
BarWidget {
  id: root
  moduleName: "abu.telegram-away"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("abu.telegram-away") : null
  property bool away: service ? service.away : false

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.away ? "\u{F009A}" : "\u{F009B}"
    active: root.away
    dimmed: !root.away
    tooltipText: root.away ? strings.t("tooltip.on") : strings.t("tooltip.off")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton && root.service) root.service.toggle()
    }
  }
}
