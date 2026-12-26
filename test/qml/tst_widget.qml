import QtQuick
import QtTest

TestCase {
  id: test
  name: "Widget"

  property var widget: null

  function init() {
    var component = Qt.createComponent("plugin%20%231%2050%25/BarWidget.qml")
    compare(component.status, Component.Ready, component.errorString())
    widget = createTemporaryObject(component, test)
  }

  // What the backend being asked something with this verb was asked, and itself.
  function asked(verb) {
    for (var i = 0; i < widget.resources.length; i++) {
      var backend = widget.resources[i]
      // The typing timer runs too, but cannot be asked.
      if (!backend.ask || !backend.running) continue
      var question = backend.command.slice(backend.command.indexOf(widget.program) + 1)
      if (question[0] === verb) return { backend: backend, question: question.join(" ") }
    }
    return { backend: null, question: "" }
  }

  function reply(verb, answer) {
    var backend = asked(verb).backend
    verify(backend, "nothing asked to " + verb)
    backend.stdout.text = JSON.stringify(answer)
    backend.stdout.streamFinished()
    backend.exited(0)
    wait(0)
  }

  function sessions(ids) {
    return { sessions: ids.map(function(id) { return { id: id, title: id, focus: "" } }) }
  }

  function openWith(ids) {
    widget.open()
    reply("recent", sessions(ids))
    compare(widget.sessions.length, ids.length)
  }

  function test_programPathIsDecoded() {
    verify(widget.program.endsWith("/plugin #1 50%/bin/history"), widget.program)
  }

  function test_searchIsAskedOnceTypingPauses() {
    openWith(["a"])
    widget.search("w")
    widget.search("word ")
    compare(asked("search").question, "")
    tryVerify(function() { return asked("search").question === "search all word" })
    widget.setHere(true)
    reply("search", sessions(["overtaken"]))
    compare(widget.sessions[0].id, "a")
    compare(asked("search").question, "search here word")
  }

  function test_enterWaitsForTheAnswerToWhatWasTyped() {
    openWith(["old"])
    widget.search("word")
    widget.choose("read")
    compare(widget.reading, null)
    reply("search", sessions(["new"]))
    compare(widget.reading.id, "new")
    compare(asked("read").question, "read new ")
  }

  function test_enterDoesNothingWhenTheSearchFails() {
    openWith(["old"])
    widget.search("word")
    widget.choose("resume")
    reply("search", { error: "failed", detail: "why" })
    compare(widget.problem.detail, "why")
    compare(asked("open").question, "")
  }

  function test_selectionStaysOnItsSessionWhenTheListRefreshes() {
    openWith(["a", "b"])
    widget.select(1)
    widget.refresh()
    reply("recent", sessions(["c", "a", "b"]))
    compare(widget.selected, 2)
  }

  function test_reopeningStartsAtTheNewestSession() {
    openWith(["a", "b"])
    widget.select(1)
    widget.close()
    widget.open()
    reply("recent", sessions(["c", "a", "b"]))
    compare(widget.selected, 0)
  }

  function test_readingWithoutClaudeHistoryOffersTheSetup() {
    openWith(["a"])
    widget.choose("read")
    reply("read", { error: "missing" })
    compare(widget.reading, null)
    verify(widget.needsSetup)
    widget.choose("read")
    compare(widget.reading, null)
  }

  function test_resumingClosesThePanelUnlessItFails() {
    openWith(["a"])
    widget.choose("resume")
    reply("open", { error: "folder", detail: "/gone" })
    verify(widget.opened)
    compare(widget.problem.error, "folder")
    widget.choose("resume")
    reply("open", { opened: true })
    verify(!widget.opened)
  }
}
