import QtQuick
import Quickshell
import Quickshell.Wayland
import QtQuick.Shapes

// DictatorOS version of Omarchy 4.6.0's Splash.qml (system/splash/ in the
// dotfiles; the stock file is Splash.stock-4.6.0.qml beside it). One screen of
// the splash: a thin red clock, red stars for the password under it, and a thin
// progress line where the stars were. Tab toggles showing the password instead
// of stars, and the keyboard in the bottom-right corner (or Shift+Tab) switches
// the layout it is typed in. The boot splash (shell.qml) and the login screen
// (greeter.qml) both draw it, each as its `shell`, which all its screens share:
// `phase`, `progress`, `colors`, `password` (Password.qml), `layouts`
// (Layouts.qml), `submit()`, `dismiss()` and `showPointer()`, and the boot
// splash's `message` too.
PanelWindow {
  id: window

  required property var shell
  readonly property var colors: shell.colors
  readonly property Password password: shell.password
  readonly property Layouts layouts: shell.layouts

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
  WlrLayershell.namespace: "omarchy-splash"
  color: colors.background

  // The one font the boot image carries (etc/initcpio/install/omarchy-splash),
  // at the same path in the real root for the login screen.
  FontLoader {
    id: mono
    source: "file:///usr/share/fonts/noto/NotoSansMono-Regular.ttf"
  }

  // No cursor over the splash, as over Plymouth's, until the pointer moves
  // while the field is up, for the eye. The compositor hides it again once it
  // rests or a key is typed (shell.qml, greeter.lua). A compositor entering
  // the window under a pointer that stays put doesn't count as a move, nor
  // does one from before the field last came up.
  MouseArea {
    id: pointer

    property point last: Qt.point(NaN, NaN)
    property bool moved: false

    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    hoverEnabled: true
    cursorShape: field.visible && moved ? Qt.ArrowCursor : Qt.BlankCursor
    onPositionChanged: mouse => {
      if (field.visible && !isNaN(last.x) && (mouse.x !== last.x || mouse.y !== last.y)) moved = true
      last = Qt.point(mouse.x, mouse.y)
    }
    onMovedChanged: if (moved) window.shell.showPointer()
  }

  function reveal(shown, held) {
    password.revealHeld = !!held && shown && field.visible
    password.revealed = shown && field.visible
  }

  // DictatorOS: no logo. The lock screen's face (omarchy/plugins/abu.lock):
  // a thin red clock, and under it one red star for each character typed.
  // There is no box, no padlock and no eye; Tab still shows the password.
  FontLoader {
    id: thin
    source: "file:///usr/share/fonts/TTF/JetBrainsMono-ExtraLight.ttf"
  }

  // The boot splash's shell has `run`; the login screen's does not.
  readonly property bool atBoot: window.shell.run !== undefined
  property date now: new Date()
  readonly property int offsetMinutes: -(new Date()).getTimezoneOffset()

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: window.now = new Date()
  }

  Text {
    id: clock
    // A boot image without a clock that was ever set reads 1970: show no time
    // rather than a wrong one.
    visible: window.now.getFullYear() >= 2026
    anchors.horizontalCenter: parent.horizontalCenter
    y: Math.round((parent.height - height - field.height - 24) / 2)
    // Local time from the offset read at start, not from the timezone file:
    // the boot splash loses that file when the real root takes over, and the
    // clock then jumped to UTC for the last second of the splash.
    text: {
      const local = new Date(window.now.getTime() + window.offsetMinutes * 60000)
      return String(local.getUTCHours()).padStart(2, "0") + ":" + String(local.getUTCMinutes()).padStart(2, "0")
    }
    textFormat: Text.PlainText
    color: window.colors.accent
    font.family: thin.status === FontLoader.Ready ? thin.name : mono.name
    font.weight: Font.ExtraLight
    readonly property int size: Math.round(Math.min(window.width, window.height * 1.8) * 0.12)
    font.pixelSize: size
    font.letterSpacing: -Math.round(size * 0.017)
  }

  Item {
    id: field
    visible: window.shell.phase === "password"
    onVisibleChanged: if (!visible) {
      pointer.moved = false
      window.reveal(false)
    }
    width: Math.min(parent.width - 80, 900)
    height: 48
    x: (parent.width - width) / 2 + shake.offset
    y: clock.y + clock.height + 24

    readonly property color color: window.password.failed ? window.colors.error : window.colors.accent
    readonly property var characters: [...window.password.text]
    readonly property int pitch: 30
    readonly property int shownStars: Math.min(characters.length, Math.max(1, Math.floor(width / pitch)))

    // A wrong password: the row shakes, since the error color is the accent
    // in the Red theme.
    QtObject {
      id: shake
      property real offset: 0
    }
    SequentialAnimation {
      id: shakeAnimation
      NumberAnimation { target: shake; property: "offset"; to: -14; duration: 50 }
      NumberAnimation { target: shake; property: "offset"; to: 14; duration: 90 }
      NumberAnimation { target: shake; property: "offset"; to: -8; duration: 80 }
      NumberAnimation { target: shake; property: "offset"; to: 0; duration: 70 }
    }
    Connections {
      target: window.password
      function onFailedChanged() {
        if (window.password.failed) shakeAnimation.restart()
      }
    }

    // The disk prompt says what it wants until the first key, as the old
    // Plymouth theme did. The login screen shows the clock alone.
    Text {
      anchors.centerIn: parent
      visible: field.characters.length === 0 && (window.atBoot || window.password.failed)
      text: window.password.failed ? "wrong password" : "enter password"
      textFormat: Text.PlainText
      font.family: mono.name
      font.pixelSize: 18
      color: Qt.alpha(field.color, window.password.failed ? 0.9 : 0.45)
    }

    // The shown password (Tab, or Alt+F8 held), its end in view once it
    // outgrows the row.
    Item {
      anchors.fill: parent
      clip: true
      visible: window.password.revealed

      Text {
        id: shown
        x: width > parent.width ? parent.width - width : (parent.width - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        text: window.password.text
        textFormat: Text.PlainText
        font.family: mono.name
        font.pixelSize: 22
        color: window.colors.foreground
      }
    }

    // One star for each character: three strokes through a centre, drawn
    // rather than typed, because no font in the boot image has U+2731.
    Row {
      anchors.centerIn: parent
      spacing: field.pitch - 18
      visible: !window.password.revealed

      Repeater {
        model: field.shownStars

        Shape {
          id: star
          width: 18
          height: 18
          readonly property real r: 8

          ShapePath {
            strokeColor: field.color
            strokeWidth: 3.2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: 9; startY: 9 - star.r
            PathLine { x: 9; y: 9 + star.r }
            PathMove { x: 9 - star.r * 0.866; y: 9 - star.r * 0.5 }
            PathLine { x: 9 + star.r * 0.866; y: 9 + star.r * 0.5 }
            PathMove { x: 9 - star.r * 0.866; y: 9 + star.r * 0.5 }
            PathLine { x: 9 + star.r * 0.866; y: 9 - star.r * 0.5 }
          }
        }
      }
    }
  }

  // The layout the password is typed in, while there is another to switch to,
  // which a click, tap or Shift+Tab does.
  Item {
    id: layoutIndicator
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: 32
    width: toggle.width
    height: toggle.height
    visible: field.visible && window.layouts.count > 1

    property color tint: window.colors.foreground

    ColorAnimation {
      id: layoutFlash
      target: layoutIndicator
      property: "tint"
      from: window.colors.accent
      to: window.colors.foreground
      duration: 450
      easing.type: Easing.OutQuad
    }

    Connections {
      target: window.layouts
      function onIndexChanged() {
        if (field.visible) layoutFlash.restart()
      }
    }

    Row {
      id: toggle
      spacing: 10

      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: window.layouts.label
        textFormat: Text.PlainText
        font.family: mono.name
        font.pixelSize: 16
        color: layoutIndicator.tint
      }

      Keyboard {
        anchors.verticalCenter: parent.verticalCenter
        height: 14
        color: layoutIndicator.tint
      }
    }

    MouseArea {
      anchors.fill: parent
      anchors.margins: -8
      onClicked: {
        window.layouts.next()
        window.password.touchReveal()
      }
    }
  }

  Rectangle {
    visible: window.shell.phase === "progress"
    width: 300
    height: 2
    x: (parent.width - width) / 2
    y: field.y + (field.height - height) / 2
    color: Qt.alpha(window.colors.accent, 0.2)

    Rectangle {
      width: Math.max(1, Math.round(parent.width * window.shell.progress))
      height: parent.height
      color: window.colors.accent
    }
  }

  // A boot hook's message, under the field or the bar.
  Text {
    x: (parent.width - width) / 2
    y: field.y + field.height + 24
    width: Math.min(implicitWidth, parent.width - 80)
    text: window.shell.message ?? ""
    textFormat: Text.PlainText
    elide: Text.ElideRight
    font.family: mono.name
    font.pixelSize: 16
    color: window.colors.foreground
  }

  // Keys arrive through an invisible TextInput rather than a plain Item
  // because Qt runs dead-key compose only for an item that takes an input
  // method; composed text lands in `text`. Every key event is handled here,
  // so the TextInput never edits on its own.
  TextInput {
    width: 1
    height: 1
    opacity: 0
    focus: true
    echoMode: TextInput.Password

    onTextChanged: {
      if (text === "") return
      window.password.append(text)
      text = ""
    }

    // Plymouth's line editing, but for Ctrl+C and Ctrl+D, which clear rather
    // than cancel the prompt (that dropped Plymouth's boot to the emergency
    // shell). Alt+F8 is the Windows sign-in screen's shortcut; Qt's key repeat
    // releases F8 too. Tab toggles visibility and Shift+Tab cycles layouts
    // when more than one is configured. Escape (or Ctrl+[) is the shell's to
    // handle.
    Keys.onReleased: event => {
      if (event.key === Qt.Key_F8 && !event.isAutoRepeat && window.password.revealHeld) {
        window.reveal(false)
      }
    }
    Keys.onPressed: event => {
      event.accepted = true
      const action = window.password.actionForKey(
        event.key, event.modifiers, event.text, event.isAutoRepeat,
        field.visible, window.layouts.count
      )
      if (action === "toggleReveal") {
        window.reveal(!window.password.revealed)
      } else if (action === "nextLayout") {
        window.layouts.next()
        window.password.touchReveal()
      } else if (action === "reveal") {
        window.reveal(true, true)
      } else if (action === "dismiss") {
        window.shell.dismiss()
      } else if (action === "submit") {
        window.shell.submit()
      } else if (action === "removeLast") {
        window.password.removeLast()
      } else if (action === "clear") {
        window.password.clear()
      } else if (action === "append") {
        window.password.append(event.text)
      }
    }
  }
}
