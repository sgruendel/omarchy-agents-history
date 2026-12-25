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
  // The folder "here" turned out to be, empty when it could not be told.
  property string folder: ""
  property var sessions: []
  property int selected: 0
  property bool loaded: false
  // The question the list answers, whether that is no longer the one asked, and
  // what Enter is waiting to do once the answer is in: "read" or "resume".
  property string shown: ""
  property bool stale: false
  property string pending: ""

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
    // Sessions, and the folder of the terminal in use, may have changed since.
    stale = true
    // A transcript stays open where it was; the list catches up with what's new
    // and starts from its top again.
    if (reading) return
    selected = -1
    refresh()
  }
  function close() { opened = false; pending = "" }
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
    stale = true
    pending = ""
    typing.restart()
  }

  function setHere(value) {
    if (here === value) return
    here = value
    folder = ""
    stale = true
    pending = ""
    refresh()
  }

  // A row the arrow keys went to is the one meant, whatever is still to come.
  function select(index) {
    if (index === selected || needsSetup) return
    selected = index
    stale = false
    pending = ""
  }

  function choose(action) {
    if (stale) {
      pending = action
      if (typing.running) refresh()
    } else if (needsSetup) {
      // The setup page hides the list. Only its button installs: a key pressed
      // for a search could land just as the page appears.
      return
    } else if (action === "resume") resume(sessions[selected])
    else read(sessions[selected])
  }

  function read(session) {
    if (!session) return
    pending = ""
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
    if (stale) refresh()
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
      root.folder = answer.folder || ""
      var before = root.sessions[root.selected]
      var sessions = answer.sessions || []
      var question = JSON.stringify(list.command)
      var same = question === root.shown
      root.shown = question
      // The cursor stays on its session when the list refreshes around it.
      var at = before ? sessions.findIndex(function(session) { return session.id === before.id }) : -1
      root.selected = (root.query === "" || same) && at > 0 ? at : 0
      root.sessions = sessions
      // More was typed since this was asked: its own answer is still to come.
      if (typing.running) return
      root.stale = false
      var action = root.pending
      root.pending = ""
      if (action !== "" && !root.problem) root.choose(action)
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
