import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The panel's two pages. Session titles, snippets, and messages are whatever
// was once said in a session, so all of it is drawn as plain text.
FocusScope {
  id: view

  required property var widget
  required property var strings

  readonly property bool transcriptShown: widget.reading !== null
  readonly property color ink: Commons.Color.popups.text
  readonly property color faint: Util.alpha(ink, 0.6)
  readonly property bool lightSurface: Util.luminance(Commons.Color.popups.background) >= 0.5
  readonly property var agentNames: ({ claude: "Claude", codex: "Codex", pi: "Pi", omp: "OMP" })
  readonly property int rowHeight: Style.font.body + Style.font.bodySmall + Style.space(26)

  focus: true
  onTranscriptShownChanged: takeFocus()
  Component.onCompleted: takeFocus()

  function takeFocus() {
    if (transcriptShown) transcriptPage.forceActiveFocus()
    else searchInput.forceActiveFocus()
  }

  // Today by the clock, before that by the date.
  function age(ms) {
    var date = new Date(ms), now = new Date()
    var format = date.toDateString() === now.toDateString() ? "HH:mm"
      : date.getFullYear() === now.getFullYear() ? "d MMM" : "d MMM yyyy"
    return date.toLocaleString(Qt.locale(Commons.I18n.formatLocale), format)
  }

  function shortPath(path) {
    var home = Quickshell.env("HOME")
    return path === home || path.indexOf(home + "/") === 0 ? "~" + path.slice(home.length) : path
  }

  function folderName(path) { return path === Quickshell.env("HOME") ? "~" : path.split("/").pop() }

  function scopeName() {
    if (!widget.here) return strings.t("scope.all")
    var name = folderName(widget.folder)
    return name === "" ? strings.t("scope.here") : name.length > 32 ? name.slice(0, 31) + "…" : name
  }

  function emptyText() {
    if (widget.here && widget.folder === "" && !widget.stale) return strings.t("empty.folder")
    if (widget.query !== "") return strings.t("empty.search")
    return strings.t(widget.here ? "empty.here" : "empty.sessions")
  }

  function problemText(problem) {
    if (!problem) return ""
    if (problem.error === "folder") return strings.t("error.folder").arg(shortPath(problem.detail || ""))
    if (problem.error === "gone") return strings.t("error.gone")
    return strings.t("error.failed").arg(problem.detail || "")
  }

  function move(delta) {
    if (widget.sessions.length === 0) return
    pointerGate.reset()
    widget.select(Math.max(0, Math.min(widget.sessions.length - 1, widget.selected + delta)))
    list.positionViewAtIndex(widget.selected, ListView.Contain)
  }

  function scroll(delta) {
    Util.clampContentY(messageList, messageList.contentY + delta)
  }

  component PlainText: Text {
    textFormat: Text.PlainText
    color: view.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component AgentMark: Item {
    property string agent: ""
    width: Style.space(18)
    height: width
    Image {
      id: mark
      anchors.fill: parent
      sourceSize: Qt.size(width * 2, height * 2)
      source: parent.agent !== "claude" && parent.agent !== "codex" ? ""
        : Util.fileUrl(Quickshell.env("OMARCHY_PATH") + "/shell/plugins/agents/assets/" + parent.agent
          + (parent.agent === "codex" && view.lightSurface ? "-light" : "") + ".svg")
    }
    // Pi and OMP have no mark in Omarchy.
    PlainText {
      anchors.centerIn: parent
      visible: mark.status !== Image.Ready
      text: view.agentNames[parent.agent] || ""
      font.pixelSize: Style.font.caption
      font.bold: true
    }
  }

  // The foot of a page: its keys, or what went wrong instead.
  component KeyHints: Item {
    id: footer
    property var hints: []
    property string note: ""
    property string problem: ""

    width: parent.width
    height: Style.space(34)

    PanelSeparator { width: parent.width; foreground: view.ink }

    PlainText {
      anchors.centerIn: parent
      width: Math.min(implicitWidth, parent.width)
      visible: footer.problem !== ""
      text: footer.problem
      color: Commons.Color.urgent
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
      maximumLineCount: 1
    }

    Row {
      anchors.centerIn: parent
      visible: footer.problem === ""
      spacing: Style.space(12)
      // Translated hints can be longer than the panel is wide.
      scale: Math.min(1, parent.width / Math.max(1, implicitWidth))

      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        visible: text !== ""
        text: footer.note
        color: view.faint
        font.pixelSize: Style.font.caption
      }

      Repeater {
        model: footer.hints

        delegate: Row {
          id: hint
          required property var modelData
          spacing: Style.space(4)

          Rectangle {
            width: keys.implicitWidth + Style.space(8)
            height: Math.max(Style.space(20), Style.font.caption + Style.space(6))
            radius: Math.min(Style.cornerRadius, height / 2)
            color: Util.alpha(view.ink, 0.08)

            PlainText {
              id: keys
              anchors.centerIn: parent
              text: hint.modelData.keys
              color: Util.alpha(view.ink, 0.85)
              font.pixelSize: Style.font.caption
            }
          }

          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: hint.modelData.action
            color: view.faint
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }

  // Over stdin: a long message does not fit in an argument.
  Process {
    id: copier
    property string payload: ""
    command: ["wl-copy", "--type", "text/plain"]
    function copy(text) {
      if (running) return
      payload = text
      stdinEnabled = true
      running = true
    }
    onStarted: {
      write(payload)
      payload = ""
      stdinEnabled = false
    }
  }

  PointerMoveGate { id: pointerGate; referenceItem: list }

  // --- list -----------------------------------------------------------------

  Item {
    anchors.fill: parent
    visible: !view.transcriptShown

    Item {
      id: searchBar
      width: parent.width
      height: Style.space(34)

      PlainText {
        id: searchIcon
        anchors.left: parent.left
        anchors.leftMargin: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        text: "󰍉"
        color: view.faint
        font.pixelSize: Style.font.icon
      }

      FilterInput {
        id: searchInput
        anchors.left: searchIcon.right
        anchors.leftMargin: Style.space(10)
        anchors.right: scope.left
        anchors.rightMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        color: view.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.title
        maximumLength: 500
        keyHandler: listKeys
        // FilterInput hides the cursor; this brings back Qt's own.
        cursorDelegate: null
        text: view.widget.query
        onTextEdited: view.widget.search(text)
      }

      PlainText {
        anchors.fill: searchInput
        visible: searchInput.text === "" && searchInput.preeditText === ""
        text: view.strings.t("search")
        color: view.faint
        font.pixelSize: Style.font.title
        elide: Text.ElideRight
      }

      Button {
        id: scope
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: view.scopeName()
        tooltipText: view.strings.t("scope.tooltip")
        foreground: view.ink
        selected: view.widget.here
        bordered: true
        onClicked: view.widget.setHere(!view.widget.here)
      }
    }

    Item {
      id: listKeys
      Keys.onPressed: function(event) {
        var page = Math.max(1, Math.floor(list.height / view.rowHeight) - 1)
        switch (event.key) {
          case Qt.Key_Up: view.move(-1); break
          case Qt.Key_Down: view.move(1); break
          case Qt.Key_PageUp: view.move(-page); break
          case Qt.Key_PageDown: view.move(page); break
          case Qt.Key_Left:
          case Qt.Key_Right: view.widget.setHere(!view.widget.here); break
          case Qt.Key_Tab: view.widget.switchPanel(1); break
          case Qt.Key_Backtab: view.widget.switchPanel(-1); break
          case Qt.Key_Escape:
            if (view.widget.query !== "") view.widget.search("")
            else view.widget.close()
            break
          case Qt.Key_Return:
          case Qt.Key_Enter:
            view.widget.choose(event.modifiers & Qt.ControlModifier ? "resume" : "read")
            break
          default: return
        }
        event.accepted = true
      }
    }

    PanelSeparator { id: rule; anchors.top: searchBar.bottom; anchors.topMargin: Style.space(8); width: parent.width; foreground: view.ink }

    ListView {
      id: list
      anchors.top: rule.bottom
      anchors.topMargin: Style.space(8)
      anchors.bottom: listFooter.top
      anchors.bottomMargin: Style.space(8)
      width: parent.width
      visible: !view.widget.needsSetup
      clip: true
      spacing: Style.space(2)
      boundsBehavior: Flickable.StopAtBounds
      model: view.widget.sessions
      onModelChanged: { pointerGate.reset(); positionViewAtIndex(view.widget.selected, ListView.Contain) }

      WheelScroll { flickable: list; stepHeight: view.rowHeight; gate: pointerGate }

      delegate: CursorSurface {
        id: row
        required property int index
        required property var modelData

        width: ListView.view.width
        height: view.rowHeight
        foreground: view.ink
        hasCursor: index === view.widget.selected

        AgentMark {
          id: agentMark
          anchors.left: parent.left
          anchors.leftMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          agent: row.modelData.agent
        }

        PlainText {
          id: when
          anchors.right: parent.right
          anchors.rightMargin: Style.space(10)
          anchors.baseline: title.baseline
          text: view.folderName(row.modelData.cwd) + "  ·  " + view.age(row.modelData.updated)
          color: view.faint
          font.pixelSize: Style.font.bodySmall
        }

        PlainText {
          id: title
          anchors.left: agentMark.right
          anchors.leftMargin: Style.space(12)
          anchors.right: when.left
          anchors.rightMargin: Style.space(12)
          anchors.top: parent.top
          anchors.topMargin: Style.space(8)
          text: row.modelData.title
          elide: Text.ElideRight
          maximumLineCount: 1
        }

        PlainText {
          anchors.left: title.left
          anchors.right: when.right
          anchors.top: title.bottom
          anchors.topMargin: Style.space(4)
          text: row.modelData.snippet || view.shortPath(row.modelData.cwd)
          color: view.faint
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
          maximumLineCount: 1
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onPositionChanged: function(mouse) { if (pointerGate.moved(row, mouse)) view.widget.selected = row.index }
          onClicked: { view.widget.selected = row.index; view.widget.read(row.modelData) }
        }
      }
    }

    PlainText {
      anchors.centerIn: list
      visible: list.visible && view.widget.loaded && !view.widget.problem && view.widget.sessions.length === 0
      text: view.emptyText()
      color: view.faint
    }

    Column {
      anchors.centerIn: list
      width: Math.min(parent.width, Style.space(380))
      visible: view.widget.needsSetup
      spacing: Style.space(12)

      PlainText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: view.strings.t("setup.title")
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
      PlainText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: view.strings.t("setup.body")
      }
      Button {
        anchors.horizontalCenter: parent.horizontalCenter
        text: view.strings.t("setup.install")
        foreground: view.ink
        bordered: true
        onClicked: view.widget.install()
      }
    }

    KeyHints {
      id: listFooter
      opacity: view.widget.needsSetup ? 0 : 1
      anchors.bottom: parent.bottom
      problem: view.problemText(view.widget.problem)
      hints: [
        { keys: "Enter", action: view.strings.t("hint.read") },
        { keys: "Ctrl+Enter", action: view.strings.t("hint.resume") },
        { keys: "← →", action: view.strings.t("hint.folder") }
      ]
    }
  }

  // --- transcript -----------------------------------------------------------

  FocusScope {
    id: transcriptPage
    anchors.fill: parent
    visible: view.transcriptShown

    Keys.onPressed: function(event) {
      var line = Style.font.body * 4
      switch (event.key) {
        case Qt.Key_Up: view.scroll(-line); break
        case Qt.Key_Down: view.scroll(line); break
        case Qt.Key_PageUp: view.scroll(-messageList.height * 0.9); break
        case Qt.Key_PageDown:
        case Qt.Key_Space: view.scroll(messageList.height * 0.9); break
        case Qt.Key_Home: messageList.positionViewAtBeginning(); break
        case Qt.Key_End: messageList.positionViewAtEnd(); break
        case Qt.Key_Tab: view.widget.switchPanel(1); break
        case Qt.Key_Backtab: view.widget.switchPanel(-1); break
        case Qt.Key_Escape:
        case Qt.Key_Backspace: view.widget.back(); break
        case Qt.Key_Return:
        case Qt.Key_Enter: view.widget.resume(view.widget.reading); break
        default: return
      }
      event.accepted = true
    }

    Item {
      id: header
      width: parent.width
      height: Style.space(40)

      PanelActionButton {
        id: backButton
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        iconText: Commons.I18n.rightToLeft ? "󰅂" : "󰅁"
        tooltipText: view.strings.t("back")
        foreground: view.ink
        onClicked: view.widget.back()
      }

      Column {
        anchors.left: backButton.right
        anchors.leftMargin: Style.space(8)
        anchors.right: resumeButton.left
        anchors.rightMargin: Style.space(12)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        PlainText {
          width: parent.width
          text: view.widget.reading ? view.widget.reading.title : ""
          font.bold: true
          elide: Text.ElideRight
          maximumLineCount: 1
        }
        PlainText {
          width: parent.width
          text: view.widget.reading
            ? [view.agentNames[view.widget.reading.agent], view.shortPath(view.widget.reading.cwd), view.age(view.widget.reading.updated)].join("  ·  ")
            : ""
          color: view.faint
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideMiddle
          maximumLineCount: 1
        }
      }

      Button {
        id: resumeButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: view.strings.t("resume")
        tooltipText: view.strings.t("resume.tooltip")
        foreground: view.ink
        bordered: true
        onClicked: view.widget.resume(view.widget.reading)
      }
    }

    PanelSeparator { id: headerRule; anchors.top: header.bottom; anchors.topMargin: Style.space(6); width: parent.width; foreground: view.ink }

    ListView {
      id: messageList
      anchors.top: headerRule.bottom
      anchors.topMargin: Style.space(8)
      anchors.bottom: transcriptFooter.top
      anchors.bottomMargin: Style.space(8)
      width: parent.width
      clip: true
      spacing: Style.space(6)
      boundsBehavior: Flickable.StopAtBounds
      model: view.widget.messages

      // Opens on the message the search found. Heights are only known once the
      // rows around it exist, so it is placed again after they do.
      onModelChanged: {
        place()
        Qt.callLater(place)
      }
      function place() {
        var focus = view.widget.reading ? view.widget.reading.focus : ""
        var at = focus === "" ? -1 : view.widget.messages.findIndex(function(message) { return message.id === focus })
        if (at > 0) positionViewAtIndex(at, ListView.Beginning)
        else positionViewAtBeginning()
      }

      WheelScroll { flickable: messageList; stepHeight: Style.font.body * 2 }

      delegate: Rectangle {
        id: message
        required property var modelData
        readonly property bool yours: modelData.role === "user"
        readonly property bool found: !!view.widget.reading && view.widget.query !== "" && modelData.id === view.widget.reading.focus

        width: ListView.view.width
        height: body.y + body.height + Style.space(10)
        radius: Style.cornerRadius
        color: found ? Style.selectedFillFor(view.ink, Commons.Color.accent) : yours ? Util.alpha(view.ink, 0.05) : "transparent"

        HoverHandler { id: messageHover }

        PlainText {
          id: speaker
          x: Style.space(10)
          y: Style.space(8)
          text: message.yours ? view.strings.t("transcript.you") : view.widget.reading ? view.agentNames[view.widget.reading.agent] : ""
          color: message.yours ? view.faint : Commons.Color.accent
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        PlainText {
          id: body
          anchors.top: speaker.bottom
          anchors.topMargin: Style.space(4)
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          text: message.modelData.text
          wrapMode: Text.Wrap
          lineHeight: 1.2
        }

        PanelActionButton {
          visible: messageHover.hovered
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(4)
          iconText: "󰆏"
          tooltipText: view.strings.t("transcript.copy")
          foreground: view.faint
          hoverColor: view.ink
          fontSize: Style.font.body
          onClicked: copier.copy(message.modelData.text)
        }
      }
    }

    KeyHints {
      id: transcriptFooter
      anchors.bottom: parent.bottom
      problem: view.problemText(view.widget.problem)
      note: view.widget.cut ? view.strings.t("transcript.cut") : ""
      hints: [
        { keys: "Enter", action: view.strings.t("hint.resume") },
        { keys: "Esc", action: view.strings.t("hint.back") }
      ]
    }
  }
}
