import QtQuick
import Quickshell.Io

// Asks bin/history one thing at a time. A question that comes while another is
// being answered waits, replacing any already waiting, and the overtaken answer
// is dropped, so typing never piles up processes or shows an older result.
// An answer that takes too long or grows too large is ended, not waited for.
Process {
  id: root

  property string program: ""
  property bool busy: false
  property var waiting: null
  // The output and the exit arrive in either order; an answer needs both.
  property int parts: 0
  property int code: 0
  readonly property int maxSeconds: 60
  readonly property int maxBytes: 4 * 1024 * 1024

  signal answered(var answer)

  function ask(args) {
    if (busy) {
      waiting = args
      return
    }
    busy = true
    parts = 0
    // head keeps what is past the limit out of the shell's memory. The one byte
    // more tells an answer that was cut from one that just fits.
    command = ["/usr/bin/bash", "-c",
      'set -o pipefail; /usr/bin/timeout --kill-after=2 "$1" /usr/bin/python3 "${@:3}" | /usr/bin/head -c "$2"',
      "history", String(maxSeconds), String(maxBytes + 1), program].concat(args)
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
    var detail = ""
    if (output.data.byteLength > maxBytes) detail = "the answer is too large"
    // 124 when timeout ended it; 137 when that took a SIGKILL, which timeout shares.
    else if (code === 124 || code === 137) detail = "no answer within " + maxSeconds + " seconds"
    else if (code === 0) try { answer = JSON.parse(output.text) } catch (e) {}
    answered(answer || { error: "failed", detail: detail })
  }

  stdout: StdioCollector { id: output; waitForEnd: true; onStreamFinished: root.part() }
  onExited: function(exitCode) {
    code = exitCode
    part()
  }
}
