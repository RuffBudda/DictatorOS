import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// "󰂞 Claude WO needs you" by the clock while something waits for your answer or
// approval; hidden otherwise. Click goes to that window, right-click dismisses.
// Titles and messages come from agents, so the tooltip is clipped by the script.
BarWidget {
  id: root
  moduleName: "abu.needs-you"

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("abu.needs-you") : null
  readonly property var items: service ? service.items : []
  readonly property bool waiting: items.length > 0
  visible: waiting
  implicitWidth: waiting ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: !root.waiting ? "" : "\u{F009E}   " + (root.items.length === 1
      ? strings.t("pill.one").arg(root.items[0].label)
      : strings.t("pill.many").arg(Commons.I18n.formatNumber(root.items.length)))
    active: root.waiting
    tooltipText: root.items.slice(0, 5).map(i => i.label + " · " + i.title + ": " + i.message)
      .concat(strings.t("tooltip.help")).join("\n")
    onPressed: function(mouseButton) {
      if (!root.service || !root.waiting) return
      root.service.run(mouseButton === Qt.RightButton ? ["dismiss"] : ["open", root.items[0].id])
    }

    SequentialAnimation on opacity {
      running: root.waiting && Style.duration(1000) > 0
      loops: Animation.Infinite
      onRunningChanged: if (!running) button.opacity = 1
      NumberAnimation { to: 0.5; duration: 900; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
    }
  }
}
