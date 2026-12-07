import QtQuick

// DictatorOS version of Omarchy 4.6.0's Logo.qml (the stock file is
// Logo.stock-4.6.0.qml beside it). Omarchy's startup cover
// (shell/startup-cover.qml) loads this file as its logo, between the unlock or
// login screen and the desktop. This draws no logo: it draws the same thin
// clock at the same place as Splash.qml, so the clock stays on screen until
// the desktop shows. It also hides the cover's thick progress bar and draws
// the thin red line of Splash.qml where that line was.
Item {
  id: logo

  // The cover sets this to the theme's accent.
  property color color

  width: 810
  height: 190

  // One of the splash's pixels in this window's (the cover gives the logo 810
  // of them).
  readonly property real unit: width / 810
  readonly property real splashWidth: unit > 0 && Window.window ? Window.width / unit : 0
  readonly property real splashHeight: unit > 0 && Window.window ? Window.height / unit : 0

  // The cover's own bar: beside the Loader that holds this item, 300 splash
  // pixels wide, with the filled part as its one child.
  readonly property Item stockBar: {
    const holder = parent
    const cover = holder ? holder.parent : null
    if (!cover || !(unit > 0)) return null
    for (const item of cover.children) {
      if (item !== holder && item.children.length === 1 && Math.abs(item.width - 300 * unit) < 1) return item
    }
    return null
  }
  onStockBarChanged: if (stockBar) stockBar.opacity = 0

  FontLoader {
    id: thin
    source: "file:///usr/share/fonts/TTF/JetBrainsMono-ExtraLight.ttf"
  }

  property date now: new Date()

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: logo.now = new Date()
  }

  Text {
    id: clock
    readonly property int size: Math.round(Math.min(logo.splashWidth, logo.splashHeight * 1.8) * 0.12)
    visible: size > 0
    anchors.horizontalCenter: parent.horizontalCenter
    // Splash.qml puts the clock 72 pixels above the middle of what is left.
    y: Math.round((118 * logo.unit - height) / 2 + (logo.height - 190 * logo.unit) / 2)
    text: Qt.formatTime(logo.now, "HH:mm")
    textFormat: Text.PlainText
    color: logo.color
    font.family: thin.name
    font.weight: Font.ExtraLight
    font.pixelSize: Math.max(1, Math.round(size * logo.unit))
    font.letterSpacing: -Math.round(size * 0.017 * logo.unit)
  }

  Rectangle {
    visible: !!logo.stockBar && logo.stockBar.visible
    width: 300 * logo.unit
    height: Math.max(1, Math.round(2 * logo.unit))
    x: (parent.width - width) / 2
    y: clock.y + clock.height + 48 * logo.unit - height / 2
    color: Qt.alpha(logo.color, 0.2)

    Rectangle {
      width: logo.stockBar ? Math.max(1, Math.round(parent.width * logo.stockBar.children[0].width / logo.stockBar.width)) : 0
      height: parent.height
      color: logo.color
    }
  }
}
