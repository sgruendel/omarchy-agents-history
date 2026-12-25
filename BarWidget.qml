import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A bar icon and a panel over past agent sessions: a searchable list, and the
// transcript of the one picked. bin/history does the reading; HistoryView.qml
// draws what is kept here.
BarWidget {
  id: root
  moduleName: "sgruendel.agents-history"

  // The shape the bar needs to route `omarchy-shell shell toggle` here.
  property bool opened: false
  property bool popoutSwitchClosing: false

  property string query: ""
  property bool here: false
  property var sessions: []
  property int selected: 0
  property bool loaded: false

  // The session being read, null on the list.
  property var reading: null
  property var messages: []
  property bool cut: false

  // What went wrong last: { error, detail }, or null.
  property var problem: null
  readonly property bool needsSetup: !!problem && problem.error === "missing"

  readonly property string program: decodeURIComponent(String(Qt.resolvedUrl("bin/history")).replace(/^file:\/\//, ""))

  function open() {
    if (opened) return
    opened = true
    // A transcript stays open where it was; the list catches up with what's new.
    if (!reading) refresh()
  }
  function close() { opened = false }
  function toggle() { opened ? close() : open() }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(function() { root.popoutSwitchClosing = false })
  }
  function switchPanel(direction) {
    if (bar && typeof bar.switchPanelFrom === "function") bar.switchPanelFrom(root, direction)
  }

  function refresh() {
    typing.stop()
    var scope = here ? "here" : "all"
    list.ask(query.trim() === "" ? ["recent", scope] : ["search", scope, query.trim()])
  }

  function search(text) {
    if (text === query) return
    query = text
    typing.restart()
  }

  function setHere(value) {
    if (here === value) return
    here = value
    refresh()
  }

  function read(session) {
    if (!session) return
    messages = []
    cut = false
    problem = null
    reading = session
    transcript.ask(["read", session.id, session.focus])
  }

  function back() {
    reading = null
    messages = []
    problem = null
  }

  function resume(session) {
    if (session) opener.ask(["open", session.id])
  }

  function install() {
    close()
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation",
      "bash " + Util.shellQuote(program.replace(/history$/, "setup"))])
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }

  Timer {
    id: typing
    interval: 150
    onTriggered: root.refresh()
  }

  Backend {
    id: list
    program: root.program
    onAnswered: function(answer) {
      root.loaded = true
      root.problem = answer.error ? answer : null
      var before = root.sessions[root.selected]
      root.sessions = answer.sessions || []
      // The cursor stays on its session when the list refreshes around it.
      var at = before ? root.sessions.findIndex(function(session) { return session.id === before.id }) : -1
      root.selected = root.query === "" && at > 0 ? at : 0
    }
  }

  Backend {
    id: transcript
    program: root.program
    onAnswered: function(answer) {
      if (!root.reading) return
      // Reading needs claude-history too, and the list page is what offers it.
      if (answer.error === "missing") root.back()
      root.problem = answer.error ? answer : null
      root.cut = answer.cut === true
      root.messages = answer.messages || []
    }
  }

  Backend {
    id: opener
    program: root.program
    onAnswered: function(answer) {
      root.problem = answer.error ? answer : null
      if (!answer.error) root.close()
    }
  }

  ShellIpc {
    target: root.moduleName
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰋚"
    tooltipText: catalog.t("tooltip")
    onPressed: root.toggle()
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.opened
    contentWidth: panel.fittedContentWidth(Style.space(root.setting("width", 760)))
    contentHeight: panel.cappedContentHeight(Style.space(root.setting("height", 600)))
    focusTarget: panel.loadedContent

    content: Component {
      HistoryView {
        widget: root
        strings: catalog
      }
    }
  }
}
