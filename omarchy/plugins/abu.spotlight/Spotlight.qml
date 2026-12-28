pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons as Commons
import qs.Ui
import "SearchModel.js" as Search

Item {
  id: root

  property var shell: null
  property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property string home: Quickshell.env("HOME")
  readonly property var apps: shell?.appLibrary || null
  property int appRevision: 0
  property bool opened: false
  property string screenName: ""
  property string query: ""
  property string selectedId: ""
  property int generation: 0
  property var searchJobs: []
  property var calculatorRows: []
  // The answer shown in place of the results: { kind, question, state, text }.
  // kind is "weather", "ask" (Claude's own knowledge) or "web" (Claude with web
  // search); state is "loading", "writing", "done" or "error". Null otherwise.
  property var answer: null
  property string streamText: ""
  // Claude's text is revealed word by word: how many characters show so far.
  property int shownLength: 0
  readonly property string shownText: !root.answer ? "" : root.answer.kind === "weather"
    ? root.answer.text : root.answer.text.slice(0, root.shownLength)
  readonly property bool revealed: !!root.answer && root.shownText.length === root.answer.text.length
  // Earlier turns of this conversation, { question, text }, forgotten on close.
  property var history: []
  readonly property string homeCity: "Dubai"

  readonly property var targetScreen: Quickshell.screens.find(screen => screen.name === screenName)
    || Quickshell.screens[0] || null
  readonly property var results: {
    const needle = root.query.trim()
    if (!root.opened || !needle || root.answer) return []
    return Search.mergeResults(needle, root.appRows(needle, root.appRevision)
      .concat(menuIndex.matches(needle), root.calculatorRows, root.askRows(needle)))
  }
  readonly property int selectedIndex: Math.max(0, results.findIndex(row => row.id === selectedId))

  Timer {
    interval: 40
    repeat: true
    running: root.opened && !!root.answer && !root.revealed
    onTriggered: root.shownLength = Search.nextWord(root.answer.text, root.shownLength, root.answer.state === "done")
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  MenuIndex {
    id: menuIndex
    omarchyPath: root.omarchyPath
    home: root.home
    opened: root.opened
  }

  Connections {
    target: root.apps
    function onAppsChanged() { root.appRevision++ }
  }

  function appRows(needle: string, _revision: int): var {
    if (!root.apps) return []
    return root.apps.sortedEntries(needle).map(({ entry }) => ({
      id: "app:" + entry.id, kind: "app", name: root.apps.entryName(entry),
      desktopId: entry.id, icon: entry.icon, matched: true
    }))
  }

  function askRows(needle: string): var {
    const place = Search.weatherPlace(needle, root.homeCity)
    return (place ? [{ id: "weather", kind: "weather", name: place }] : [])
      .concat([{ id: "ask", kind: "ask", name: needle }, { id: "web", kind: "web", name: needle }])
  }

  function open(_payload: string): string {
    if (root.opened) return "ok"
    root.screenName = Hyprland.focusedMonitor?.name || ""
    root.opened = true
    return "ok"
  }

  function close(): string {
    root.opened = false
    root.setQuery("")
    return "ok"
  }

  function toggle(): string {
    return root.opened ? root.close() : root.open("{}")
  }

  function setQuery(text: string): void {
    debounce.stop()
    root.generation++
    root.selectedId = ""
    root.query = text
    root.searchJobs = []
    root.calculatorRows = []
    root.answer = null
    root.history = []
    if (root.opened && text.trim()) debounce.restart()
  }

  function startSearch(): void {
    if (!root.opened) return
    const needle = root.query.trim()
    const serial = root.generation
    const jobs = []
    const expression = Search.calculatorExpression(needle)
    if (expression) {
      jobs.push({ kind: "calculator", serial, expression,
        argv: ["timeout", "--kill-after=0.2s", "1s", "qalc", "-t", "-defaults",
               "-nocurrencies", "-nodatasets", "-s", "upxrates 0", "-m", "700", expression] })
    }
    root.searchJobs = jobs
  }

  function acceptOutput(job: var, output: string): void {
    if (!root.opened || job.serial !== root.generation) return
    if (job.kind === "calculator") {
      const sum = Search.calculatorAnswer(output, job.expression)
      if (sum) root.calculatorRows = [{ id: "calculator", kind: job.kind, name: sum }]
    } else if (job.kind === "place") {
      const place = Search.parsePlace(output)
      if (place) root.searchJobs = [root.weatherJob(place)]
      else root.finishAnswer("")
    } else if (job.kind === "weather") {
      root.finishAnswer(Search.weatherAnswer(output, job.place))
    } else if (!job.web && Search.wantsSearch(root.streamText)) {
      root.askClaude(root.answer.question, true)
    } else {
      root.finishAnswer(Search.plainAnswer(root.streamText))
    }
  }

  function finishAnswer(text: string): void {
    if (!root.answer) return
    root.answer = Object.assign({}, root.answer, { state: text ? "done" : "error", text })
  }

  function curlArgv(url: string, fields: var): var {
    const argv = ["curl", "--silent", "--fail", "--get", "--proto", "=https", "--max-time", "8", "--max-filesize", "65536"]
    for (const field of fields) argv.push("--data-urlencode", field)
    return argv.concat(url)
  }

  function weatherJob(place: var): var {
    return { kind: "weather", serial: root.generation, place: place.name,
      argv: root.curlArgv("https://api.open-meteo.com/v1/forecast", ["latitude=" + place.latitude, "longitude=" + place.longitude,
        "current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m"]) }
  }

  // Claude gets at most web search: no files, commands, MCP servers, hooks or
  // saved session. The question is one argument, never shell text. Searching is
  // slow, so it first answers without, and asks for the web when it needs it.
  function claudeJob(question: string, web: bool): var {
    const system = "You answer questions in a small desktop search box. Today is " + new Date().toDateString()
      + ". Reply with the answer only: plain text, no markdown, no links, no source list, at most 60 words. "
      + (web ? "Search the web, as few times as you need, then answer."
             : "You have no web access here. Only when the question is about something that changes from day to day (prices,"
               + " scores and results, today's news, schedules, live status), reply with just the word SEARCH,"
               + " unless the conversation already has what you need. Answer everything"
               + " else directly from what you know, including who holds an office or runs a company.")
    return { kind: "ask", serial: root.generation, web,
      // Claude waits 3 seconds for piped input unless stdin is closed.
      argv: ["sh", "-c", 'exec "$@" </dev/null', "spotlight-ask", "timeout", "--kill-after=1s", "45s", "claude", "-p", "--model", "claude-haiku-5-5",
        "--tools", web ? "WebSearch" : "", "--allowedTools", "WebSearch", "--strict-mcp-config", "--setting-sources", "",
        "--no-session-persistence", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
        "--system-prompt", system, Search.claudePrompt(root.history, question)] }
  }

  function askClaude(question: string, web: bool): void {
    debounce.stop()
    root.generation++
    root.streamText = ""
    root.shownLength = 0
    root.answer = { kind: web ? "web" : "ask", question, state: "loading", text: "" }
    root.query = ""
    root.searchJobs = [root.claudeJob(question, web)]
  }

  function acceptStream(job: var, line: string): void {
    if (!root.answer || job.serial !== root.generation) return
    const event = Search.streamEvent(line)
    if (!event) return
    if (event.start) root.streamText = ""
    // A new message replaces the one before it, so reveal it from the start.
    if (event.more && !root.streamText) root.shownLength = 0
    if (event.more) root.streamText += event.more
    if (event.done) root.streamText = event.text
    if (event.start || event.done || (!job.web && Search.maybeSearch(root.streamText))) return
    root.answer = Object.assign({}, root.answer, { state: "writing", text: Search.plainAnswer(root.streamText) })
  }

  function startAnswer(row: var): void {
    if (row.kind === "ask") {
      root.askClaude(row.name, false)
      return
    }
    debounce.stop()
    root.generation++
    root.answer = { kind: row.kind, question: root.query.trim(), state: "loading", text: "" }
    root.query = ""
    root.searchJobs = [{ kind: "place", serial: root.generation,
      argv: root.curlArgv("https://geocoding-api.open-meteo.com/v1/search", ["name=" + row.name, "count=1", "language=en"]) }]
  }

  function searchWeb(text: string): void {
    Quickshell.execDetached(["xdg-open", "https://www.google.com/search?q=" + encodeURIComponent(text)])
  }

  // With text typed, Enter sends it as a reply. Otherwise Enter copies the
  // answer, or searches Google if it failed. Ctrl+Enter makes Claude use the web.
  function useAnswer(checkWeb: bool): void {
    const { kind, state, text, question } = root.answer
    if (state === "loading" || state === "writing") return
    const reply = root.query.trim()
    if (reply) {
      if (text) root.history = root.history.concat([{ question, text }]).slice(-6)
      root.askClaude(reply, checkWeb)
      return
    }
    if (checkWeb && kind === "ask") {
      root.askClaude(question, true)
      return
    }
    root.close()
    if (state === "done") Quickshell.execDetached(["wl-copy", "--", text])
    else root.searchWeb(question)
  }

  function move(delta: int): void {
    const count = root.results.length
    if (count === 0) return
    root.selectedId = root.results[(root.selectedIndex + delta + count) % count].id
  }

  function activate(row: var): void {
    if (!root.opened || !row) return
    if (row.kind === "ask" || row.kind === "weather") {
      root.startAnswer(row)
      return
    }
    root.close()
    switch (row.kind) {
    case "app":
      root.apps?.launch(row.desktopId, row.name)
      break
    case "command":
      // Actions originate in the guarded local menu files. Search text never
      // becomes part of the action. Submenus open through the native menu.
      if (row.action) Commons.Util.execDetached(row.action)
      else Quickshell.execDetached(["omarchy", "menu", "summon", row.route])
      break
    case "calculator":
      Quickshell.execDetached(["wl-copy", "--", row.name])
      break
    case "web":
      root.searchWeb(row.name)
      break
    }
  }

  function handleKey(event: var): bool {
    const ctrl = event.modifiers & Qt.ControlModifier
    switch (event.key) {
    case Qt.Key_Escape: root.close(); return true
    case Qt.Key_Up: root.move(-1); return true
    case Qt.Key_Down:
    case Qt.Key_Tab: root.move(1); return true
    case Qt.Key_Backtab: root.move(-1); return true
    case Qt.Key_P: if (!ctrl) return false; root.move(-1); return true
    case Qt.Key_N: if (!ctrl) return false; root.move(1); return true
    case Qt.Key_Enter:
    case Qt.Key_Return:
      if (root.answer) root.useAnswer(!!ctrl)
      else root.activate(root.results[root.selectedIndex])
      return true
    case Qt.Key_Backspace:
      // Backspace in an empty reply goes back to searching.
      if (!root.answer || root.query || event.isAutoRepeat) return false
      root.setQuery("")
      return true
    default: return false
    }
  }

  IpcHandler {
    target: "spotlight"
    function open(): string { return root.open("{}") }
    function close(): string { return root.close() }
    function toggle(): string { return root.toggle() }
  }

  Timer {
    id: debounce
    interval: 120
    onTriggered: root.startSearch()
  }

  Instantiator {
    model: root.searchJobs
    delegate: Process {
      required property var modelData
      command: modelData.argv
      running: true
      stdout: modelData.kind === "ask" ? lines : output
      readonly property StdioCollector output: StdioCollector {}
      readonly property SplitParser lines: SplitParser {
        onRead: data => root.acceptStream(modelData, data)
      }
      stderr: StdioCollector {}
      onExited: function(code, status) {
        const job = modelData
        const text = code === 0 && status === 0 ? output.text : ""
        // Later, because accepting a result can replace this very process.
        Qt.callLater(() => root.acceptOutput(job, text))
      }
    }
  }

  Variants {
    model: root.opened && root.targetScreen ? [root.targetScreen] : []

    PanelWindow {
      id: panel
      required property var modelData
      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: Commons.Color.menu.scrim
      WlrLayershell.namespace: "abu-spotlight"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

      Item {
        id: surface
        anchors.fill: parent
        LayoutMirroring.enabled: Commons.I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          onClicked: root.close()
        }

        HoverHandler {
          id: pointer
          property point previous: Qt.point(-1, -1)

          onHoveredChanged: previous = hovered ? point.position : Qt.point(-1, -1)
          onPointChanged: {
            if (!hovered) return
            const here = point.position
            const before = previous
            previous = here
            if (before.x < 0 || (before.x === here.x && before.y === here.y)) return
            const local = list.mapFromItem(surface, here.x, here.y)
            if (!list.contains(local)) return
            const content = list.contentItem.mapFromItem(list, local.x, local.y)
            const row = root.results[list.indexAt(content.x, content.y)]
            if (row) root.selectedId = row.id
          }
        }

        BorderSurface {
          id: card
          readonly property real inset: Commons.Style.space(8)
          readonly property real barHeight: Math.max(Commons.Style.space(58), Commons.Style.font.heading + 2 * inset)
          readonly property real rowHeight: Math.max(Commons.Style.space(48),
            Commons.Style.font.body + Commons.Style.font.bodySmall + 2 * inset)
          width: Math.max(1, Math.min(Commons.Style.space(680), surface.width - 4 * inset))
          height: barHeight + (root.answer ? answerBox.height + inset : list.height > 0 ? list.height + inset : 0)
          anchors.horizontalCenter: parent.horizontalCenter
          // The search bar sits in the middle of the screen; results open below it.
          y: Math.max(0, Math.round((surface.height - barHeight) / 2))
          radius: Math.max(Commons.Style.cornerRadius, Commons.Style.space(14))
          color: Commons.Color.menu.background
          borderSpec: Commons.Border.surfaceSpec("menu", "border", Commons.Color.menu.border,
            Math.max(1, Commons.Style.normalBorderWidth))

          MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

          PlainLabel {
            id: searchIcon
            anchors { left: parent.left; leftMargin: 2 * card.inset; top: parent.top }
            height: card.barHeight
            verticalAlignment: Text.AlignVCenter
            text: "󰍉"
            color: Commons.Color.menu.selectedText
            font.pixelSize: Commons.Style.font.iconLarge
          }

          TextField {
            id: input
            anchors { left: searchIcon.right; right: parent.right; top: parent.top }
            anchors.leftMargin: card.inset
            anchors.rightMargin: 2 * card.inset
            height: card.barHeight
            focus: true
            text: root.query
            maximumLength: 512
            selectByMouse: true
            placeholderText: strings.t(root.answer ? "reply" : "search")
            placeholderTextColor: Commons.Color.menu.selectedText
            color: Commons.Color.menu.selectedText
            selectionColor: Commons.Color.menu.selectedText
            selectedTextColor: Commons.Color.menu.background
            font.family: Commons.Style.font.menuFamily
            font.pixelSize: Commons.Style.font.heading
            background: null
            leftPadding: 0
            rightPadding: 0
            onTextEdited: {
              if (root.answer) root.query = text
              else root.setQuery(text)
            }

            Keys.priority: Keys.BeforeItem
            Keys.onPressed: function(event) { event.accepted = root.handleKey(event) }
            Component.onCompleted: forceActiveFocus()
          }

          Column {
            id: answerBox
            visible: !!root.answer
            anchors { left: parent.left; right: parent.right; top: input.bottom; leftMargin: 2 * card.inset; rightMargin: 2 * card.inset }
            spacing: card.inset
            bottomPadding: card.inset

            PlainLabel {
              width: parent.width
              text: root.answer?.question || ""
              opacity: 0.65
              font.pixelSize: Commons.Style.font.bodySmall
            }

            PlainLabel {
              width: parent.width
              wrapMode: Text.Wrap
              maximumLineCount: 14
              text: !root.answer ? "" : root.shownText ? root.shownText
                : strings.t((root.answer.state === "error" ? "error." : "loading.") + root.answer.kind)
              font.pixelSize: Commons.Style.font.title
            }

            PlainLabel {
              width: parent.width
              visible: root.revealed && ["done", "error"].includes(root.answer.state)
              text: !root.answer ? "" : strings.t(root.answer.state === "error" ? "hint.error" : "hint." + root.answer.kind)
              opacity: 0.65
              font.pixelSize: Commons.Style.font.bodySmall
            }
          }

          ListView {
            id: list
            anchors { left: parent.left; right: parent.right; top: input.bottom; margins: card.inset; topMargin: 0 }
            height: Math.max(0, Math.min(Math.min(8, count) * card.rowHeight,
              Math.floor((surface.height - card.y - card.barHeight - 2 * card.inset) / card.rowHeight) * card.rowHeight))
            visible: !root.answer
            model: root.results
            clip: true
            currentIndex: root.selectedIndex
            keyNavigationEnabled: false
            boundsBehavior: Flickable.StopAtBounds

            function revealSelection(): void {
              if (count > 0) positionViewAtIndex(currentIndex, ListView.Contain)
            }
            onModelChanged: Qt.callLater(revealSelection)
            onCurrentIndexChanged: Qt.callLater(revealSelection)

            delegate: Rectangle {
              id: row
              required property var modelData
              required property int index
              readonly property bool selected: index === root.selectedIndex
              readonly property color foreground: selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
              readonly property var glyphs: ({
                app: "󰀻", command: "󰒓", calculator: "󰃬", web: "󰖟", ask: "󰚩", weather: "󰖕"
              })
              readonly property string icon: modelData.icon
                ? String(root.apps?.iconSource(modelData.icon) || "") : ""
              width: list.width
              height: card.rowHeight
              radius: Math.max(Commons.Style.cornerRadius, Commons.Style.space(6))
              color: selected ? Commons.Color.menu.selectedBackground : "transparent"
              border.color: Commons.Color.menu.selectedBorder
              border.width: selected ? Commons.Style.normalBorderWidth : 0

              Item {
                id: iconSlot
                anchors { left: parent.left; leftMargin: card.inset; verticalCenter: parent.verticalCenter }
                width: Commons.Style.space(28)
                height: width

                Image {
                  id: appIcon
                  anchors.centerIn: parent
                  width: Commons.Style.font.iconLarge
                  height: width
                  sourceSize.width: Math.ceil(width * panel.devicePixelRatio)
                  sourceSize.height: Math.ceil(height * panel.devicePixelRatio)
                  source: row.icon
                  asynchronous: true
                  fillMode: Image.PreserveAspectFit
                }

                PlainLabel {
                  anchors.fill: parent
                  visible: appIcon.status !== Image.Ready
                  horizontalAlignment: Text.AlignHCenter
                  verticalAlignment: Text.AlignVCenter
                  text: row.modelData.glyph || row.glyphs[row.modelData.kind]
                  color: row.foreground
                  font.family: row.modelData.glyphFont || Commons.Style.font.menuFamily
                  font.pixelSize: Commons.Style.font.iconLarge
                }
              }

              PlainLabel {
                id: typeLabel
                anchors { right: parent.right; rightMargin: card.inset; verticalCenter: parent.verticalCenter }
                width: Math.min(implicitWidth, row.width * 0.24)
                horizontalAlignment: Commons.I18n.rightToLeft ? Text.AlignLeft : Text.AlignRight
                text: strings.t("type." + row.modelData.kind)
                color: row.foreground
                opacity: 0.72
                font.pixelSize: Commons.Style.font.bodySmall
              }

              Column {
                anchors { left: iconSlot.right; right: typeLabel.left; verticalCenter: parent.verticalCenter }
                anchors.leftMargin: card.inset
                anchors.rightMargin: card.inset

                PlainLabel {
                  width: parent.width
                  text: ["ask", "weather", "web"].includes(row.modelData.kind)
                    ? strings.t("row." + row.modelData.kind).arg(row.modelData.name) : row.modelData.name
                  color: row.foreground
                  font.pixelSize: Commons.Style.font.title
                }

                PlainLabel {
                  width: parent.width
                  text: row.modelData.detail || ""
                  visible: text.length > 0
                  opacity: 0.65
                  font.pixelSize: Commons.Style.font.bodySmall
                }
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.activate(row.modelData)
              }
            }
          }
        }
      }
    }
  }

  component PlainLabel: Text {
    textFormat: Text.PlainText
    elide: Text.ElideRight
    font.family: Commons.Style.font.menuFamily
    font.pixelSize: Commons.Style.font.body
    color: Commons.Color.menu.text
  }
}
