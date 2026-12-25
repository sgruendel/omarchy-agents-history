import QtQuick
import Quickshell.Io

// Asks bin/history one thing at a time. A question that comes while another is
// being answered waits, replacing any already waiting, and the overtaken answer
// is dropped, so typing never piles up processes or shows an older result.
Process {
  id: root

  property string program: ""
  property bool busy: false
  property var waiting: null
  // The output and the exit arrive in either order; an answer needs both.
  property int parts: 0

  signal answered(var answer)

  function ask(args) {
    if (busy) {
      waiting = args
      return
    }
    busy = true
    parts = 0
    command = ["/usr/bin/python3", program].concat(args)
    running = true
  }

  function part() {
    if (++parts < 2) return
    Qt.callLater(finish)
  }

  function finish() {
    busy = false
    if (waiting) {
      var next = waiting
      waiting = null
      ask(next)
      return
    }
    var answer = null
    try { answer = JSON.parse(output.text) } catch (e) {}
    answered(answer || { error: "failed", detail: "" })
  }

  stdout: StdioCollector { id: output; waitForEnd: true; onStreamFinished: root.part() }
  onExited: root.part()
}
