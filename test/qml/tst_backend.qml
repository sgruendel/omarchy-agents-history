import QtQuick
import QtTest

TestCase {
  id: test
  name: "Backend"

  property var backend: null

  SignalSpy { id: answers; signalName: "answered" }

  function init() {
    // test/panel-test.py puts the plugin in a folder with awkward characters.
    var component = Qt.createComponent("plugin%20%231%2050%25/Backend.qml")
    compare(component.status, Component.Ready, component.errorString())
    backend = createTemporaryObject(component, test, { program: "/some/history" })
    answers.target = backend
    answers.clear()
  }

  function finish(text, code) {
    verify(backend.running, "not started")
    backend.stdout.text = text
    backend.stdout.streamFinished()
    backend.exited(code)
    wait(0)
  }

  function answer() { return answers.signalArguments[answers.count - 1][0] }

  // test/panel-test.py runs what this prints.
  function test_command() {
    backend.ask(["search", "all", "it's \"$(quoted)\" *"])
    verify(backend.running)
    console.log("COMMAND " + JSON.stringify({ command: backend.command, seconds: backend.maxSeconds, bytes: backend.maxBytes }))
  }

  function test_waitsForBothOutputAndExit_data() {
    return [{ tag: "output first", outputFirst: true }, { tag: "exit first", outputFirst: false }]
  }

  function test_waitsForBothOutputAndExit(data) {
    function output() {
      backend.stdout.text = '{"n": 1}'
      backend.stdout.streamFinished()
    }
    function exit() { backend.exited(0) }
    backend.ask(["recent", "all"])
    data.outputFirst ? output() : exit()
    wait(0)
    compare(answers.count, 0)
    verify(backend.busy)
    data.outputFirst ? exit() : output()
    wait(0)
    compare(answers.count, 1)
    compare(answer().n, 1)
  }

  // Valid JSON of an exact size.
  function sized(bytes) { return '{"n":"' + "x".repeat(bytes - 8) + '"}' }

  function test_anAnswerOfExactlyTheLimitFits() {
    var text = sized(backend.maxBytes)
    compare(text.length, 4 * 1024 * 1024)
    backend.ask(["recent", "all"])
    finish(text, 0)
    compare(answer().error, undefined)
    compare(answer().n.length, text.length - 8)
  }

  function test_onlyTheNewestWaitingQuestionIsAnswered() {
    backend.ask(["first"])
    backend.ask(["second"])
    backend.ask(["third"])
    finish('{"n": 1}', 0)
    compare(answers.count, 0)
    compare(backend.command[backend.command.length - 1], "third")
    finish('{"n": 3}', 0)
    compare(answers.count, 1)
    compare(answer().n, 3)
    verify(!backend.busy)
  }

  function test_failures_data() {
    var large = sized(4 * 1024 * 1024 + 1)
    return [
      { tag: "deadline", text: "", code: 124, detail: "no answer within 60 seconds" },
      { tag: "killed after the deadline", text: "", code: 137, detail: "no answer within 60 seconds" },
      { tag: "a byte too large", text: large, code: 0, detail: "the answer is too large" },
      { tag: "too large and cut off", text: large, code: 1, detail: "the answer is too large" },
      { tag: "failed with output", text: '{"n": 1}', code: 1, detail: "" },
      { tag: "not JSON", text: "Traceback", code: 0, detail: "" },
    ]
  }

  function test_failures(data) {
    backend.ask(["recent", "all"])
    finish(data.text, data.code)
    compare(answer().error, "failed")
    compare(answer().detail, data.detail)
    // It does not stand in the way of the next question.
    backend.ask(["recent", "all"])
    finish('{"n": 2}', 0)
    compare(answer().n, 2)
  }
}
